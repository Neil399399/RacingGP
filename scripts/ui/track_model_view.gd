class_name TrackModelView
extends SubViewportContainer
## 3D 賽道沙盤（選擇賽道、Loading 共用）：斜俯視的立體賽道，依 S1 / S2 / S3 上色，
## 周圍有看台、緩衝區、分段立牌與街道底圖。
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

## 模型大小：賽道最長邊縮放成這麼多單位
const MODEL_SIZE := 10.0
const SAMPLES := 480
const ROAD_HALF := 0.085
const GLOW_HALF := 0.34
const ROAD_Y := 0.05
## 高低差放大倍率與上限（單位）：照實際比例幾乎看不出起伏
const HEIGHT_SCALE := 2.5
const HEIGHT_MAX := 0.95
const FOV := 30.0
const PITCH := deg_to_rad(47.0)
const SWAY := deg_to_rad(14.0)
const SWAY_PERIOD := 26.0
const REVEAL_TIME := 1.3
const RESUME_DELAY := 2.5
const SIGN_SIZE := Vector3(2.1, 0.1, 0.52)

const STAND_COLOR := Color("4a2a4d")
const STAND_BASE_COLOR := Color("241a35")
const SIGN_COLOR := Color("1a1c3d")
const RUNOFF_COLOR := Color("4d7f96")
const SKIRT_COLOR := Color("1c3557")
const SCENERY_COLOR := Color("1b3150")

var viewport: SubViewport
var camera: Camera3D
var _def: TrackDefinition
var _model: Node3D
var _ribbon_mat := ShaderMaterial.new()
var _glow_mat := ShaderMaterial.new()
var _floor_mat := ShaderMaterial.new()
var _signs: Array[Node3D] = []
var _sign_labels: Array[Label3D] = []
var _start_label: Label3D

# 模型座標的中心線取樣（等距、閉合）
var _pts := PackedVector3Array()
var _rights := PackedVector3Array()
var _fit_points := PackedVector3Array()
var _stand_points := PackedVector3Array()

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
	_floor_mat.shader = load("res://resources/shaders/track_model_floor.gdshader")
	for m: ShaderMaterial in [_ribbon_mat, _glow_mat]:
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
	if _def == null or _def.points.size() < 3:
		return
	_sample_centerline()
	for i in range(0, SAMPLES, 6):
		_fit_points.append(_pts[i])
	_yaw = _best_yaw()
	_sway_t = 0.0
	_idle = RESUME_DELAY
	_build_road()
	_build_runoff()
	_build_stands()
	_build_start()
	_build_scenery()
	_build_signs()
	_apply_language()
	_floor_mat.set_shader_parameter(&"street_scale", 0.75 if _def.style == TrackDefinition.Style.CITY else 0.42)
	_floor_mat.set_shader_parameter(&"seed", Vector2(_def.env_seed % 97, _def.env_seed % 89))
	_dist = 20.0
	_shift = Vector2.ZERO
	_update_camera(12)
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
	var ext := mx - mn
	var s := MODEL_SIZE / maxf(ext.x, ext.y)
	var hs := minf(s * HEIGHT_SCALE, HEIGHT_MAX / maxf(h_max - h_min, 0.01))
	var mid := (mn + mx) * 0.5
	for i in SAMPLES:
		var q := (flat[i] - mid) * s
		_pts.append(Vector3(q.x, ROAD_Y + (heights[i] - h_min) * hs, q.y))
	_rights.resize(SAMPLES)
	for i in SAMPLES:
		var d := _pts[(i + 1) % SAMPLES] - _pts[(i - 1 + SAMPLES) % SAMPLES]
		_rights[i] = Vector3(-d.z, 0.0, d.x).normalized()


## 選一個讓賽道在 focus 內看起來最大的方位；差不多大時，起終點線朝向鏡頭的優先。
func _best_yaw() -> float:
	var best := 0.0
	var best_score := INF
	for k in 24:
		var yaw := TAU * k / 24.0
		_dist = 20.0
		_shift = Vector2.ZERO
		_fit(yaw, 5)
		var score := _dist * (1.0 - 0.05 * signf(_pts[0].x * sin(yaw) + _pts[0].z * cos(yaw)))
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
	var skirt := SurfaceTool.new()
	skirt.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 從別段賽道上方跨過的地方（例如鈴鹿的 8 字交叉）不做側牆，留出橋洞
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
		for side: float in [-1.0, 1.0]:
			var a := _pts[i] + _rights[i] * side * ROAD_HALF
			var b := _pts[j] + _rights[j] * side * ROAD_HALF
			var out := _rights[i] * side
			_tri(skirt, a, b, Vector3(b.x, 0, b.z), out)
			_tri(skirt, a, Vector3(b.x, 0, b.z), Vector3(a.x, 0, a.z), out)
	_add_mesh("Skirt", skirt.commit(), _flat_material(SKIRT_COLOR))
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


