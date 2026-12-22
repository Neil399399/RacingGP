class_name TrackModelView
extends SubViewportContainer
## 3D 賽道沙盤（選擇賽道、Loading 共用）：低角度的立體賽道，依 S1 / S2 / S3 上色。
## 路面往下垂出發光光牆，牆越高代表路面越高，並標出最高 / 最低點；
## 周圍有看台、分段立牌與街道底圖。
##
## - 只用 TrackDefinition 的中心線 / 高度資料即時產生，25 條賽道都不需要另外做模型。
## - 自己的 SubViewport + World3D，不會跟比賽場景共用燈光 / 攝影機。
## - progress（0~1）決定賽道從起終點線開始填色到哪裡；1 = 全部填滿。
## - 鏡頭緩慢左右擺動並自動取景，整條賽道永遠在 focus 範圍內；可用滑鼠 / 觸控拖曳旋轉。

## 賽道在畫面中的可用範圍（0~1），用來避開疊在上面的文字
@export var focus := Rect2(0.05, 0.08, 0.9, 0.84)
## 圓角（像素），0 = 直角
@export var corner_radius := 0.0
## 允許拖曳旋轉
@export var interactive := true
## 換賽道時播放「沿賽道畫出來」的動畫；Loading 自己控制 progress 時關掉
@export var reveal := true

## 賽道填色比例（0~1）
var progress := 1.0:
	set(v):
		progress = clampf(v, 0.0, 1.0)
		_ribbon_mat.set_shader_parameter(&"progress", progress)
		_glow_mat.set_shader_parameter(&"progress", progress)
		_curtain_mat.set_shader_parameter(&"progress", progress)

## 模型大小：賽道最長邊縮放成這麼多單位
const MODEL_SIZE := 10.0
const SAMPLES := 480
const ROAD_HALF := 0.085
const GLOW_HALF := 0.34
## 最低點的光牆高度
const BASE_Y := 0.22
## 高低差放大倍率與上限（單位）：照實際比例幾乎看不出起伏
const HEIGHT_SCALE := 5.0
const HEIGHT_MAX := 1.7
const FOV := 30.0
const PITCH := deg_to_rad(25.0)
const SWAY := deg_to_rad(14.0)
const SWAY_PERIOD := 26.0
const REVEAL_TIME := 1.3
const RESUME_DELAY := 2.5
const SIGN_SIZE := Vector3(2.1, 0.1, 0.52)

const STAND_COLOR := Color("633a66")
const SIGN_COLOR := Color("1a1c3d")
const POLE_COLOR := Color("4a5680")
const SCENERY_COLOR := Color("1b3150")

var viewport: SubViewport
var camera: Camera3D
var _def: TrackDefinition
var _model: Node3D
var _ribbon_mat := ShaderMaterial.new()
var _glow_mat := ShaderMaterial.new()
var _curtain_mat := ShaderMaterial.new()
var _floor_mat := ShaderMaterial.new()
var _signs: Array[Node3D] = []
var _sign_labels: Array[Label3D] = []
var _start_label: Label3D
## 行駛方向是否與文字方向相同（決定箭頭朝哪邊）
var _start_forward := true

# 模型座標的中心線取樣（等距、閉合）
var _pts := PackedVector3Array()
var _rights := PackedVector3Array()
var _fit_points := PackedVector3Array()
var _stand_points := PackedVector3Array()
## 立牌要避開的畫面範圍（鏡頭座標：x 向右、y 向上）
var _taken: Array[Rect2] = []
## 實際高低差（公尺）
var _relief_m := 0.0

var _yaw := 0.0
var _sway_t := 0.0
var _dist := 20.0
var _shift := Vector2.ZERO
var _drag := false
var _idle := RESUME_DELAY
var _reveal_t := REVEAL_TIME
var _pulse := 0.0


