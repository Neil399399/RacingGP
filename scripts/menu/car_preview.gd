class_name CarPreview
extends SubViewportContainer
## 賽前設定畫面的 3D 車模展示台：選中的車放在轉盤上自動旋轉。
##
## - 自己的 SubViewport + World3D（不會跟比賽場景共用燈光 / 環境）。
## - 模型用 ResourceLoader 背景載入，載好之前顯示「LOADING」；載過的車會留著，
##   切回來時立即顯示。
## - 只用 CarDefinition.model_path / model_yaw_degrees，不依賴賽車物理或 CarModelLoader。
## - 滑鼠左鍵拖曳可以手動轉車，放開幾秒後恢復自動旋轉。

## 展示台旋轉速度（度 / 秒）
@export var spin_speed_degrees := 24.0
## 模型縮放後的車長（公尺）
@export var target_length := 5.6

const RESUME_DELAY := 2.5

var viewport: SubViewport
var turntable: Node3D
var camera: Camera3D
var status_label: Label

var _cache := {}          # model_path -> Node3D（已載入、已縮放置中）
var _pending := {}        # model_path -> yaw_degrees，背景載入中
var _tyre_materials := {}  # model_path -> Array[ShaderMaterial]
var _tyre: TyreCompound
var _current_path := ""
var _drag := false
var _idle_time := RESUME_DELAY


func _init() -> void:
	stretch = true
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_DRAG


func _ready() -> void:
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	_build_stage()

	status_label = UiStyle.label("", UiStyle.mono_wide(), 14, UiStyle.TEXT_FAINT)
	status_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	status_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(status_label)


func _build_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.74)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)

	# 主光（有陰影）+ 冷色補光 + 背光勾邊
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48, 35, 0)
	key.light_energy = 1.6
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 20.0
	viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -140, 0)
	fill.light_color = Color(0.7, 0.8, 1.0)
	fill.light_energy = 0.5
	viewport.add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 180, 0)
	rim.light_energy = 0.7
	viewport.add_child(rim)

	# 展示台：深色圓盤 + 主色外圈
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.3
	cyl.bottom_radius = 3.4
	cyl.height = 0.08
	cyl.radial_segments = 96
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(0.09, 0.095, 0.11)
	disc_mat.roughness = 0.85
	cyl.material = disc_mat
	disc.mesh = cyl
	disc.position.y = -0.04
	viewport.add_child(disc)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 3.33
	torus.outer_radius = 3.4
	torus.rings = 96
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = UiStyle.ACCENT
	torus.material = ring_mat
	ring.mesh = torus
	ring.scale = Vector3(1, 0.3, 1)
	viewport.add_child(ring)

	turntable = Node3D.new()
	viewport.add_child(turntable)
	turntable.rotation_degrees.y = -35.0

	camera = Camera3D.new()
	camera.fov = 34.0
	camera.position = Vector3(0, 3.2, 10.0)
	viewport.add_child(camera)
	camera.look_at(Vector3(0, 0.5, 0))


## 顯示這台車。沒有外部模型時顯示提示文字。
func show_car(car: CarDefinition) -> void:
	var path := car.model_path if car else ""
	_current_path = path
	for p in _cache:
		(_cache[p] as Node3D).visible = p == path
	if path.is_empty() or not ResourceLoader.exists(path):
		status_label.text = I18n.t("NO 3D MODEL")
		return
	if _cache.has(path):
		status_label.text = ""
		return
	status_label.text = I18n.t("LOADING 3D MODEL…")
	if not _pending.has(path):
		_pending[path] = car.model_yaw_degrees
		if ResourceLoader.load_threaded_request(path) != OK:
			_pending.erase(path)
			_finish_load(path, car.model_yaw_degrees, load(path) as PackedScene)


## 展示台上的車換上這個配方的輪胎（之後載入的車也會套用）。
func show_tyre(compound: TyreCompound) -> void:
	_tyre = compound
	for path in _tyre_materials:
		TyreSkin.set_compound(_tyre_materials[path], compound)


func _process(delta: float) -> void:
	for path in _pending.keys():
		var st := ResourceLoader.load_threaded_get_status(path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		var yaw: float = _pending[path]
		_pending.erase(path)
		var packed: PackedScene = ResourceLoader.load_threaded_get(path) as PackedScene if st == ResourceLoader.THREAD_LOAD_LOADED else null
		_finish_load(path, yaw, packed)

	_idle_time += delta
	if not _drag and _idle_time >= RESUME_DELAY:
		turntable.rotation.y = wrapf(turntable.rotation.y + deg_to_rad(spin_speed_degrees) * delta, -PI, PI)


func _finish_load(path: String, yaw: float, packed: PackedScene) -> void:
	var model := packed.instantiate() as Node3D if packed else null
	if model == null:
		push_warning("CarPreview: 無法載入 %s" % path)
		if path == _current_path:
			status_label.text = I18n.t("NO 3D MODEL")
		return
	var holder := Node3D.new()
	holder.name = path.get_base_dir().get_file()
	turntable.add_child(holder)
	holder.add_child(model)
	_fit(holder, model, yaw)
	_tyre_materials[path] = TyreSkin.apply_to_model(holder, model)
	TyreSkin.set_compound(_tyre_materials[path], _tyre)
	holder.visible = path == _current_path
	_cache[path] = holder
	if path == _current_path:
		status_label.text = ""


## 與 CarModelLoader 相同的規則：yaw 修正 → 縮放到 target_length → 置中、底部貼地。
func _fit(holder: Node3D, model: Node3D, yaw_degrees: float) -> void:
	model.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_degrees)), Vector3.ZERO) * Transform3D(model.basis, Vector3.ZERO)
	var aabb := _aabb_of(holder, model)
	var length := maxf(aabb.size.x, aabb.size.z)
	if length <= 0.0:
		return
	model.basis = model.basis.scaled(Vector3.ONE * (target_length / length))
	aabb = _aabb_of(holder, model)
	var c := aabb.get_center()
	model.position = Vector3(-c.x, -aabb.position.y, -c.z)


static func _aabb_of(root: Node3D, n: Node3D) -> AABB:
	var result := AABB()
	var first := true
	var to_local := root.global_transform.affine_inverse()
	for x in [n] + n.find_children("*", "MeshInstance3D", true, false):
		var m := x as MeshInstance3D
		if m == null or m.mesh == null or not m.visible:
			continue
		var box := (to_local * m.global_transform) * m.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		_idle_time = 0.0
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		turntable.rotation.y += event.relative.x * 0.01
		_idle_time = 0.0
		accept_event()
