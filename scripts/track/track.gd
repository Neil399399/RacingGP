@tool
class_name Track
extends Node3D
## 閉合賽道：Path3D 定義中心線，沿曲線以程式產生路面 / 緩衝區網格（含碰撞）、
## 紅白路緣石（只放在彎道）、起終點線、發車格與分段標記。
##
## 賽道資料來自 TrackDefinition（resources/tracks/*.tres）；中心線點以
## Catmull-Rom 平滑後寫入 Path3D；有高度剖面（elevation）時再沿曲線每 RESAMPLE_STEP 公尺
## 重新取樣成 3D 曲線，路面沿坡度起伏。
## 側傾（banking）：每個彎依曲率自動加 0~AUTO_BANK_MAX_DEG 度（街道賽不加），朝彎內傾斜；
## 真實的大角度傾斜彎（如 Zandvoort）由 TrackDefinition.banking 指定。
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
const ASPHALT_MAT_PATH := "res://resources/materials/asphalt.tres"
const RUNOFF_MAT_PATH := "res://resources/materials/runoff.tres"
const ROAD_TOP := 0.06
const KERB_TOP := 0.075
## 緩衝區比路面低一點
const RUNOFF_TOP := 0.0
## 緩衝區外緣斜坡寬度（往下接到地形）
const RUNOFF_RAMP := 3.0
## 路面網格沿線間距（公尺）
const SURFACE_STEP := 2.0
## 一般彎道的自動側傾：角度 = 曲率 × AUTO_BANK_PER_CURVATURE（°·m），上限 AUTO_BANK_MAX_DEG
const AUTO_BANK_MAX_DEG := 3.0
const AUTO_BANK_PER_CURVATURE := 250.0
const BANK_STEP := 2.0
## 發車格：22 格左右交錯。桿位車輛中心在起終點線後 GRID_FIRST 公尺，之後每格再往後 GRID_GAP 公尺
const GRID_SLOTS := 22
const GRID_FIRST := 16.0
const GRID_GAP := 8.0
const GRID_SLOT_WIDTH := 2.7
## 格線前緣在車輛中心前方多遠（車長 5.6 m，車頭剛好在線後）
const GRID_NOSE := 3.05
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
## 側傾角（弧度，繞行駛方向；< 0 = 右側較低），每 BANK_STEP 公尺（曲線 offset）一個
var _bank := PackedFloat32Array()
## 路面 / 緩衝區（含斜坡）最外緣到中心線的距離
var surface_edge := 10.0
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
	var r := road_half_width + runoff_width
	# 緩衝區外緣做成斜坡接到地形；街道賽牆就在旁邊、放不下斜坡：緩衝區平鋪到牆底下
	surface_edge = r + RUNOFF_RAMP if wall_offset - r >= RUNOFF_RAMP else wall_offset + 0.3
	if path.curve == null:
		path.curve = Curve3D.new()
	_build_curve()
	_build_decorations()


# ---------------------------------------------------------------- 查詢 API

## 車輛在賽道上的進度（公尺，0 = 起終點線，往前遞增到 length）。
func get_progress(global_pos: Vector3) -> float:
	var raw := path.curve.get_closest_offset(path.to_local(global_pos))
	return fposmod(raw - start_offset, length)


## 依「進度」取得賽道上的 Transform（-Z 為行駛方向，X / Y 隨坡度與側傾傾斜）。
func transform_at_progress(progress: float, lateral := 0.0, height := 0.0) -> Transform3D:
	var f := _frame(progress + start_offset, 2.0)
	var basis := Basis(f[2], f[3], -f[1])
	return path.global_transform * Transform3D(basis, f[0] + f[2] * lateral + f[3] * height)


## 曲線 offset 處的側傾角（弧度）。
func bank_at(off: float) -> float:
	var n := _bank.size()
	if n == 0:
		return 0.0
	var x := fposmod(off, length) / BANK_STEP
	var i := int(x)
	return lerpf(_bank[i % n], _bank[(i + 1) % n], x - i)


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