func _init() -> void:
	stretch = true
	_ribbon_mat.shader = load("res://resources/shaders/track_model_ribbon.gdshader")
	_glow_mat.shader = load("res://resources/shaders/track_model_glow.gdshader")
	_curtain_mat.shader = load("res://resources/shaders/track_model_curtain.gdshader")
	_floor_mat.shader = load("res://resources/shaders/track_model_floor.gdshader")
	for m: ShaderMaterial in [_ribbon_mat, _glow_mat, _curtain_mat]:
		for s in 3:
			m.set_shader_parameter("sector_%d" % (s + 1), UiStyle.SECTOR_COLORS[s])


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP if interactive else MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = CURSOR_DRAG if interactive else CURSOR_ARROW
	var round_mat := ShaderMaterial.new()
	round_mat.shader = load("res://resources/shaders/rounded_view.gdshader")
	material = round_mat
	resized.connect(_update_mask)
	_update_mask()
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	# 鏡頭每個畫面都直接設定位置，不能再被物理內插延遲
	viewport.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	_build_stage()
	I18n.changed.connect(func(_l): _apply_language())
	if _def and size.x >= 2.0:
		_rebuild()


func _update_mask() -> void:
	(material as ShaderMaterial).set_shader_parameter(&"rect_size", size)
	(material as ShaderMaterial).set_shader_parameter(&"radius", corner_radius)
	# 第一次排版（或視窗改變大小）後重新選方位與取景
	if camera and _def and size.x >= 2.0:
		_rebuild()


## 顯示這條賽道。
func set_track(def: TrackDefinition) -> void:
	if def == _def:
		return
	_def = def
	if is_node_ready() and size.x >= 2.0:
		_rebuild()


func _build_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.022, 0.05)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.65, 1.0)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, -40, 0)
	key.light_color = Color(1.0, 0.88, 0.85)
	key.light_energy = 1.5
	viewport.add_child(key)

	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 160)
	plane.material = _floor_mat
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	viewport.add_child(ground)

	camera = Camera3D.new()
	camera.fov = FOV
	camera.near = 0.5
	camera.far = 200.0
	viewport.add_child(camera)


# ---------------------------------------------------------------- 產生模型

func _rebuild() -> void:
	if _model:
		_model.free()
	_model = Node3D.new()
	viewport.add_child(_model)
	_signs.clear()
	_sign_labels.clear()
	_start_label = null
	_pts.clear()
	_fit_points.clear()
	_stand_points.clear()
	_taken.clear()
	if _def == null or _def.points.size() < 3:
		return
	_sample_centerline()
	for i in range(0, SAMPLES, 6):
		_fit_points.append(_pts[i])
		_fit_points.append(Vector3(_pts[i].x, 0.0, _pts[i].z))
	_yaw = _best_yaw()
	_sway_t = 0.0
	_idle = RESUME_DELAY
	_build_road()
	_build_stands()
	_build_start()
	_build_scenery()
	_build_height_marks()
	_build_signs()
	_apply_language()
	_floor_mat.set_shader_parameter(&"street_scale", 0.75 if _def.style == TrackDefinition.Style.CITY else 0.42)
	_floor_mat.set_shader_parameter(&"seed", Vector2(_def.env_seed % 97, _def.env_seed % 89))
	_dist = 20.0
	_shift = Vector2.ZERO
	_update_camera(24)
	if reveal:
		_reveal_t = 0.0
		_pulse = 0.0
		progress = 0.0


## 等距取樣中心線，置中並縮放到 MODEL_SIZE；高度放大後從 0 起算。
func _sample_centerline() -> void:
	var src := _def.points
	var n := src.size()
	var c := Curve2D.new()
	for i in n + 1:
		var p := src[i % n]
		var prev := src[(i - 1 + n) % n]
		var next := src[(i + 1) % n]
		var t := (next - prev).normalized()
		c.add_point(p, -t * p.distance_to(prev) / 3.0, t * p.distance_to(next) / 3.0)
	c.bake_interval = 4.0
	var total := c.get_baked_length()
	var flat := PackedVector2Array()
	var heights := PackedFloat32Array()
	var mn := Vector2(INF, INF)
	var mx := -mn
	var h_min := INF
	var h_max := -INF
	for i in SAMPLES:
		var f := fposmod(float(i) / SAMPLES + _def.start_offset / total, 1.0)
		var p := c.sample_baked(f * total)
		var h := _def.height_at_fraction(f)
		flat.append(p)
		heights.append(h)
		mn = mn.min(p)
		mx = mx.max(p)
		h_min = minf(h_min, h)
		h_max = maxf(h_max, h)
	_relief_m = h_max - h_min
	var ext := mx - mn
	var s := MODEL_SIZE / maxf(ext.x, ext.y)
	var hs := minf(s * HEIGHT_SCALE, HEIGHT_MAX / maxf(h_max - h_min, 0.01))
	var mid := (mn + mx) * 0.5
	for i in SAMPLES:
		var q := (flat[i] - mid) * s
		_pts.append(Vector3(q.x, BASE_Y + (heights[i] - h_min) * hs, q.y))
	_rights.resize(SAMPLES)
	for i in SAMPLES:
		var d := _pts[(i + 1) % SAMPLES] - _pts[(i - 1 + SAMPLES) % SAMPLES]
		_rights[i] = Vector3(-d.z, 0.0, d.x).normalized()


