@tool
class_name Track
extends Node3D
## 把賽道蓋成場景：路面 / 緩衝區網格（含碰撞）、紅白路緣石（只放在彎道）、起終點線、
## 發車格與分段標記。周邊環境（含起伏地形）由 TrackEnvironment 依風格生成。
##
## 賽道資料來自 TrackDefinition（resources/tracks/*.tres）。長度、位置、彎道、分段、賽車線等
## 都在 TrackGeometry（geometry）裡，要查就直接問它，這裡不另外算。
## 節點要放在原點：幾何的座標就是世界座標。

## 要建的賽道。留空時：遊戲中用 GameState 選到的賽道，編輯器中用測試賽道。
@export var definition: TrackDefinition:
	set(v):
		definition = v
		if Engine.is_editor_hint() and is_inside_tree():
			_rebuild()
@export var kerb_width := 1.2
@export var kerb_stripe_length := 1.6
## 曲率半徑小於此值（公尺）的路段才放路緣石。
@export var kerb_max_radius := 220.0

# 以 load() 而非 preload()：preload 在多執行緒背景載入時可能和其他執行緒搶同一資源而失敗
const VERTEX_COLOR_MAT_PATH := "res://resources/materials/vertex_color.tres"
const CARBON_MAT_PATH := "res://resources/materials/carbon.tres"
const ASPHALT_MAT_PATH := "res://resources/materials/asphalt.tres"
const RUNOFF_MAT_PATH := "res://resources/materials/runoff.tres"
const ROAD_TOP := 0.06
const KERB_TOP := 0.075
## 緩衝區比路面低一點
const RUNOFF_TOP := 0.0
const RUNOFF_BLEND_START := 0.75
## 路面網格沿線間距（公尺）
const SURFACE_STEP := 2.0
## 發車格：22 格左右交錯。桿位車輛中心在起終點線後 GRID_FIRST 公尺，之後每格再往後 GRID_GAP 公尺
const GRID_SLOTS := 22
const GRID_FIRST := 16.0
const GRID_GAP := 8.0
const GRID_SLOT_WIDTH := 2.7
## 格線前緣在車輛中心前方多遠（車長 5.6 m，車頭剛好在線後）
const GRID_NOSE := 3.05

@onready var path: Path3D = $TrackPath

var def: TrackDefinition
var geometry: TrackGeometry
var _decor: Node3D
## 合法範圍（護牆在哪裡、哪裡算出界）
var bounds: TrackBounds
var environment: TrackEnvironment


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	def = definition
	if def == null:
		if Engine.is_editor_hint() or not has_node(^"/root/GameState"):
			def = load("res://resources/tracks/test_circuit.tres")
		else:
			def = get_node(^"/root/GameState").get_selected_track()
	geometry = TrackGeometry.new(def)
	path.curve = geometry.curve
	_build_decorations()


# ---------------------------------------------------------------- 裝飾（路緣石 / 起終點 / 分段）

func _build_decorations() -> void:
	if _decor:
		_decor.free()
	_decor = Node3D.new()
	_decor.name = "Generated"
	add_child(_decor)
	_build_surfaces()
	_build_kerbs()
	_build_start_line()
	_build_grid()
	_build_speed_line()
	for i in range(1, TrackGeometry.SECTORS):
		_build_sector_marker(geometry.sector_start(i), "S%d" % i, Color(0.95, 0.8, 0.1))
	bounds = TrackBounds.new(geometry)
	environment = TrackEnvironment.new()
	environment.name = "Environment"
	_decor.add_child(environment)
	environment.build(self, def)


## 路面上（橫向 lateral、高出路面 height）的點。
func _on_surface(f: Array, lateral: float, height: float) -> Vector3:
	return f[0] + f[2] * lateral + f[3] * height


# ---------------------------------------------------------------- 路面