## 沿中心線每 step 公尺取樣：[3D 點, 水平右方向 (x, z), 側傾造成的橫向坡度（每公尺水平距離的高度變化）]。
func centerline_banked(step := 10.0) -> Array:
	var pts := PackedVector3Array()
	var rights := PackedVector2Array()
	var slopes := PackedFloat32Array()
	var o := 0.0
	while o < length:
		var f := _frame(o)
		var r: Vector3 = f[2]
		var flat := Vector2(r.x, r.z)
		pts.append(f[0])
		rights.append(flat.normalized())
		slopes.append(r.y / maxf(flat.length(), 0.01))
		o += step
	return [pts, rights, slopes]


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
	_build_bank()
	_detect_corners()
	_build_racing_line()
	_build_surfaces()
	_build_kerbs()
	_build_start_line()
	_build_grid()
	_build_speed_line()
	_build_sector_marker(length / 3.0, "S1", Color(0.95, 0.8, 0.1))
	_build_sector_marker(length * 2.0 / 3.0, "S2", Color(0.95, 0.8, 0.1))
	bounds = TrackBounds.new(self)
	environment = TrackEnvironment.new()
	environment.name = "Environment"
	_decor.add_child(environment)
	environment.build(self, def)


## 曲線 offset 處的 [位置, 前方, 右方, 上方]；右 / 上方含坡度與側傾。
func _frame(off: float, ahead := 1.0) -> Array:
	var c := path.curve
	off = fposmod(off, length)
	var p := c.sample_baked(off, true)
	var a := c.sample_baked(fposmod(off + ahead, length), true)
	var fwd := (a - p).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	var phi := bank_at(off)
	if phi != 0.0:
		right = right * cos(phi) + up * sin(phi)
		up = right.cross(fwd)
	return [p, fwd, right, up]


## 路面上（橫向 lateral、高出路面 height）的點。
func _on_surface(f: Array, lateral: float, height: float) -> Vector3:
	return f[0] + f[2] * lateral + f[3] * height


# ---------------------------------------------------------------- 側傾 / 路面

## 依曲率算每個彎的自動側傾，再和 TrackDefinition.banking 指定的真實傾斜彎取大者。
func _build_bank() -> void:
	_bank = PackedFloat32Array()
	var n := int(length / BANK_STEP)
	if n < 8:
		return
	# 帶正負號的曲率（> 0 右轉），用水平方向計算
	var curv := PackedFloat32Array()
	curv.resize(n)
	for i in n:
		var o := i * BANK_STEP
		var a := _flat_dir(o - 8.0)
		var b := _flat_dir(o + 8.0)
		curv[i] = a.angle_to(b) / 16.0
	curv = smooth_loop(curv, 8.0)
	# 街道賽是一般市區道路，不加自動側傾
	var max_auto := 0.0 if def.style == TrackDefinition.Style.CITY else AUTO_BANK_MAX_DEG
	var deg := PackedFloat32Array()
	deg.resize(n)
	var any := false
	for i in n:
		var auto := minf(absf(curv[i]) * AUTO_BANK_PER_CURVATURE, max_auto)
		var real := def.bank_deg_at_fraction(float(i) / n)
		# 朝彎內：右彎右側較低 → 繞前進方向的角度為負
		deg[i] = -signf(curv[i]) * maxf(auto, real)
		any = any or deg[i] != 0.0
	if not any:
		return
	deg = smooth_loop(deg, 6.0)
	_bank.resize(n)
	for i in n:
		_bank[i] = deg_to_rad(deg[i])


func _flat_dir(off: float) -> Vector2:
	var c := path.curve
	var p := c.sample_baked(fposmod(off, length), true)
	var q := c.sample_baked(fposmod(off + 1.0, length), true)
	return Vector2(q.x - p.x, q.z - p.z).normalized()


## 環狀高斯平滑（sigma 以樣本數計）。
static func smooth_loop(v: PackedFloat32Array, sigma: float) -> PackedFloat32Array:
	var n := v.size()
	var r := int(sigma * 3.0)
	var w := PackedFloat32Array()
	var sw := 0.0
	for k in range(-r, r + 1):
		var x := exp(-0.5 * (k / sigma) * (k / sigma))
		w.append(x)
		sw += x
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += w[k + r] * v[posmod(i + k, n)]
		out[i] = acc / sw
	return out