## 選一個讓賽道在 focus 內看起來最大的方位；避免從賽道長軸的一端看過去（遠的那頭會擠成一團），
## 差不多時，起終點線朝向鏡頭的優先。
func _best_yaw() -> float:
	var best := 0.0
	var best_score := INF
	for k in 24:
		var yaw := TAU * k / 24.0
		_dist = 20.0
		_shift = Vector2.ZERO
		_fit(yaw, 5)
		var toward := Vector3(sin(yaw), 0, cos(yaw))
		var near := -INF
		var far := INF
		for i in range(0, SAMPLES, 6):
			var d := _pts[i].dot(toward)
			near = maxf(near, d)
			far = minf(far, d)
		var score := _dist * (1.0 + 0.06 * (near - far)) * (1.0 - 0.1 * _pts[0].dot(toward) / maxf(near, 0.1))
		if score < best_score:
			best_score = score
			best = yaw
	return best


## 點 p 到賽道的水平距離；忽略取樣 skip 前後 window 個取樣（自己這一段）。
func _clearance(p: Vector3, skip := -1, window := 0) -> float:
	var best := INF
	for i in range(0, SAMPLES, 3):
		if skip >= 0:
			var d := absi(i - skip)
			if mini(d, SAMPLES - d) <= window:
				continue
		var q := _pts[i]
		best = minf(best, (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z))
	return sqrt(best)


func _build_road() -> void:
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow := SurfaceTool.new()
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	var curtain := SurfaceTool.new()
	curtain.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 從別段賽道上方跨過的地方（例如鈴鹿的 8 字交叉）不做光牆，留出橋洞
	var bridge := PackedByteArray()
	bridge.resize(SAMPLES)
	for i in SAMPLES:
		for j in range(0, SAMPLES, 2):
			var gap := absi(i - j)
			if mini(gap, SAMPLES - gap) < 20 or _pts[j].y > _pts[i].y - 0.05:
				continue
			if Vector2(_pts[i].x - _pts[j].x, _pts[i].z - _pts[j].z).length() < ROAD_HALF * 2.4:
				bridge[i] = 1
				break
	for i in SAMPLES:
		var j := (i + 1) % SAMPLES
		var u0 := float(i) / SAMPLES
		var u1 := float(i + 1) / SAMPLES
		_strip(road, i, j, u0, u1, ROAD_HALF, 0.0)
		_strip(glow, i, j, u0, u1, GLOW_HALF, 0.012)
		if bridge[i] or bridge[j]:
			continue
		var a := _pts[i]
		var b := _pts[j]
		var a0 := Vector3(a.x, 0, a.z)
		var b0 := Vector3(b.x, 0, b.z)
		# UV = (一圈比例, 離地高度)，UV2.x = 該處路面高度
		for v: Array in [[a, u0, a.y], [b, u1, b.y], [b0, u1, b.y], [a, u0, a.y], [b0, u1, b.y], [a0, u0, a.y]]:
			var pos: Vector3 = v[0]
			curtain.set_uv(Vector2(v[1], pos.y))
			curtain.set_uv2(Vector2(v[2], 0))
			curtain.add_vertex(pos)
	_add_mesh("Curtain", curtain.commit(), _curtain_mat)
	_add_mesh("Road", road.commit(), _ribbon_mat)
	_add_mesh("Glow", glow.commit(), _glow_mat)


