@tool
class_name Track
extends Node3D
## 閉合賽道：Path3D 定義中心線，CSGPolygon3D 沿路徑擠出路面 / 緩衝區。
## 執行期另外以程式產生紅白路緣石（只放在彎道）、起終點線與分段標記，
## 並把 CSG 烘焙成靜態網格 + 碰撞，避免遊戲中 CSG 的額外成本。
##
## 賽道資料來自 TrackDefinition（resources/tracks/*.tres）；中心線點以
## Catmull-Rom 平滑後寫入 Path3D；有高度剖面（elevation）時再沿曲線每 RESAMPLE_STEP 公尺
## 重新取樣成 3D 曲線，路面沿坡度起伏（左右保持水平，不做側傾）。
## 周邊環境（含起伏地形）由 TrackEnvironment 依風格生成。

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
const ROAD_TOP := 0.06
const KERB_TOP := 0.075
## 緩衝區比路面低一點：坡道上兩者的折線近似不同，避免緩衝區從路面冒出來
const RUNOFF_TOP := 0.0
const RUNOFF_RAMP := 3.0
## 有高度時，3D 曲線控制點間距（公尺）
const RESAMPLE_STEP := 4.0

@onready var path: Path3D = $TrackPath

var length := 0.0
var road_half_width := 7.0
var start_offset := 0.0
## 路面外側（含緩衝區）到護牆的距離設定，依風格而定
var runoff_width := 3.0
var wall_offset := 20.0
var def: TrackDefinition
var _decor: Node3D
var _baked := PackedVector3Array()
var _baked_off := PackedFloat64Array()


func _ready() -> void:
	_rebuild()
	if not Engine.is_editor_hint():
		_bake_csg.call_deferred()


func _rebuild() -> void:
	def = definition
	if def == null:
		if Engine.is_editor_hint() or not has_node(^"/root/GameState"):
			def = load("res://resources/tracks/test_circuit.tres")
		else:
			def = get_node(^"/root/GameState").get_selected_track()
	road_half_width = def.road_width * 0.5
	start_offset = def.start_offset
	match def.style:
		TrackDefinition.Style.CITY:
			runoff_width = 1.0
			wall_offset = road_half_width + 1.6
		TrackDefinition.Style.DESERT:
			runoff_width = 6.0
			wall_offset = road_half_width + 18.0
		_:
			runoff_width = 3.0
			wall_offset = road_half_width + 15.0
	var road := get_node_or_null(^"Road") as CSGPolygon3D
	if road:
		var w := road_half_width
		road.polygon = PackedVector2Array([Vector2(-w, -0.4), Vector2(-w, ROAD_TOP), Vector2(w, ROAD_TOP), Vector2(w, -0.4)])
	var runoff := get_node_or_null(^"Runoff") as CSGPolygon3D
	if runoff:
		var r := road_half_width + runoff_width
		# 外緣做成斜坡接到地形（地形比路面略低），車子開出去 / 開回來不會卡在台階上。
		# 街道賽牆就在旁邊、放不下斜坡：緩衝區平平延伸到牆底下。
		if wall_offset - r >= RUNOFF_RAMP:
			var e := r + RUNOFF_RAMP
			runoff.polygon = PackedVector2Array([Vector2(-e, -0.5), Vector2(-r, RUNOFF_TOP), Vector2(r, RUNOFF_TOP), Vector2(e, -0.5)])
		else:
			var e := wall_offset + 0.3
			runoff.polygon = PackedVector2Array([Vector2(-e, -0.5), Vector2(-e, RUNOFF_TOP), Vector2(e, RUNOFF_TOP), Vector2(e, -0.5)])
	if path.curve == null:
		path.curve = Curve3D.new()
	_build_curve()
	_build_decorations()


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
	var fwd := (ahead - p).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)  # 隨坡度前後傾斜
	var basis := Basis(right, up, -fwd)
	return path.global_transform * Transform3D(basis, p + right * lateral + up * height)