## 路面與緩衝區網格（含碰撞）。橫斷面在側傾後的路面座標系內是平的：
## 路面頂 ROAD_TOP，兩側往下 0.4 m；緩衝區頂 RUNOFF_TOP，外緣斜坡往下接地形。
func _build_surfaces() -> void:
	var w := road_half_width
	var r := road_half_width + runoff_width
	var e := surface_edge
	var ramp := e > r + 0.5
	var n := maxi(8, int(length / SURFACE_STEP))
	var frames: Array = []
	for i in n + 1:
		frames.append(_frame(length * i / n))
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var runoff := SurfaceTool.new()
	runoff.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var a: Array = frames[i]
		var b: Array = frames[i + 1]
		var oa := length * i / n
		var ob := length * (i + 1) / n
		# 路面頂與兩側
		var la := _racing_line_at(oa)
		var lb := _racing_line_at(ob)
		_strip(road, a, b, -w, ROAD_TOP, w, ROAD_TOP, a[3], [Vector2(-w, oa), Vector2(w, oa), Vector2(-w, ob), Vector2(w, ob)], [la, lb])
		for side in [-1.0, 1.0]:
			_strip(road, a, b, side * w, ROAD_TOP, side * w, -0.4, a[2] * side)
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


func _road_material() -> ShaderMaterial:
	var m := (load(ASPHALT_MAT_PATH) as ShaderMaterial).duplicate() as ShaderMaterial
	m.set_shader_parameter(&"half_width", road_half_width)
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
	m.set_shader_parameter(&"blend_start", runoff_width * 0.75)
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


# ---------------------------------------------------------------- 賽車線（畫胎痕、AI 車手走線）

## 每 RACING_LINE_STEP 公尺一個：Vector2(橫向位置, 胎膠濃度 0~1)
const RACING_LINE_STEP := 8.0
## 賽車線離路邊至少多遠
const RACING_LINE_MARGIN := 1.5
var _racing_line := PackedVector2Array()


## 在路寬內找彎曲最少的線（外側入彎、切彎心、外側出彎）：由粗到細鬆弛，讓每點靠近前後四點的平滑內插。
## 胎膠濃度：直線上淡，煞車區與彎中濃。
func _build_racing_line() -> void:
	var limit := maxf(road_half_width - RACING_LINE_MARGIN, 0.0)
	var lat := PackedFloat32Array()
	for level: float in [4.0, 2.0, 1.0]:
		var n := maxi(12, int(length / (RACING_LINE_STEP * level)))
		var center := PackedVector2Array()
		var right := PackedVector2Array()
		var x := PackedFloat32Array()
		var pts := PackedVector2Array()
		for i in n:
			var f := _frame(length * i / n)
			var r := Vector2(f[2].x, f[2].z).normalized()
			center.append(Vector2(f[0].x, f[0].z))
			right.append(r)
			var v := 0.0
			if not lat.is_empty():
				var t := float(i) * lat.size() / n
				v = lerpf(lat[int(t) % lat.size()], lat[(int(t) + 1) % lat.size()], t - int(t))
			x.append(v)
			pts.append(center[i] + r * v)
		for _iter in 160:
			for i in n:
				var q := ((pts[i - 1] + pts[(i + 1) % n]) * 4.0 - pts[i - 2] - pts[(i + 2) % n]) / 6.0
				x[i] = clampf(x[i] + (q - pts[i]).dot(right[i]), -limit, limit)
				pts[i] = center[i] + right[i] * x[i]
		lat = x
	var count := lat.size()
	var rubber := PackedFloat32Array()
	rubber.resize(count)
	rubber.fill(0.45)
	for c in corners:
		var o := c.x - 90.0
		while o < c.y + 40.0:
			var k := 1.0 if o < c.y else 1.0 - (o - c.y) / 40.0
			k *= clampf((o - c.x + 90.0) / 40.0, 0.0, 1.0)
			var i := posmod(int((o + start_offset) / length * count), count)
			rubber[i] = maxf(rubber[i], lerpf(0.45, 1.0, k))
			o += RACING_LINE_STEP * 0.5
	rubber = smooth_loop(rubber, 1.5)
	_racing_line = PackedVector2Array()
	for i in count:
		_racing_line.append(Vector2(lat[i], rubber[i]))