func _strip(st: SurfaceTool, i: int, j: int, u0: float, u1: float, half: float, lift: float) -> void:
	var up := Vector3.UP * lift
	var a := _pts[i] - _rights[i] * _side_width(i, -1.0, half) + up
	var b := _pts[i] + _rights[i] * _side_width(i, 1.0, half) + up
	var c := _pts[j] + _rights[j] * _side_width(j, 1.0, half) + up
	var d := _pts[j] - _rights[j] * _side_width(j, -1.0, half) + up
	var vs := [a, b, c, a, c, d]
	var uvs := [Vector2(u0, 0), Vector2(u0, 1), Vector2(u1, 1), Vector2(u0, 0), Vector2(u1, 1), Vector2(u1, 0)]
	for k in 6:
		st.set_uv(uvs[k])
		st.add_vertex(vs[k])


## 彎內側的寬度不超過彎道半徑，否則髮夾彎的帶狀網格會自己折疊。
func _side_width(i: int, side: float, half: float) -> float:
	var turn := _turn(i, 2) * side
	if turn <= 0.01:
		return half
	var arc := _pts[posmod(i - 2, SAMPLES)].distance_to(_pts[i]) + _pts[i].distance_to(_pts[(i + 2) % SAMPLES])
	return clampf(arc / turn * 0.9, ROAD_HALF * 0.6, half)


## 三角形正面朝 out（Godot 以順時針為正面）。
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	if (b - a).cross(c - a).dot(out) > 0.0:
		var t := b
		b = c
		c = t
	st.set_normal(out)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## 每個取樣點附近的轉向量（弧度，> 0 右轉）。
func _turn(i: int, half := 5) -> float:
	var a := _rights[posmod(i - half, SAMPLES)]
	var b := _rights[posmod(i + half, SAMPLES)]
	return Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))


## 看台：起終點直線旁 + 幾個大彎前，與路面同高、用細柱撐到地面。
## 鏡頭低，放在靠鏡頭那一側會擋住路面，所以一律放在賽道後方。
func _build_stands() -> void:
	var xforms: Array[Transform3D] = []
	var legs: Array[Transform3D] = []
	_stand_row(-20, 14, xforms, legs)
	var used: Array[int] = [0]
	for k in 6:
		var best := -1
		var best_turn := 0.12
		for i in range(0, SAMPLES, 4):
			var t := absf(_turn(i, 8))
			var free := used.all(func(u: int) -> bool: return mini(absi(i - u), SAMPLES - absi(i - u)) > 40)
			if free and t > best_turn:
				best_turn = t
				best = i
		if best < 0:
			break
		used.append(best)
		_stand_row(best - 28, best - 8, xforms, legs)
	_add_multimesh("Stands", _stand_mesh(), xforms, STAND_COLOR)
	_add_multimesh("StandLegs", BoxMesh.new(), legs, POLE_COLOR)


func _stand_row(from: int, to: int, xforms: Array[Transform3D], legs: Array[Transform3D]) -> void:
	var mid := posmod((from + to) / 2, SAMPLES)
	var side := -1.0 if _rights[mid].dot(Vector3(sin(_yaw), 0, cos(_yaw))) > 0.0 else 1.0
	# 沿賽道每 0.17 單位一格
	var last := Vector3(INF, 0, 0)
	for i in range(from, to):
		var k := posmod(i, SAMPLES)
		var out := _rights[k] * side
		var p := _pts[k] + out * 0.36
		if p.distance_to(last) < 0.17 or _clearance(p) < 0.28:
			continue
		last = p
		_stand_points.append(p)
		var b := Basis(out.cross(Vector3.UP), Vector3.UP, -out)
		xforms.append(Transform3D(b, p))
		if xforms.size() % 2 == 0:
			for z: float in [-0.12, 0.12]:
				var at := p - out * z
				legs.append(Transform3D(Basis.from_scale(Vector3(0.014, p.y, 0.014)), Vector3(at.x, p.y * 0.5, at.z)))