## 只在上一次進度附近搜尋最近點：交叉賽道（如 8 字形）或兩段賽道很接近時不會跳到另一段。
## 找不到（例如被重置到很遠的地方）時退回全域搜尋。
func get_progress_near(global_pos: Vector3, last_progress: float, window_m := 80.0) -> float:
	var n := _baked.size()
	if n == 0 or last_progress < 0.0:
		return get_progress(global_pos)
	var local := path.to_local(global_pos)
	var center := _baked_off.bsearch(fposmod(last_progress + start_offset, length))
	var half := int(window_m)
	var best := INF
	var best_i := center
	for k in range(-half, half + 1):
		var i := posmod(center + k, n)
		var d := _baked[i].distance_squared_to(local)
		if d < best:
			best = d
			best_i = i
	if best > 60.0 * 60.0:
		return get_progress(global_pos)
	# 在最近點前後的線段上投影，得到連續的進度
	var a := _baked[best_i]
	var j := (best_i + 1) % n
	var seg := _baked[j] - a
	var t := clampf((local - a).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
	var off := _baked_off[best_i] + t * seg.length()
	return fposmod(off - start_offset, length)


## 俯視中心線（x, z），從起終點線開始依行駛方向排列，給小地圖 / 環境用。
func centerline_2d(step := 10.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	var o := 0.0
	while o < length:
		var p := path.curve.sample_baked(fposmod(o + start_offset, length), true)
		out.append(Vector2(p.x, p.z))
		o += step
	return out


## 沿中心線每 step 公尺取樣的 3D 點（x, 高度, z），給環境生成地形用。
func centerline_3d(step := 10.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	var o := 0.0
	while o < length:
		out.append(path.curve.sample_baked(o, true))
		o += step
	return out


## 彎道清單（依進度排序）：每個元素 Vector2(開始進度, 結束進度)。
## 曲率半徑 < 160m 的連續路段算一個彎，轉向方向改變就拆成新的彎（例如減速彎）。
var corners: Array[Vector2] = []


func _detect_corners() -> void:
	corners.clear()
	var step := 5.0
	var threshold := 1.0 / 160.0
	var in_corner := false
	var start := 0.0
	var sign_cur := 0.0
	var o := 0.0
	while o < length:
		var a := _heading(o - 10.0)
		var b := _heading(o + 10.0)
		var rate := a.angle_to(b) / 20.0
		var on := absf(rate) > threshold
		if on and in_corner and signf(rate) != sign_cur and o - start > 30.0:
			corners.append(Vector2(start, o))
			start = o
			sign_cur = signf(rate)
		elif on and not in_corner:
			in_corner = true
			start = o
			sign_cur = signf(rate)
		elif not on and in_corner:
			in_corner = false
			if o - start >= 10.0:
				# 與前一個同方向且間隔很短的彎合併
				if not corners.is_empty() and start - corners[-1].y < 25.0 and _corner_sign(corners[-1]) == sign_cur:
					corners[-1].y = o
				else:
					corners.append(Vector2(start, o))
		o += step
	if in_corner:
		corners.append(Vector2(start, length))


func _heading(progress: float) -> Vector2:
	var t := transform_at_progress(progress)
	return Vector2(-t.basis.z.x, -t.basis.z.z)


func _corner_sign(c: Vector2) -> float:
	var mid := (c.x + c.y) * 0.5
	return signf(_heading(mid - 10.0).angle_to(_heading(mid + 10.0)))


## 目前所在或前方 look_ahead 公尺內的彎道編號（1 起算），沒有則回傳 0。
func corner_at(progress: float, look_ahead := 60.0) -> int:
	for i in corners.size():
		var c := corners[i]
		if progress >= c.x - look_ahead and progress <= c.y:
			return i + 1
	return 0


## 找離某位置最近的賽道中心（重置車輛用）。
func reset_transform_near(global_pos: Vector3) -> Transform3D:
	return transform_at_progress(get_progress(global_pos), 0.0, 0.4)


# ---------------------------------------------------------------- 曲線

func _build_curve() -> void:
	var c := path.curve
	c.clear_points()
	var control_points := def.points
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
	if not def.elevation.is_empty():
		_apply_elevation(c)
	length = c.get_baked_length()
	_baked = c.get_baked_points()
	_baked_off.resize(_baked.size())
	var acc := 0.0
	for i in _baked.size():
		if i > 0:
			acc += _baked[i].distance_to(_baked[i - 1])
		_baked_off[i] = acc
	# 與 Curve3D 的 offset 對齊（累加距離和 baked_length 可能有微小差異）
	if acc > 0.0:
		for i in _baked_off.size():
			_baked_off[i] *= length / acc


## 把平面曲線沿長度重新取樣，每點加上高度剖面，換成 3D 閉合曲線（Catmull-Rom 切線）。
func _apply_elevation(c: Curve3D) -> void:
	var flat_len := c.get_baked_length()
	var m := maxi(16, int(flat_len / RESAMPLE_STEP))
	var pts := PackedVector3Array()
	pts.resize(m)
	for k in m:
		var off := flat_len * k / m
		var p := c.sample_baked(off, true)
		p.y = def.height_at_fraction(float(k) / m)
		pts[k] = p
	c.clear_points()
	for k in m + 1:
		var p := pts[k % m]
		var prev := pts[(k - 1 + m) % m]
		var next := pts[(k + 1) % m]
		var t := (next - prev) / 6.0  # Catmull-Rom：(next - prev) / 2 再除以 3（Bezier 控制柄）
		c.add_point(p, -t, t)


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
	_detect_corners()
	_build_speed_line()
	_build_sector_marker(length / 3.0, "S1", Color(0.95, 0.8, 0.1))
	_build_sector_marker(length * 2.0 / 3.0, "S2", Color(0.95, 0.8, 0.1))
	var env := TrackEnvironment.new()
	env.name = "Environment"
	_decor.add_child(env)
	env.build(self, def)


func _frame(off: float) -> Array:
	var c := path.curve
	var p := c.sample_baked(fposmod(off, length), true)
	var a := c.sample_baked(fposmod(off + 1.0, length), true)
	var fwd := (a - p).normalized()
	return [p, fwd, fwd.cross(Vector3.UP).normalized()]


func _curvature(off: float) -> float:
	var f1: Vector3 = _frame(off - 6.0)[1]
	var f2: Vector3 = _frame(off + 6.0)[1]
	f1.y = 0.0
	f2.y = 0.0
	return f1.angle_to(f2) / 12.0  # 1/半徑


## 賽道上的煞車參考線（虛線）：綠 = 全油門，紅 = 煞車區，黃 = 彎中。
## 速度曲線用彎道半徑估算過彎極速，再做前後向加減速推算。
var speed_line: MeshInstance3D


func _build_speed_line() -> void:
	var step := 2.0
	var n := int(length / step)
	if n < 10:
		return
	var g := 9.81
	var vmax := 95.0
	var radius := PackedFloat32Array()
	radius.resize(n)
	for i in n:
		var a := _heading(i * step - 8.0)
		var b := _heading(i * step + 8.0)
		var ang := absf(a.angle_to(b))
		radius[i] = 16.0 / maxf(ang, 0.0001)
	var v_corner := PackedFloat32Array()
	v_corner.resize(n)
	for i in n:
		var r := radius[i]
		var denom := 1.0 - 0.0045 * r  # 下壓力讓高速彎可以更快
		v_corner[i] = vmax if denom <= 0.05 else minf(vmax, sqrt(1.55 * g * r / denom))
	# 前向（加速）與後向（煞車）推算，各跑兩圈處理閉合
	var fwd := v_corner.duplicate()
	for k in 2 * n:
		var i := k % n
		var j := (k + 1) % n
		var acc := maxf(1.5, 12.0 - fwd[i] * 0.11)
		fwd[j] = minf(fwd[j], sqrt(fwd[i] * fwd[i] + 2.0 * acc * step))
	var bwd := fwd.duplicate()
	for k in 2 * n:
		var i := n - 1 - (k % n)
		var j := (i + 1) % n
		var dec := 2.6 * g + 0.004 * bwd[j] * bwd[j]
		bwd[i] = minf(bwd[i], sqrt(bwd[j] * bwd[j] + 2.0 * dec * step))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var green := Color(0.2, 0.95, 0.55)
	var red := Color(1.0, 0.16, 0.24)
	var yellow := Color(1.0, 0.85, 0.1)
	var half := 0.4
	var dash := 3  # 每 3 段（6m）畫 2 段
	for i in n:
		if i % dash == dash - 1:
			continue
		var braking := bwd[i] < fwd[i] - 0.5
		var col := green
		if braking:
			col = red
		elif v_corner[i] < vmax * 0.85 and absf(bwd[i] - v_corner[i]) < 2.0:
			col = yellow
		var a: Array = _frame(start_offset + i * step)
		var b: Array = _frame(start_offset + (i + 1) * step)
		var y := ROAD_TOP + 0.012
		var p0: Vector3 = a[0] - a[2] * half
		var p1: Vector3 = a[0] + a[2] * half
		var p2: Vector3 = b[0] + b[2] * half
		var p3: Vector3 = b[0] - b[2] * half
		p0.y = y; p1.y = y; p2.y = y; p3.y = y
		_quad(st, p0, p1, p2, p3, col)
	st.generate_normals()
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.75)
	mesh.surface_set_material(0, mat)
	speed_line = MeshInstance3D.new()
	speed_line.name = "SpeedLine"
	speed_line.mesh = mesh
	speed_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor.add_child(speed_line)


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
			var ya: float = a[0].y
			var yb: float = b[0].y
			in0.y = ya + KERB_TOP; out0.y = ya + KERB_TOP - 0.02; in1.y = yb + KERB_TOP; out1.y = yb + KERB_TOP - 0.02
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
	var cols := int(road_half_width * 2.0)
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
			p00.y = fa[0].y + ROAD_TOP + 0.006; p01.y = p00.y; p10.y = fb[0].y + ROAD_TOP + 0.006; p11.y = p10.y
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
	gantry.transform = Transform3D(_upright_basis(f), f[0])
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
	holder.transform = Transform3D(_upright_basis(f), f[0])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.4
	for x in [-road_half_width - 1.8, road_half_width + 1.8]:
		_box(holder, Vector3(0.3, 2.4, 0.3), Vector3(x, 1.2, 0.0), mat)
	_box(holder, Vector3(road_half_width * 2.0, 0.01, 0.3), Vector3(0.0, ROAD_TOP + 0.004, 0.0), mat)
	# 地上的分段線跟著坡度傾斜
	(holder.get_child(holder.get_child_count() - 1) as Node3D).rotation.x = asin(clampf(f[1].y, -1.0, 1.0))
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

## 直立（不隨坡度傾斜）的 basis：門架 / 標示桿用。
func _upright_basis(f: Array) -> Basis:
	var fwd: Vector3 = f[1]
	fwd.y = 0.0
	fwd = fwd.normalized()
	return Basis(fwd.cross(Vector3.UP), Vector3.UP, -fwd)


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