## 曲線 offset 處的賽車線：Vector2(橫向位置, 胎膠濃度)。
func _racing_line_at(off: float) -> Vector2:
	var n := _racing_line.size()
	if n == 0:
		return Vector2.ZERO
	var x := fposmod(off / length, 1.0) * n
	var i := int(x)
	return _racing_line[i % n].lerp(_racing_line[(i + 1) % n], x - i)


## 進度 progress 處的賽車線：Vector2(橫向位置, 胎膠濃度)，給 AI 車手用。
func racing_line_at(progress: float) -> Vector2:
	return _racing_line_at(progress + start_offset)


func _curvature(off: float) -> float:
	var f1: Vector3 = _frame(off - 6.0)[1]
	var f2: Vector3 = _frame(off + 6.0)[1]
	f1.y = 0.0
	f2.y = 0.0
	return f1.angle_to(f2) / 12.0  # 1/半徑


## 賽道上的煞車參考線，依目前車速變色（見 SpeedLine）。
var speed_line: SpeedLine


func _build_speed_line() -> void:
	speed_line = SpeedLine.new()
	_decor.add_child(speed_line)
	speed_line.build(self)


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
			var in0 := _on_surface(a, side * road_half_width, KERB_TOP)
			var out0 := _on_surface(a, side * (road_half_width + kerb_width), KERB_TOP - 0.02)
			var in1 := _on_surface(b, side * road_half_width, KERB_TOP)
			var out1 := _on_surface(b, side * (road_half_width + kerb_width), KERB_TOP - 0.02)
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
	var f: Array = _frame(start_offset)
	var gantry := Node3D.new()
	gantry.name = "Gantry"
	_decor.add_child(gantry)
	gantry.transform = Transform3D(_upright_basis(f), f[0])
	var mat: Material = load(CARBON_MAT_PATH)
	for x: float in [-road_half_width - 2.0, road_half_width + 2.0]:
		_post(gantry, f, x, 7.0, 0.6, mat)
	_box(gantry, Vector3(road_half_width * 2.0 + 4.6, 1.2, 0.8), Vector3(0.0, 6.8, 0.0), mat)
	var lbl := Label3D.new()
	lbl.text = "START / FINISH"
	lbl.font_size = 96
	lbl.pixel_size = 0.01
	lbl.position = Vector3(0.0, 6.8, 0.45)  # +Z 一側面向來車
	gantry.add_child(lbl)


## 第 index 個發車格（0 = 桿位）的 [進度, 橫向位置]。桿位在第一個彎的外側（賽車線那一側）。
func grid_slot(index: int) -> Vector2:
	var pole_side := -1.0
	if not corners.is_empty() and _corner_sign(corners[0]) < 0.0:
		pole_side = 1.0
	var side := pole_side if index % 2 == 0 else -pole_side
	return Vector2(length - GRID_FIRST - index * GRID_GAP, side * road_half_width * 0.48)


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
	var a: Array = _frame(start_offset + p0)
	var b: Array = _frame(start_offset + p1)
	var y := ROAD_TOP + 0.008
	_quad(st, _on_surface(a, l0, y), _on_surface(b, l0, y), _on_surface(b, l1, y), _on_surface(a, l1, y), col)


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
	for x: float in [-road_half_width - 1.8, road_half_width + 1.8]:
		_post(holder, f, x, 2.4, 0.3, mat)
	_box(holder, Vector3(road_half_width * 2.0, 0.01, 0.3), Vector3(0.0, ROAD_TOP + 0.004, 0.0), mat)
	# 地上的分段線跟著坡度與側傾
	var stripe := holder.get_child(holder.get_child_count() - 1) as Node3D
	stripe.basis = holder.basis.inverse() * Basis(f[2], f[3], -f[1])
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 128
	lbl.pixel_size = 0.01
	lbl.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lbl.position = Vector3(road_half_width + 1.8, 3.2, 0.0)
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
	var ground := clampf(x, -surface_edge, surface_edge) * r.y / maxf(Vector2(r.x, r.z).length(), 0.01)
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
