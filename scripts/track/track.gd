@tool
class_name Track
extends Node3D
## 閉合賽道：Path3D 定義中心線，CSGPolygon3D 沿路徑擠出路面 / 緩衝區。
## 執行期另外以程式產生紅白路緣石（只放在彎道）、起終點線與分段標記，
## 並把 CSG 烘焙成靜態網格 + 碰撞，避免遊戲中 CSG 的額外成本。
##
## 在編輯器中可直接拖動 TrackPath 的曲線點來改賽道；
## 若曲線是空的，會從 control_points 自動產生（Catmull-Rom 平滑）。

## 俯視座標 (x, z)，依行駛方向排列；第 0 點附近是起終點直線。
@export var control_points := PackedVector2Array([
	Vector2(-250, 0), Vector2(-50, 0), Vector2(150, 0), Vector2(350, 0), Vector2(480, 0),
	Vector2(545, -12), Vector2(572, -45), Vector2(555, -80), Vector2(505, -92),
	Vector2(420, -115), Vector2(310, -175), Vector2(200, -215), Vector2(100, -245),
	Vector2(0, -225), Vector2(-100, -250), Vector2(-230, -260), Vector2(-350, -215),
	Vector2(-415, -130), Vector2(-400, -45), Vector2(-340, -8),
])
@export var road_half_width := 7.0
@export var kerb_width := 1.2
@export var kerb_stripe_length := 1.6
## 曲率半徑小於此值（公尺）的路段才放路緣石。
@export var kerb_max_radius := 220.0
## 起終點線在曲線上的位置（公尺）。
@export var start_offset := 120.0
## 在 Inspector 勾選即可依 control_points 重建曲線。
@export var regenerate_curve := false:
	set(v):
		if v and is_inside_tree():
			_build_curve()
			_build_decorations()

# 以 load() 而非 preload()：preload 在多執行緒背景載入時可能和其他執行緒搶同一資源而失敗
const VERTEX_COLOR_MAT_PATH := "res://resources/materials/vertex_color.tres"
const CARBON_MAT_PATH := "res://resources/materials/carbon.tres"
const ROAD_TOP := 0.06
const KERB_TOP := 0.075

@onready var path: Path3D = $TrackPath

var length := 0.0
var _decor: Node3D


func _ready() -> void:
	if path.curve == null:
		path.curve = Curve3D.new()
	if path.curve.point_count < 3:
		_build_curve()
	length = path.curve.get_baked_length()
	_build_decorations()
	if not Engine.is_editor_hint():
		_bake_csg.call_deferred()


# ---------------------------------------------------------------- 查詢 API

## 車輛在賽道上的進度（公尺，0 = 起終點線，往前遞增到 length）。
func get_progress(global_pos: Vector3) -> float:
	var raw := path.curve.get_closest_offset(path.to_local(global_pos))
	return fposmod(raw - start_offset, length)


## 依「進度」取得賽道上的 Transform（-Z 為行駛方向）。
func transform_at_progress(progress: float, lateral := 0.0, height := 0.0) -> Transform3D:
	var off := fposmod(progress + start_offset, length)
	var p := path.curve.sample_baked(off, true)
	var ahead := path.curve.sample_baked(fposmod(off + 2.0, length), true)
	var fwd := (ahead - p)
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	var basis := Basis(right, Vector3.UP, -fwd)
	return path.global_transform * Transform3D(basis, p + right * lateral + Vector3.UP * height)


## 找離某位置最近的賽道中心（重置車輛用）。
func reset_transform_near(global_pos: Vector3) -> Transform3D:
	return transform_at_progress(get_progress(global_pos), 0.0, 0.4)


# ---------------------------------------------------------------- 曲線