## 一格看台：前低後高、屋頂前緣翹起。+Z 朝賽道。
func _stand_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := 0.078
	var profile := [Vector2(0.15, 0.0), Vector2(0.15, 0.09), Vector2(0.02, 0.2), Vector2(0.05, 0.27), Vector2(-0.15, 0.31), Vector2(-0.15, 0.0)]
	for i in profile.size():
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[(i + 1) % profile.size()]
		var d := b - a
		var out := Vector3(0, -d.x, d.y).normalized()
		_tri(st, Vector3(-x, a.y, a.x), Vector3(x, a.y, a.x), Vector3(x, b.y, b.x), out)
		_tri(st, Vector3(-x, a.y, a.x), Vector3(x, b.y, b.x), Vector3(-x, b.y, b.x), out)
	for s: float in [-1.0, 1.0]:
		var hub := Vector3(s * x, 0.12, -0.08)
		for i in profile.size():
			var a: Vector2 = profile[i]
			var b: Vector2 = profile[(i + 1) % profile.size()]
			_tri(st, hub, Vector3(s * x, a.y, a.x), Vector3(s * x, b.y, b.x), Vector3(s, 0, 0))
	return st.commit()


## 起終點：橫跨路面的白線，以及標示行駛方向的文字。
func _build_start() -> void:
	var dir := Vector3.UP.cross(_rights[0])
	var p := _pts[0]
	var line := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(ROAD_HALF * 3.4, 0.03, 0.045)
	line.mesh = box
	line.material_override = _unshaded(UiStyle.TEXT)
	line.transform = Transform3D(Basis(_rights[0], Vector3.UP, -dir), p + Vector3.UP * 0.02)
	_model.add_child(line)

	# 文字放在靠鏡頭那一側的地面（另一側會被光牆擋住）；放不下就只留白線
	var front := 1.0 if _rights[0].dot(Vector3(sin(_yaw), 0, cos(_yaw))) > 0.0 else -1.0
	var at := Vector3.ZERO
	var room := 0.0
	for lateral: float in [0.86, 1.2]:
		var q := p + _rights[0] * lateral * front
		var clear := INF
		for e: float in [-1.0, -0.5, 0.0, 0.5, 1.0, 1.5]:
			clear = minf(clear, _clearance(q + dir * e))
		if clear > room + 0.1:
			room = clear
			at = q
	if room < 0.35:
		return
	at.y = 0.03
	_take(at, Vector2(1.5, 0.3))
	_fit_points.append(at)
	_start_label = Label3D.new()
	_start_label.font = UiStyle.mono()
	_start_label.font_size = 40
	_start_label.outline_size = 0
	_start_label.pixel_size = 0.0062
	_start_label.modulate = UiStyle.TEXT
	_start_label.double_sided = true
	# 文字沿直線方向，但要讓鏡頭看起來是正的
	var cam_right := Vector3(cos(_yaw), 0, -sin(_yaw))
	var text_right := dir if dir.dot(cam_right) >= 0.0 else -dir
	_start_forward = text_right == dir
	# 往鏡頭方向立起一些，低角度才看得清楚
	var flat := Basis(text_right, Vector3.UP.cross(text_right), Vector3.UP)
	_start_label.transform = Transform3D(Basis(text_right, deg_to_rad(40.0)) * flat, at + Vector3.UP * 0.15)
	_model.add_child(_start_label)


## 遠離賽道的小樹 / 樓房，讓底座不會太空。
func _build_scenery() -> void:
	if _def.style == TrackDefinition.Style.DESERT:
		return
	var city := _def.style == TrackDefinition.Style.CITY
	var rng := RandomNumberGenerator.new()
	rng.seed = _def.env_seed
	var xforms: Array[Transform3D] = []
	for k in 90:
		var p := Vector3(rng.randf_range(-6.5, 6.5), 0, rng.randf_range(-6.5, 6.5))
		if _clearance(p) < 0.85 or (_start_label and _start_label.position.distance_to(p) < 1.8):
			continue
		var h := rng.randf_range(0.1, 0.42) if city else rng.randf_range(0.14, 0.24)
		var w := rng.randf_range(0.14, 0.26) if city else h * 0.5
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled_local(Vector3(w, h, w))
		xforms.append(Transform3D(b, p + Vector3.UP * h * 0.5))
	var mesh: PrimitiveMesh
	if city:
		mesh = BoxMesh.new()
	else:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.5
		cone.height = 1.0
		cone.radial_segments = 6
		cone.rings = 0
		mesh = cone
	_add_multimesh("Scenery", mesh, xforms, SCENERY_COLOR)