## 彎道外側的淺色緩衝區：從路邊往外斜降到地面。
func _build_runoff() -> void:
	var width := PackedFloat32Array()
	for i in SAMPLES:
		width.append(clampf(_turn(i) * 0.55, -0.55, 0.55))
	width = Track._smooth_loop(width, 5.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer := PackedVector3Array()
	for i in SAMPLES:
		var w := width[i]
		var p := _pts[i]
		if absf(w) > 0.06:
			p = _pts[i] - _rights[i] * (signf(w) * ROAD_HALF + w)
			# 旁邊就是另一段賽道時不要蓋過去
			if _clearance(p, i, 24) < ROAD_HALF * 1.6 + absf(w) * 0.5:
				p = _pts[i]
		p.y = 0.012 if p != _pts[i] else _pts[i].y - 0.01
		outer.append(p)
	for i in SAMPLES:
		var j := (i + 1) % SAMPLES
		if signf(width[i]) != signf(width[j]):
			continue
		var low := Vector3.DOWN * 0.01
		var a := _pts[i] + low
		var b := _pts[j] + low
		_tri(st, a, b, outer[j], Vector3.UP)
		_tri(st, a, outer[j], outer[i], Vector3.UP)
	for i in range(0, SAMPLES, 4):
		if outer[i].distance_to(_pts[i]) > 0.2:
			_fit_points.append(outer[i])
	_add_mesh("Runoff", st.commit(), _flat_material(RUNOFF_COLOR))


## 看台：起終點直線兩側 + 幾個大彎外側，一格一格的斜頂小屋沿賽道排列。
func _build_stands() -> void:
	var xforms: Array[Transform3D] = []
	var bases: Array[Transform3D] = []
	for side: float in [-1.0, 1.0]:
		_stand_row(-20, 14, side, xforms, bases)
	var used: Array[int] = [0]
	for k in 5:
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
		# 放在彎前的外側，不擋住彎道本身
		_stand_row(best - 26, best - 8, -signf(_turn(best, 8)), xforms, bases)
	_add_multimesh("Stands", _stand_mesh(), xforms, STAND_COLOR)
	var box := BoxMesh.new()
	_add_multimesh("StandBases", box, bases, STAND_BASE_COLOR)


func _stand_row(from: int, to: int, side: float, xforms: Array[Transform3D], bases: Array[Transform3D]) -> void:
	# 沿賽道每 0.17 單位一格
	var last := Vector3(INF, 0, 0)
	for i in range(from, to):
		var k := posmod(i, SAMPLES)
		var out := _rights[k] * side
		var p := _pts[k] + out * 0.42
		if p.distance_to(last) < 0.17:
			continue
		if _clearance(p) < 0.33:
			continue
		last = p
		_stand_points.append(p)
		var b := Basis(out.cross(Vector3.UP), Vector3.UP, -out)
		xforms.append(Transform3D(b, p))
		bases.append(Transform3D(b.scaled_local(Vector3(0.16, p.y, 0.3)), Vector3(p.x, p.y * 0.5, p.z)))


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


## 起終點：橫跨路面的白線、行駛方向箭頭與地面文字。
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

	# 文字放在看台後面比較空的那一側；兩側都放不下就只留白線
	var at := Vector3.ZERO
	var room := 0.0
	for lateral: float in [0.86, -0.86, 1.2, -1.2]:
		var q := p + _rights[0] * lateral
		var clear := INF
		for e: float in [-1.0, -0.5, 0.0, 0.5, 1.0, 1.5]:
			clear = minf(clear, _clearance(q + dir * e))
		if clear > room + 0.1:
			room = clear
			at = q
	if room < 0.35:
		return
	at.y = 0.03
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
	_start_label.transform = Transform3D(Basis(text_right, Vector3.UP.cross(text_right), Vector3.UP), at)
	_model.add_child(_start_label)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 0.1
	for k in 3:
		var tip := at + dir * (1.4 + k * 0.11)
		for s: float in [-1.0, 1.0]:
			var back := tip - dir * w + _rights[0] * s * w
			var thick := -dir * 0.055
			for v: Vector3 in [tip, back, back + thick, tip, back + thick, tip + thick]:
				st.add_vertex(v)
	_add_mesh("Chevrons", st.commit(), _unshaded(UiStyle.TEXT))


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
		if _clearance(p) < 0.85:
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


## 三塊分段立牌：各自放在該分段旁邊、離賽道與其他立牌都夠遠的位置。
func _build_signs() -> void:
	var cam_right := Vector3(cos(_yaw), 0, -sin(_yaw))
	var placed: Array[Vector3] = []
	if _start_label:
		placed.append(_start_label.position)
	for s in 3:
		var best := Vector3.ZERO
		var best_score := -INF
		for f in range(1, 12):
			var i := int(SAMPLES * (s + f / 12.0) / 3.0)
			for lateral: float in [-1.5, -1.0, 1.0, 1.5]:
				var p := _pts[i] + _rights[i] * lateral
				p.y = 0.0
				var clear := INF
				for e: float in [-0.9, -0.3, 0.3, 0.9]:
					var q := p + cam_right * e
					clear = minf(clear, _clearance(q))
					for sp in _stand_points:
						clear = minf(clear, Vector2(q.x - sp.x, q.z - sp.z).length() - 0.1)
				# 空間夠就好；其次靠近分段中間、不要離模型中心太遠
				var score := minf(clear, 0.7) * 10.0 - absf(f - 6) * 0.12 - p.length() * 0.15
				for o in placed:
					score -= maxf(0.0, 2.3 - o.distance_to(p)) * 4.0
				if score > best_score:
					best_score = score
					best = p
		placed.append(best)
		_add_sign(s, best)


func _add_sign(s: int, at: Vector3) -> void:
	var pivot := Node3D.new()
	pivot.position = at
	pivot.rotation.y = _yaw
	_model.add_child(pivot)
	var tilt := Node3D.new()
	tilt.position.y = 0.24
	tilt.rotation.x = deg_to_rad(32.0)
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
		_start_label.text = I18n.t("START / FINISH")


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
