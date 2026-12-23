class_name MotionBlur
extends CompositorEffect
## 攝影機動態模糊（計算著色器，Forward+ 專用），做法見 motion_blur.glsl。
## 模糊量以固定的快門時間計算，所以不同幀率下看起來一樣。

const SHADER_PATH := "res://resources/shaders/motion_blur.glsl"
const CONTEXT := &"racinggp_motion_blur"
## 快門時間（秒）
const SHUTTER := 1.0 / 110.0
## 模糊長度上限（佔畫面高度）
const MAX_LENGTH := 0.05
## 一幀移動超過這個距離（公尺）視為切換視角 / 重置車輛，不模糊
const CUT_DISTANCE := 8.0
## 車身方盒（車輛局部座標）；底部略高於路面，車底下的路面照樣模糊
const CAR_BOX := AABB(Vector3(-1.15, 0.07, -3.1), Vector3(2.3, 1.4, 6.2))

## 最多幾台對手車用自己的移動量計算；其餘的當成靜止場景（夠遠，看不出來）
const MAX_RIVALS := 5

var samples := 8
## 每幀由 Race 更新
var car_transform := Transform3D.IDENTITY
var frame_delta := 1.0 / 60.0
## 附近的對手車：instance id -> Transform3D
var rival_transforms := {}

var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _sampler := RID()
var _params := RID()
var _last_cam := Transform3D.IDENTITY
var _last_car := Transform3D.IDENTITY
var _last_rivals := {}
var _last_proj := Projection.IDENTITY
var _has_last := false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_setup)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		for rid: RID in [_shader, _sampler, _params]:  # 管線會跟著著色器一起釋放
			if rid.is_valid():
				_rd.free_rid(rid)


func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	_shader = _rd.shader_create_from_spirv((load(SHADER_PATH) as RDShaderFile).get_spirv())
	if not _shader.is_valid():
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sampler = _rd.sampler_create(ss)
	_params = _rd.uniform_buffer_create((60 + MAX_RIVALS * 32) * 4)


func _render_callback(_type: int, render_data: RenderData) -> void:
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := render_data.get_render_scene_data()
	if _rd == null or not _pipeline.is_valid() or buffers == null or scene == null:
		return
	var cam := scene.get_cam_transform()
	var proj := scene.get_cam_projection()
	var car := car_transform
	var last_cam := _last_cam
	var last_car := _last_car
	var last_proj := _last_proj
	var rivals := rival_transforms
	var last_rivals := _last_rivals
	_last_rivals = rivals
	var ready := _has_last
	_last_cam = cam
	_last_car = car
	_last_proj = proj
	_has_last = true
	var size := buffers.get_internal_size()
	if not ready or size.x == 0 or size.y == 0 or cam.origin.distance_to(last_cam.origin) > CUT_DISTANCE:
		return
	if cam.is_equal_approx(last_cam) and car.is_equal_approx(last_car):
		return

	# 先在相對座標下相乘再乘投影，離原點幾公里也不會有精度抖動
	var inv_proj := proj.inverse()
	var view_prev := last_cam.affine_inverse()
	var view_to_car := car.affine_inverse() * cam
	var data := PackedFloat32Array()
	_push(data, last_proj * Projection(view_prev * cam) * inv_proj)
	_push(data, last_proj * Projection(view_prev * last_car * view_to_car) * inv_proj)
	_push(data, Projection(view_to_car) * inv_proj)
	var lo := CAR_BOX.position
	var hi := CAR_BOX.end
	data.append_array([lo.x, lo.y, lo.z, 0.0, hi.x, hi.y, hi.z, 0.0])
	# 上一幀也在附近的對手車：和自己的車一樣用車身方盒 + 自己的移動量
	var to_prev := PackedFloat32Array()
	var to_local := PackedFloat32Array()
	var count := 0
	for id: int in rivals:
		if count >= MAX_RIVALS or not last_rivals.has(id):
			continue
		var view_to_rival := (rivals[id] as Transform3D).affine_inverse() * cam
		_push(to_prev, last_proj * Projection(view_prev * (last_rivals[id] as Transform3D) * view_to_rival) * inv_proj)
		_push(to_local, Projection(view_to_rival) * inv_proj)
		count += 1
	to_prev.resize(MAX_RIVALS * 16)
	to_local.resize(MAX_RIVALS * 16)
	data.append_array([SHUTTER / clampf(frame_delta, 0.002, 0.1), float(samples), MAX_LENGTH, float(count)])
	data.append_array(to_prev)
	data.append_array(to_local)
	_rd.buffer_update(_params, 0, data.size() * 4, data.to_byte_array())

	if buffers.has_texture(CONTEXT, &"blur") and buffers.get_texture_format(CONTEXT, &"blur").width != size.x:
		buffers.clear_context(CONTEXT)
	if not buffers.has_texture(CONTEXT, &"blur"):
		buffers.create_texture(CONTEXT, &"blur", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	var blur := buffers.get_texture_slice(CONTEXT, &"blur", 0, 0, 1, 1)
	_pass(color, depth, blur, size, 0)
	_pass(blur, depth, color, size, 1)


func _pass(src: RID, depth: RID, dest: RID, size: Vector2i, copy_back: int) -> void:
	var uniforms: Array[RDUniform] = [_tex(0, src), _tex(1, depth), RDUniform.new(), RDUniform.new()]
	uniforms[2].uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniforms[2].binding = 2
	uniforms[2].add_id(dest)
	uniforms[3].uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	uniforms[3].binding = 3
	uniforms[3].add_id(_params)
	var uniform_set := UniformSetCacheRD.get_cache(_shader, 0, uniforms)
	var push := PackedInt32Array([size.x, size.y, copy_back, 0]).to_byte_array()
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_rd.compute_list_end()


func _tex(binding: int, texture: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.binding = binding
	u.add_id(_sampler)
	u.add_id(texture)
	return u


func _push(data: PackedFloat32Array, m: Projection) -> void:
	for v: Vector4 in [m.x, m.y, m.z, m.w]:
		data.append_array([v.x, v.y, v.z, v.w])