## 最高 / 最低點的標示：與最低點的實際高度差（公尺）。平坦賽道不標。
func _build_height_marks() -> void:
	if _relief_m < 1.0:
		return
	var hi := 0
	var lo := 0
	for i in SAMPLES:
		if _pts[i].y > _pts[hi].y:
			hi = i
		if _pts[i].y < _pts[lo].y:
			lo = i
	for k: Array in [[hi, "▲ +%d m" % roundi(_relief_m)], [lo, "▼ 0 m"]]:
		var p := _pts[k[0]]
		_pole(p, 0.62, UiStyle.TEXT)
		var top := p + Vector3.UP * 0.76
		var l := Label3D.new()
		l.text = k[1]
		l.font = UiStyle.mono()
		l.font_size = 48
		l.outline_size = 12
		l.outline_modulate = Color(UiStyle.BG, 0.8)
		l.pixel_size = 0.0052
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.position = top
		_model.add_child(l)
		_take(top, Vector2(0.65, 0.16))
		_fit_points.append(top + Vector3.UP * 0.15)


## 從 from 往上 height 的細柱。
func _pole(from: Vector3, height: float, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.018, height, 0.018)
	mi.mesh = box
	mi.material_override = _unshaded(color)
	mi.position = from + Vector3.UP * height * 0.5
	_model.add_child(mi)


## 世界座標 → 初始方位的鏡頭座標（忽略透視，只用來估計誰擋住誰）。
func _to_view(p: Vector3) -> Vector2:
	var v := (Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, -PITCH)).transposed() * p
	return Vector2(v.x, v.y)


func _take(at: Vector3, half: Vector2) -> void:
	_taken.append(Rect2(_to_view(at) - half, half * 2.0))


## 三塊分段立牌：放在該分段旁邊，選畫面上最不會擋到賽道、看台和其他文字的位置。
func _build_signs() -> void:
	var solid := PackedVector2Array()
	for i in range(0, SAMPLES, 3):
		solid.append(_to_view(_pts[i]))
	for p in _stand_points:
		solid.append(_to_view(p + Vector3.UP * 0.15))
	# 光牆也盡量不要擋到，但比路面不重要
	var walls := PackedVector2Array()
	for i in range(0, SAMPLES, 3):
		walls.append(_to_view(_pts[i] * Vector3(1.0, 0.45, 1.0)))
	var half := Vector2(SIGN_SIZE.x * 0.5 + 0.1, 0.36)
	for s in 3:
		var best := Vector3.ZERO
		var best_cost := INF
		for f in range(1, 12):
			var i := int(SAMPLES * (s + f / 12.0) / 3.0)
			for lateral: float in [-2.2, -1.6, -1.0, -0.5, 0.5, 1.0, 1.6, 2.2]:
				for lift: float in [0.1, 0.7]:
					var p := _pts[i] + _rights[i] * lateral + Vector3.UP * lift
					var area := Rect2(_to_view(p) - half, half * 2.0)
					var cost := absf(f - 6) * 0.1 + absf(lateral) * 0.5 + lift * 0.5
					for q in solid:
						if area.has_point(q):
							cost += 1.0
					for q in walls:
						if area.has_point(q):
							cost += 0.4
					for t in _taken:
						if area.intersects(t):
							cost += 8.0
					if cost < best_cost:
						best_cost = cost
						best = p
		_take(best, half)
		var right := Vector3(cos(_yaw), 0, -sin(_yaw))
		for e: float in [-0.8, 0.8]:
			var foot := best + right * e
			foot.y = 0.0
			_pole(foot, best.y, POLE_COLOR)
		_add_sign(s, best)