## 路面與緩衝區網格（含碰撞）。橫斷面在側傾後的路面座標系內是平的：
## 路面頂 ROAD_TOP，兩側往下 0.4 m；緩衝區頂 RUNOFF_TOP，外緣斜坡往下接地形。
func _build_surfaces() -> void:
	var w := geometry.road_half_width
	var r := geometry.road_half_width + geometry.runoff_width
	var e := geometry.surface_edge
	var ramp := geometry.has_ramp
	var n := maxi(8, int(geometry.length / SURFACE_STEP))
	var frames: Array = []
	for i in n + 1:
		frames.append(geometry.frame_at(geometry.length * i / n))
	var covered := {}
	for side in [-1.0, 1.0]:
		covered[side] = frames.map(func(f: Array) -> bool: return _on_other_road(f, side * (w + r) * 0.5))
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var runoff := SurfaceTool.new()
	runoff.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var a: Array = frames[i]
		var b: Array = frames[i + 1]
		var oa := geometry.length * i / n
		var ob := geometry.length * (i + 1) / n
		# 路面頂與兩側
		var la := geometry.racing_line_at(oa)
		var lb := geometry.racing_line_at(ob)
		_strip(road, a, b, -w, ROAD_TOP, w, ROAD_TOP, a[3], [Vector2(-w, oa), Vector2(w, oa), Vector2(-w, ob), Vector2(w, ob)], [la, lb])
		for side in [-1.0, 1.0]:
			_strip(road, a, b, side * w, ROAD_TOP, side * w, -0.4, a[2] * side)
			if covered[side][i] or covered[side][i + 1]:
				continue
			# 緩衝區：平面段 + 斜坡（或平鋪到牆）
			_strip(runoff, a, b, side * w, RUNOFF_TOP, side * r, RUNOFF_TOP, a[3], [Vector2(0, oa), Vector2(r - w, oa), Vector2(0, ob), Vector2(r - w, ob)])
			if ramp:
				_strip(runoff, a, b, side * r, RUNOFF_TOP, side * e, -0.5, a[3], [Vector2(r - w, oa), Vector2(e - w, oa), Vector2(r - w, ob), Vector2(e - w, ob)])
			else:
				_strip(runoff, a, b, side * r, RUNOFF_TOP, side * e, RUNOFF_TOP, a[3])
				_strip(runoff, a, b, side * e, RUNOFF_TOP, side * e, -0.5, a[2] * side)
	for pair in [[road, _road_material(), "Road", Surfaces.ASPHALT], [runoff, _runoff_material(ramp), "Runoff", Surfaces.RUNOFF]]:
		var st: SurfaceTool = pair[0]
		st.generate_normals()
		var mesh := st.commit()
		mesh.surface_set_material(0, pair[1])
		var body := _add_static_mesh(pair[2], mesh, pair[3])
		(body.get_child(0) as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 緩衝區的這一點是不是落在隔壁路段的路面上（巴庫有兩段靠得比路寬還近）。
## 那裡不能鋪緩衝區，不然會蓋住隔壁的柏油，開在上面會被當成出界。
func _on_other_road(f: Array, lateral: float) -> bool:
	var at := _on_surface(f, lateral, 0.0)
	return geometry.curve.get_closest_point(at).distance_to(at) < geometry.road_half_width - 0.2


func _road_material() -> ShaderMaterial:
	var m := (load(ASPHALT_MAT_PATH) as ShaderMaterial).duplicate() as ShaderMaterial
	m.set_shader_parameter(&"half_width", geometry.road_half_width)
	return m


## 緩衝區材質：有斜坡接地形時，外緣逐漸混入該賽道的草地 / 沙地。
func _runoff_material(blend: bool) -> ShaderMaterial:
	var m := (load(RUNOFF_MAT_PATH) as ShaderMaterial).duplicate() as ShaderMaterial
	if not blend:
		return m
	var ground := load(TrackEnvironment.GROUND_MATS[def.style]) as ShaderMaterial
	for param: String in ["albedo_tex", "normal_tex", "roughness_tex", "tint", "macro_tint", "tile_size", "detail_scale", "variation_size", "macro_strength", "normal_strength"]:
		var v: Variant = ground.get_shader_parameter(param)
		if v != null:
			m.set_shader_parameter("ground_" + param, v)
	var spec: Variant = ground.get_shader_parameter(&"specular_amount")
	if spec != null:
		m.set_shader_parameter(&"ground_specular", spec)
	m.set_shader_parameter(&"blend_start", geometry.runoff_width * RUNOFF_BLEND_START)
	return m


## 沿線一段的四邊形：兩端 frame 上，從 (l0, h0) 到 (l1, h1) 的橫斷面線段掃過去，正面朝 out。
## uv = [a 端起點, a 端終點, b 端起點, b 端終點]；uv2 = [a 端, b 端]。
func _strip(st: SurfaceTool, a: Array, b: Array, l0: float, h0: float, l1: float, h1: float, out: Vector3, uv := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO], uv2 := [Vector2.ZERO, Vector2.ZERO]) -> void:
	var p0 := [_on_surface(a, l0, h0), uv[0], uv2[0]]
	var p1 := [_on_surface(a, l1, h1), uv[1], uv2[0]]
	var q0 := [_on_surface(b, l0, h0), uv[2], uv2[1]]
	var q1 := [_on_surface(b, l1, h1), uv[3], uv2[1]]
	_tri_out(st, p0, q0, q1, out)
	_tri_out(st, p0, q1, p1, out)