func _build_curve() -> void:
	var c := path.curve
	c.clear_points()
	var n := control_points.size()
	if n < 3:
		return
	for i in n + 1:  # 多加一個點與起點重合 → 閉合
		var idx := i % n
		var p := control_points[idx]
		var prev := control_points[(idx - 1 + n) % n]
		var next := control_points[(idx + 1) % n]
		var tangent := (next - prev).normalized()
		var len_in := p.distance_to(prev) / 3.0
		var len_out := p.distance_to(next) / 3.0
		c.add_point(
			Vector3(p.x, 0.0, p.y),
			Vector3(-tangent.x, 0.0, -tangent.y) * len_in,
			Vector3(tangent.x, 0.0, tangent.y) * len_out)
	c.bake_interval = 1.0
	length = c.get_baked_length()


# ---------------------------------------------------------------- 裝飾（路緣石 / 起終點 / 分段）

func _build_decorations() -> void:
	if _decor:
		_decor.free()
	_decor = Node3D.new()
	_decor.name = "Generated"
	add_child(_decor)
	length = path.curve.get_baked_length()
	_build_kerbs()
	_build_start_line()
	_build_sector_marker(length / 3.0, "S1", Color(0.95, 0.8, 0.1))
	_build_sector_marker(length * 2.0 / 3.0, "S2", Color(0.95, 0.8, 0.1))


func _frame(off: float) -> Array:
	var c := path.curve
	var p := c.sample_baked(fposmod(off, length), true)
	var a := c.sample_baked(fposmod(off + 1.0, length), true)
	var fwd := (a - p).normalized()
	return [p, fwd, fwd.cross(Vector3.UP)]


func _curvature(off: float) -> float:
	var f1: Vector3 = _frame(off - 6.0)[1]
	var f2: Vector3 = _frame(off + 6.0)[1]
	return f1.angle_to(f2) / 12.0  # 1/半徑


func _build_kerbs() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := int(length / kerb_stripe_length)
	var threshold := 1.0 / kerb_max_radius
	var red := Color(0.85, 0.05, 0.05)
	var white := Color(0.95, 0.95, 0.95)
	var any := false
	for i in count:
		var o0 := i * kerb_stripe_length
		var o1 := (i + 1) * kerb_stripe_length if i < count - 1 else length
		# 彎道附近（前後 25m 內有夠急的曲率）才放
		var curv := maxf(_curvature(o0), maxf(_curvature(o0 - 25.0), _curvature(o0 + 25.0)))
		if curv < threshold:
			continue
		any = true
		var col := red if i % 2 == 0 else white
		var a: Array = _frame(o0)
		var b: Array = _frame(o1)
		for side in [-1.0, 1.0]:
			var in0: Vector3 = a[0] + a[2] * side * road_half_width
			var out0: Vector3 = a[0] + a[2] * side * (road_half_width + kerb_width)
			var in1: Vector3 = b[0] + b[2] * side * road_half_width
			var out1: Vector3 = b[0] + b[2] * side * (road_half_width + kerb_width)
			in0.y = KERB_TOP; out0.y = KERB_TOP - 0.02; in1.y = KERB_TOP; out1.y = KERB_TOP - 0.02
			_quad(st, in0, in1, out1, out0, col)
	if not any:
		return
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, load(VERTEX_COLOR_MAT_PATH))
	_add_static_mesh("Kerbs", mesh, Surfaces.KERB)