func _add_sign(s: int, at: Vector3) -> void:
	var pivot := Node3D.new()
	pivot.position = at
	pivot.rotation.y = _yaw
	_model.add_child(pivot)
	var tilt := Node3D.new()
	tilt.rotation.x = deg_to_rad(48.0)
	pivot.add_child(tilt)
	var slab := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = SIGN_SIZE
	slab.mesh = box
	slab.material_override = _flat_material(SIGN_COLOR)
	tilt.add_child(slab)
	# 立牌前緣一條分段色
	var trim := MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(SIGN_SIZE.x, 0.03, 0.03)
	trim.mesh = bar
	trim.position = Vector3(0, -SIGN_SIZE.y * 0.5, SIGN_SIZE.z * 0.5)
	trim.material_override = _unshaded(UiStyle.SECTOR_COLORS[s])
	tilt.add_child(trim)
	var l := Label3D.new()
	l.font = UiStyle.mono()
	l.font_size = 64
	l.outline_size = 0
	l.pixel_size = 0.0051
	l.modulate = UiStyle.SECTOR_COLORS[s]
	l.position.y = SIGN_SIZE.y * 0.5 + 0.006
	l.rotation.x = -PI * 0.5
	tilt.add_child(l)
	_signs.append(pivot)
	_sign_labels.append(l)
	var r := Vector3(cos(_yaw), 0, -sin(_yaw)) * SIGN_SIZE.x * 0.5
	_fit_points.append(at + r)
	_fit_points.append(at - r)


func _apply_language() -> void:
	for s in _sign_labels.size():
		_sign_labels[s].text = I18n.f("SECTOR %d", s + 1)
	if _start_label:
		var words := I18n.t("START / FINISH")
		_start_label.text = words + "  >>>" if _start_forward else "<<<  " + words


func _add_mesh(node_name: String, mesh: Mesh, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	_model.add_child(mi)


func _add_multimesh(node_name: String, mesh: Mesh, xforms: Array[Transform3D], color: Color) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.name = node_name
	mi.multimesh = mm
	mi.material_override = _flat_material(color)
	_model.add_child(mi)


static func _flat_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _unshaded(color: Color) -> StandardMaterial3D:
	var m := _flat_material(color)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


# ---------------------------------------------------------------- 鏡頭與動畫

func _process(delta: float) -> void:
	if _pts.is_empty() or not is_visible_in_tree():
		return
	_idle += delta
	if not _drag and _idle >= RESUME_DELAY:
		_sway_t += delta
	if _reveal_t < REVEAL_TIME:
		_reveal_t += delta
		progress = ease(clampf(_reveal_t / REVEAL_TIME, 0.0, 1.0), -1.8)
	if progress >= 1.0:
		_pulse = fposmod(_pulse + delta / 7.0, 1.0)
		_ribbon_mat.set_shader_parameter(&"pulse", _pulse)
	else:
		_ribbon_mat.set_shader_parameter(&"pulse", -1.0)
	_update_camera(2)


func _update_camera(iterations: int) -> void:
	var yaw := _yaw + SWAY * sin(_sway_t * TAU / SWAY_PERIOD)
	for s in _signs:
		s.rotation.y = yaw
	var b := _fit(yaw, iterations)
	camera.transform = Transform3D(b, b * Vector3(_shift.x, _shift.y, _dist))


## 自動取景：算出所有取景點投影後的範圍，調整距離與平移讓它剛好落在 focus 內。
## 回傳鏡頭方向。
func _fit(yaw: float, iterations: int) -> Basis:
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -PITCH)
	if size.x < 2.0 or size.y < 2.0:
		return b  # 還沒排版，等 resized 再取景
	var inv := b.transposed()
	var tan_v := tan(deg_to_rad(FOV) * 0.5)
	var tan_h := tan_v * size.x / size.y
	var target := Vector2(focus.get_center().x * 2.0 - 1.0, 1.0 - focus.get_center().y * 2.0)
	var local := PackedVector3Array()
	for p in _fit_points:
		local.append(inv * p)
	for it in iterations:
		var mn := Vector2(INF, INF)
		var mx := -mn
		for v in local:
			var depth := maxf(_dist - v.z, 0.5)
			var q := Vector2((v.x - _shift.x) / (depth * tan_h), (v.y - _shift.y) / (depth * tan_v))
			mn = mn.min(q)
			mx = mx.max(q)
		var ratio := maxf((mx.x - mn.x) / (focus.size.x * 2.0), (mx.y - mn.y) / (focus.size.y * 2.0))
		_dist = clampf(_dist * ratio, 6.0, 80.0)
		var off := (mn + mx) * 0.5 / ratio - target
		_shift += Vector2(off.x * tan_h, off.y * tan_v) * _dist
	return b


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		_idle = 0.0
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		_yaw = wrapf(_yaw - event.relative.x * 0.008, -PI, PI)
		_idle = 0.0
		accept_event()