## 加一個三角形（頂點 = [位置, UV, UV2]），並讓正面朝向 out（Godot 以順時針為正面）。
func _tri_out(st: SurfaceTool, a: Array, b: Array, c: Array, out: Vector3) -> void:
	if (b[0] - a[0]).cross(c[0] - a[0]).dot(out) > 0.0:
		var t := b
		b = c
		c = t
	for v: Array in [a, b, c]:
		st.set_uv(v[1])
		st.set_uv2(v[2])
		st.add_vertex(v[0])


# ---------------------------------------------------------------- 路面上的標線

## 賽道上的煞車參考線，依目前車速變色（見 SpeedLine）。
var speed_line: SpeedLine


func _build_speed_line() -> void:
	speed_line = SpeedLine.new()
	_decor.add_child(speed_line)
	speed_line.build(geometry)


## 路緣石要貼著實際的轉折放，所以取樣比找彎道時更近。
func _kerb_curvature(progress: float) -> float:
	return absf(geometry.curvature_at(progress, 6.0, 1.0))


func _build_kerbs() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := int(geometry.length / kerb_stripe_length)
	var threshold := 1.0 / kerb_max_radius
	var red := Color(0.85, 0.05, 0.05)
	var white := Color(0.95, 0.95, 0.95)
	var any := false
	for i in count:
		var o0 := i * kerb_stripe_length
		var o1 := (i + 1) * kerb_stripe_length if i < count - 1 else geometry.length
		# 彎道附近（前後 25m 內有夠急的曲率）才放
		var curv := maxf(_kerb_curvature(o0), maxf(_kerb_curvature(o0 - 25.0), _kerb_curvature(o0 + 25.0)))
		if curv < threshold:
			continue
		any = true
		var col := red if i % 2 == 0 else white
		var a: Array = geometry.frame_at(o0)
		var b: Array = geometry.frame_at(o1)
		for side in [-1.0, 1.0]:
			var in0 := _on_surface(a, side * geometry.road_half_width, KERB_TOP)
			var out0 := _on_surface(a, side * (geometry.road_half_width + kerb_width), KERB_TOP - 0.02)
			var in1 := _on_surface(b, side * geometry.road_half_width, KERB_TOP)
			var out1 := _on_surface(b, side * (geometry.road_half_width + kerb_width), KERB_TOP - 0.02)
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
	var cols := int(geometry.road_half_width * 2.0)
	var rows := 2
	var depth := 1.0
	for r in rows:
		var fa: Array = geometry.frame_at(r * depth * 0.5)
		var fb: Array = geometry.frame_at((r + 1) * depth * 0.5)
		for c in cols:
			var l0 := -geometry.road_half_width + c * (geometry.road_half_width * 2.0 / cols)
			var l1 := l0 + geometry.road_half_width * 2.0 / cols
			var p00 := _on_surface(fa, l0, ROAD_TOP + 0.006)
			var p01 := _on_surface(fa, l1, ROAD_TOP + 0.006)
			var p10 := _on_surface(fb, l0, ROAD_TOP + 0.006)
			var p11 := _on_surface(fb, l1, ROAD_TOP + 0.006)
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
	var f: Array = geometry.frame_at(0.0)
	var gantry := Node3D.new()
	gantry.name = "Gantry"
	_decor.add_child(gantry)
	gantry.transform = Transform3D(_upright_basis(f), f[0])
	var mat: Material = load(CARBON_MAT_PATH)
	for x: float in [-geometry.road_half_width - 2.0, geometry.road_half_width + 2.0]:
		_post(gantry, f, x, 7.0, 0.6, mat)
	_box(gantry, Vector3(geometry.road_half_width * 2.0 + 4.6, 1.2, 0.8), Vector3(0.0, 6.8, 0.0), mat)
	var lbl := Label3D.new()
	lbl.text = "START / FINISH"
	lbl.font_size = 96
	lbl.pixel_size = 0.01
	lbl.position = Vector3(0.0, 6.8, 0.45)  # +Z 一側面向來車
	gantry.add_child(lbl)