func _build_start_line() -> void:
	# 黑白格起終點線
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 14
	var rows := 2
	var depth := 1.0
	for r in rows:
		var fa: Array = _frame(start_offset + r * depth * 0.5)
		var fb: Array = _frame(start_offset + (r + 1) * depth * 0.5)
		for c in cols:
			var l0 := -road_half_width + c * (road_half_width * 2.0 / cols)
			var l1 := l0 + road_half_width * 2.0 / cols
			var p00: Vector3 = fa[0] + fa[2] * l0
			var p01: Vector3 = fa[0] + fa[2] * l1
			var p10: Vector3 = fb[0] + fb[2] * l0
			var p11: Vector3 = fb[0] + fb[2] * l1
			p00.y = ROAD_TOP + 0.006; p01.y = p00.y; p10.y = p00.y; p11.y = p00.y
			var col := Color.WHITE if (r + c) % 2 == 0 else Color(0.05, 0.05, 0.05)
			_quad(st, p00, p10, p11, p01, col)
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, load(VERTEX_COLOR_MAT_PATH))
	var mi := MeshInstance3D.new()
	mi.name = "StartLine"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor.add_child(mi)

	# 起點門架
	var f: Array = _frame(start_offset)
	var gantry := Node3D.new()
	gantry.name = "Gantry"
	_decor.add_child(gantry)
	gantry.transform = Transform3D(Basis(f[2], Vector3.UP, -f[1]), f[0])
	var mat: Material = load(CARBON_MAT_PATH)
	for x in [-road_half_width - 2.0, road_half_width + 2.0]:
		_box(gantry, Vector3(0.6, 7.0, 0.6), Vector3(x, 3.5, 0.0), mat)
	_box(gantry, Vector3(road_half_width * 2.0 + 4.6, 1.2, 0.8), Vector3(0.0, 6.8, 0.0), mat)
	var lbl := Label3D.new()
	lbl.text = "START / FINISH"
	lbl.font_size = 96
	lbl.pixel_size = 0.01
	lbl.position = Vector3(0.0, 6.8, 0.45)  # +Z 一側面向來車
	gantry.add_child(lbl)


func _build_sector_marker(progress: float, text: String, color: Color) -> void:
	var f: Array = _frame(progress + start_offset)
	var holder := Node3D.new()
	holder.name = "Sector_" + text
	_decor.add_child(holder)
	holder.transform = Transform3D(Basis(f[2], Vector3.UP, -f[1]), f[0])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.4
	for x in [-road_half_width - 1.8, road_half_width + 1.8]:
		_box(holder, Vector3(0.3, 2.4, 0.3), Vector3(x, 1.2, 0.0), mat)
	_box(holder, Vector3(road_half_width * 2.0, 0.01, 0.3), Vector3(0.0, ROAD_TOP + 0.004, 0.0), mat)
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 128
	lbl.pixel_size = 0.01
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(road_half_width + 1.8, 3.2, 0.0)
	holder.add_child(lbl)


# ---------------------------------------------------------------- 烘焙 CSG

func _bake_csg() -> void:
	for child in get_children():
		var csg := child as CSGShape3D
		if csg == null or not csg.has_method(&"bake_static_mesh"):
			continue
		var mesh: ArrayMesh = csg.bake_static_mesh()
		var shape: ConcavePolygonShape3D = csg.bake_collision_shape()
		if mesh == null or shape == null or mesh.get_surface_count() == 0:
			continue  # 保留 CSG 自己的碰撞
		if csg.material and mesh.surface_get_material(0) == null:
			mesh.surface_set_material(0, csg.material)
		var surface: StringName = csg.get_meta(&"surface", Surfaces.ASPHALT)
		var body := _add_static_mesh(String(csg.name) + "Baked", mesh, surface, shape)
		body.get_parent().remove_child(body)
		add_child(body)
		csg.queue_free()


# ---------------------------------------------------------------- 工具

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	st.set_color(col)
	_tri(st, a, b, c)
	_tri(st, a, c, d)


## 加一個三角形，並確保正面朝上（Godot 以順時針為正面）。
func _tri(st: SurfaceTool, p: Vector3, q: Vector3, r: Vector3) -> void:
	if (q - p).cross(r - p).y > 0.0:
		var tmp := q
		q = r
		r = tmp
	st.add_vertex(p)
	st.add_vertex(q)
	st.add_vertex(r)


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)


func _add_static_mesh(node_name: String, mesh: Mesh, surface: StringName, shape: Shape3D = null) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.set_meta(&"surface", surface)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	if not Engine.is_editor_hint():
		var cs := CollisionShape3D.new()
		cs.shape = shape if shape else mesh.create_trimesh_shape()
		body.add_child(cs)
	_decor.add_child(body)
	return body