## 第 index 個發車格（0 = 桿位）的 [進度, 橫向位置]。桿位在第一個彎的外側（賽車線那一側）。
func grid_slot(index: int) -> Vector2:
	var pole_side := -1.0
	if not geometry.corners.is_empty() and geometry.corners[0].side < 0.0:
		pole_side = 1.0
	var side := pole_side if index % 2 == 0 else -pole_side
	return Vector2(geometry.length - GRID_FIRST - index * GRID_GAP, side * geometry.road_half_width * 0.48)


## 發車格白線：每格前緣一條橫線，兩端各往後一小段（ㄇ 字形）。
func _build_grid() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color(0.92, 0.92, 0.92)
	var w := GRID_SLOT_WIDTH * 0.5
	var line := 0.15
	for i in GRID_SLOTS:
		var slot := grid_slot(i)
		var front := slot.x + GRID_NOSE
		_paint(st, front, front + line, slot.y - w, slot.y + w, white)
		for side: float in [-1.0, 1.0]:
			var edge := slot.y + side * w
			_paint(st, front - 1.2, front, minf(edge, edge - side * line), maxf(edge, edge - side * line), white)
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, load(VERTEX_COLOR_MAT_PATH))
	var mi := MeshInstance3D.new()
	mi.name = "StartingGrid"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor.add_child(mi)


## 路面上的漆：進度 p0~p1、橫向 l0~l1 的矩形，跟著坡度與側傾。
func _paint(st: SurfaceTool, p0: float, p1: float, l0: float, l1: float, col: Color) -> void:
	var a: Array = geometry.frame_at(p0)
	var b: Array = geometry.frame_at(p1)
	var y := ROAD_TOP + 0.008
	_quad(st, _on_surface(a, l0, y), _on_surface(b, l0, y), _on_surface(b, l1, y), _on_surface(a, l1, y), col)


func _build_sector_marker(progress: float, text: String, color: Color) -> void:
	var f: Array = geometry.frame_at(progress)
	var holder := Node3D.new()
	holder.name = "Sector_" + text
	_decor.add_child(holder)
	holder.transform = Transform3D(_upright_basis(f), f[0])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.4
	for x: float in [-geometry.road_half_width - 1.8, geometry.road_half_width + 1.8]:
		_post(holder, f, x, 2.4, 0.3, mat)
	_box(holder, Vector3(geometry.road_half_width * 2.0, 0.01, 0.3), Vector3(0.0, ROAD_TOP + 0.004, 0.0), mat)
	# 地上的分段線跟著坡度與側傾
	var stripe := holder.get_child(holder.get_child_count() - 1) as Node3D
	stripe.basis = holder.basis.inverse() * Basis(f[2], f[3], -f[1])
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 128
	lbl.pixel_size = 0.01
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(geometry.road_half_width + 1.8, 3.2, 0.0)
	holder.add_child(lbl)


# ---------------------------------------------------------------- 工具

## 直立（不隨坡度傾斜）的 basis：門架 / 標示桿用。
func _upright_basis(f: Array) -> Basis:
	var fwd: Vector3 = f[1]
	fwd.y = 0.0
	fwd = fwd.normalized()
	return Basis(fwd.cross(Vector3.UP), Vector3.UP, -fwd)


## 直立的柱子：頂端在路面中心高度 + top，底部往下埋到側傾後的路面 / 地形以下。
func _post(parent: Node3D, f: Array, x: float, top: float, thick: float, mat: Material) -> void:
	var r: Vector3 = f[2]
	var ground := clampf(x, -geometry.surface_edge, geometry.surface_edge) * r.y / maxf(Vector2(r.x, r.z).length(), 0.01)
	var bottom := minf(ground, 0.0) - 0.6
	top = maxf(top, ground + top * 0.5)
	_box(parent, Vector3(thick, top - bottom, thick), Vector3(x, (top + bottom) * 0.5, 0.0), mat)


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
