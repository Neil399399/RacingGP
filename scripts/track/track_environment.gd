@tool
class_name TrackEnvironment
extends Node3D
## 依賽道風格程序化生成周邊環境：
## - 全部：起伏地形（依賽道高度內插）、護牆（含碰撞）、主看台、彎道看台、維修區建築
## - PARK（常設賽道）：樹林
## - CITY（街道賽）：沿賽道的城市建築，牆緊貼路面
## - DESERT（沙漠）：沙地、棕櫚樹
## - 夜賽：沿賽道的照明燈桿
##
## 大量重複物件都用 MultiMesh，並依 300m 區塊切分，讓視錐剔除仍然有效。
## 所有擺放都會檢查與賽道中心線的距離，避免物件蓋到賽道上（交叉 / 平行路段也安全）。

const CELL := 40.0           ## 距離查詢用空間雜湊格大小
const CHUNK := 300.0         ## MultiMesh 分塊大小
const TERRAIN_STEP := 10.0   ## 地形網格間距
const TERRAIN_MARGIN := 500.0  ## 地形網格超出賽道範圍的距離，外面接平面
const COARSE := 40.0         ## 遠處地形（調和內插）的粗網格間距
## 地形在賽道附近比路面低多少（藏在路面 / 緩衝區厚度之下）
const TERRAIN_UNDER_ROAD := 0.3
const PAINTED_MAT_PATH := "res://resources/materials/vertex_color.tres"
## 各風格的地面 PBR 材質（Poly Haven / ambientCG，CC0）
const GROUND_MATS := {
	TrackDefinition.Style.PARK: "res://resources/materials/grass.tres",
	TrackDefinition.Style.DESERT: "res://resources/materials/sand.tres",
	TrackDefinition.Style.CITY: "res://resources/materials/concrete_ground.tres",
}

var track: Track
var def: TrackDefinition
var rng := RandomNumberGenerator.new()

var _grid := {}              ## Vector2i -> PackedVector2Array
var _samples := PackedVector2Array()
var _vc_mat: Material
var _vc_mat_double: StandardMaterial3D
var _bounds := Rect2()
## 地形高度網格（列優先，x 方向 _hm_w 個點）
var _hm := PackedFloat32Array()
var _hm_w := 0
var _hm_d := 0
var _hm_origin := Vector2.ZERO
var _mean_h := 0.0


func build(p_track: Track, p_def: TrackDefinition) -> void:
	track = p_track
	def = p_def
	rng.seed = def.env_seed
	# 護牆 / 看台 / 維修區：顏色來自頂點色，表面細節來自混凝土 PBR 貼圖
	_vc_mat = load(PAINTED_MAT_PATH)
	# 棕櫚葉是單面三角形，需要雙面顯示
	_vc_mat_double = StandardMaterial3D.new()
	_vc_mat_double.vertex_color_use_as_albedo = true
	_vc_mat_double.roughness = 0.85
	_vc_mat_double.cull_mode = BaseMaterial3D.CULL_DISABLED

	_index_centerline()
	_build_ground()
	_build_walls()
	_build_grandstands()
	_build_pit_building()
	match def.style:
		TrackDefinition.Style.PARK:
			_build_trees(false, int(track.length / 3.5))
		TrackDefinition.Style.DESERT:
			_build_trees(true, int(track.length / 30.0))
		TrackDefinition.Style.CITY:
			_build_city()
	if def.night:
		_build_lights()


# ---------------------------------------------------------------- 距離查詢

func _index_centerline() -> void:
	_samples = track.centerline_2d(3.0)
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for p in _samples:
		var key := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
		if not _grid.has(key):
			_grid[key] = PackedVector2Array()
		_grid[key].append(p)
		mn = mn.min(p)
		mx = mx.max(p)
	_bounds = Rect2(mn, mx - mn)


## 到賽道中心線的最近距離（超過 limit 時直接回傳 limit，加速查詢）。
func dist_to_track(p: Vector2, limit := 120.0) -> float:
	var r := int(ceil(limit / CELL))
	var cx := floori(p.x / CELL)
	var cy := floori(p.y / CELL)
	var best := limit * limit
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			var key := Vector2i(cx + dx, cy + dy)
			if not _grid.has(key):
				continue
			for q in _grid[key]:
				var d := p.distance_squared_to(q)
				if d < best:
					best = d
	return sqrt(best)


## 在進度 progress 處的位置 / 前方 / 右方（俯視 2D）、路面中心高度、側傾造成的橫向坡度。
func _frame2(progress: float) -> Array:
	var t := track.transform_at_progress(progress)
	var fwd := -t.basis.z
	var r := t.basis.x
	var slope := r.y / maxf(Vector2(r.x, r.z).length(), 0.01)
	return [Vector2(t.origin.x, t.origin.z), Vector2(fwd.x, fwd.z).normalized(), Vector2(r.x, r.z).normalized(), t.origin.y, slope]


func _turn_rate(progress: float) -> float:
	var a: Vector2 = _frame2(progress - 15.0)[1]
	var b: Vector2 = _frame2(progress + 15.0)[1]
	return a.angle_to(b) / 30.0  # 帶正負號：>0 右轉（俯視 +Y 為南）


# ---------------------------------------------------------------- 地面

func _build_ground() -> void:
	var surfaces := {
		TrackDefinition.Style.PARK: Surfaces.GRASS,
		TrackDefinition.Style.DESERT: Surfaces.SAND,
		TrackDefinition.Style.CITY: Surfaces.RUNOFF,
	}
	_build_heightmap()
	var mat: Material = load(GROUND_MATS[def.style])

	var body := StaticBody3D.new()
	body.name = "Ground"
	body.set_meta(&"surface", surfaces[def.style])
	add_child(body)
	var mi := MeshInstance3D.new()
	mi.mesh = _terrain_mesh(mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	if not Engine.is_editor_hint():
		# HeightMapShape3D 一格 = 1 單位，用等比縮放成 TERRAIN_STEP 公尺（高度先除回去）
		var shape := HeightMapShape3D.new()
		shape.map_width = _hm_w
		shape.map_depth = _hm_d
		var data := PackedFloat32Array()
		data.resize(_hm.size())
		for i in _hm.size():
			data[i] = _hm[i] / TERRAIN_STEP
		shape.map_data = data
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.scale = Vector3.ONE * TERRAIN_STEP
		cs.position = Vector3(_hm_origin.x + (_hm_w - 1) * TERRAIN_STEP * 0.5, 0.0, _hm_origin.y + (_hm_d - 1) * TERRAIN_STEP * 0.5)
		body.add_child(cs)

	# 地形網格外圍：接一圈平面到遠方（高度 = 網格邊緣高度）
	var ring := _ground_ring_mesh(mat)
	var ring_mi := MeshInstance3D.new()
	ring_mi.name = "GroundRing"
	ring_mi.mesh = ring
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring_mi)


## 地形高度（公尺），網格內雙線性內插。
func ground_height(p: Vector2) -> float:
	if _hm.is_empty():
		return 0.0
	var gx := clampf((p.x - _hm_origin.x) / TERRAIN_STEP, 0.0, _hm_w - 1.001)
	var gz := clampf((p.y - _hm_origin.y) / TERRAIN_STEP, 0.0, _hm_d - 1.001)
	var i := int(gx)
	var j := int(gz)
	var fx := gx - i
	var fz := gz - j
	var k := j * _hm_w + i
	var a := lerpf(_hm[k], _hm[k + 1], fx)
	var b := lerpf(_hm[k + _hm_w], _hm[k + _hm_w + 1], fx)
	return lerpf(a, b, fz)


## 地形高度網格：
## 1. 粗網格：有賽道經過的格子固定為賽道平均高度，外框固定為全賽道平均，
##    其餘以 SOR 解拉普拉斯方程（調和內插）→ 賽道之間是平滑的丘陵 / 谷地。
## 2. 細網格：賽道附近（到護牆外一點）直接用最近中心線的高度（略低於路面），
##    再往外平滑過渡到粗網格。
func _build_heightmap() -> void:
	var cl := track.centerline_banked(3.0)
	var pts: PackedVector3Array = cl[0]
	var rights: PackedVector2Array = cl[1]
	var slopes: PackedFloat32Array = cl[2]
	var edge := track.surface_edge
	_mean_h = 0.0
	for p in pts:
		_mean_h += p.y
	_mean_h /= maxf(pts.size(), 1)
	_hm_origin = _bounds.position - Vector2(TERRAIN_MARGIN, TERRAIN_MARGIN)
	var span := _bounds.size + Vector2(TERRAIN_MARGIN, TERRAIN_MARGIN) * 2.0
	_hm_w = ceili(span.x / TERRAIN_STEP) + 1
	_hm_d = ceili(span.y / TERRAIN_STEP) + 1

	# --- 粗網格（調和內插）
	var cw := ceili(span.x / COARSE) + 2
	var cd := ceili(span.y / COARSE) + 2
	var val := PackedFloat32Array()
	var cnt := PackedInt32Array()
	val.resize(cw * cd)
	cnt.resize(cw * cd)
	for p in pts:
		var ci := clampi(roundi((p.x - _hm_origin.x) / COARSE), 1, cw - 2)
		var cj := clampi(roundi((p.z - _hm_origin.y) / COARSE), 1, cd - 2)
		val[cj * cw + ci] += p.y
		cnt[cj * cw + ci] += 1
	var fixed := PackedByteArray()
	fixed.resize(cw * cd)
	for j in cd:
		for i in cw:
			var k := j * cw + i
			if cnt[k] > 0:
				val[k] /= cnt[k]
				fixed[k] = 1
			else:
				val[k] = _mean_h
				if i == 0 or j == 0 or i == cw - 1 or j == cd - 1:
					fixed[k] = 1
	for _iter in 160:
		for j in range(1, cd - 1):
			for i in range(1, cw - 1):
				var k := j * cw + i
				if fixed[k]:
					continue
				var avg := (val[k - 1] + val[k + 1] + val[k - cw] + val[k + cw]) * 0.25
				val[k] += 1.85 * (avg - val[k])

	# --- 賽道附近：最近中心線點的高度（以「蓋章」方式求近似距離場）
	var band := maxf(track.wall_offset + 2.0, track.road_half_width + track.runoff_width + 16.0)
	var blend := band + 40.0
	# 路面 / 緩衝區周圍一格內若有「另一段」賽道（髮夾彎、立體交叉），取兩段中較低的高度，
	# 地形才不會從較低那段的路面冒出來。同一段前後的點不算（否則坡道旁的地形會被壓低成溝）。
	var zone := track.surface_edge + TERRAIN_STEP * 1.5
	var zone2 := zone * zone
	var n := _hm_w * _hm_d
	var near_d := PackedFloat32Array()
	var near_h := PackedFloat32Array()
	var near_i := PackedInt32Array()
	var zone_h := PackedFloat32Array()
	near_d.resize(n)
	near_h.resize(n)
	near_i.resize(n)
	zone_h.resize(n)
	near_d.fill(INF)
	zone_h.fill(INF)
	var r := ceili(blend / TERRAIN_STEP)
	for si in pts.size():
		var p := pts[si]
		var gi := roundi((p.x - _hm_origin.x) / TERRAIN_STEP)
		var gj := roundi((p.z - _hm_origin.y) / TERRAIN_STEP)
		for j in range(maxi(gj - r, 0), mini(gj + r + 1, _hm_d)):
			var dz := _hm_origin.y + j * TERRAIN_STEP - p.z
			for i in range(maxi(gi - r, 0), mini(gi + r + 1, _hm_w)):
				var dx := _hm_origin.x + i * TERRAIN_STEP - p.x
				var d := dx * dx + dz * dz
				var k := j * _hm_w + i
				if d < near_d[k]:
					near_d[k] = d
					# 側傾：路面橫向有坡度，到路面外緣為止跟著斜，再往外維持外緣高度
					var lat := dx * rights[si].x + dz * rights[si].y
					near_h[k] = p.y + clampf(lat, -edge, edge) * slopes[si]
					# 側傾越大，網格內插誤差越大：路面正下方的地形再壓低一點
					if absf(lat) < edge - 1.0:
						near_h[k] -= absf(slopes[si]) * 3.0
					near_i[k] = si
	var m := pts.size()
	var same := int((zone + 5.0) / 3.0)  # 沿線比 zone 還近的點，平面距離一定也在 zone 內 → 視為同一段
	var rz := ceili(zone / TERRAIN_STEP)
	for si in m:
		var p := pts[si]
		var gi := roundi((p.x - _hm_origin.x) / TERRAIN_STEP)
		var gj := roundi((p.z - _hm_origin.y) / TERRAIN_STEP)
		for j in range(maxi(gj - rz, 0), mini(gj + rz + 1, _hm_d)):
			var dz := _hm_origin.y + j * TERRAIN_STEP - p.z
			for i in range(maxi(gi - rz, 0), mini(gi + rz + 1, _hm_w)):
				var dx := _hm_origin.x + i * TERRAIN_STEP - p.x
				var k := j * _hm_w + i
				if dx * dx + dz * dz >= zone2:
					continue
				var hb := p.y + clampf(dx * rights[si].x + dz * rights[si].y, -edge, edge) * slopes[si]
				if hb >= zone_h[k]:
					continue
				var di := absi(si - near_i[k])
				if mini(di, m - di) > same:
					zone_h[k] = hb

	_hm.resize(n)
	for j in _hm_d:
		var cz := (j * TERRAIN_STEP) / COARSE
		var cj := mini(int(cz), cd - 2)
		var fz := cz - cj
		for i in _hm_w:
			var k := j * _hm_w + i
			if i == 0 or j == 0 or i == _hm_w - 1 or j == _hm_d - 1:
				_hm[k] = _mean_h - TERRAIN_UNDER_ROAD
				continue
			var cx := (i * TERRAIN_STEP) / COARSE
			var ci := mini(int(cx), cw - 2)
			var fx := cx - ci
			var c0 := ci + cj * cw
			var h := lerpf(lerpf(val[c0], val[c0 + 1], fx), lerpf(val[c0 + cw], val[c0 + cw + 1], fx), fz) - TERRAIN_UNDER_ROAD
			var d := sqrt(near_d[k])
			if d < blend:
				var hn := near_h[k] - TERRAIN_UNDER_ROAD
				h = hn if d <= band else lerpf(hn, h, smoothstep(band, blend, d))
			_hm[k] = minf(h, zone_h[k] - TERRAIN_UNDER_ROAD)


func _terrain_mesh(mat: Material) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.resize(_hm_w * _hm_d)
	normals.resize(_hm_w * _hm_d)
	for j in _hm_d:
		for i in _hm_w:
			var k := j * _hm_w + i
			verts[k] = Vector3(_hm_origin.x + i * TERRAIN_STEP, _hm[k], _hm_origin.y + j * TERRAIN_STEP)
			var hl := _hm[k - 1] if i > 0 else _hm[k]
			var hr := _hm[k + 1] if i < _hm_w - 1 else _hm[k]
			var hd := _hm[k - _hm_w] if j > 0 else _hm[k]
			var hu := _hm[k + _hm_w] if j < _hm_d - 1 else _hm[k]
			normals[k] = Vector3(hl - hr, 2.0 * TERRAIN_STEP, hd - hu).normalized()
	idx.resize((_hm_w - 1) * (_hm_d - 1) * 6)
	var t := 0
	for j in _hm_d - 1:
		for i in _hm_w - 1:
			var a := j * _hm_w + i
			var b := a + 1
			var c := a + _hm_w
			var d := c + 1
			# Godot 以順時針為正面（從上往下看 +X 右、+Z 下）
			idx[t] = a; idx[t + 1] = b; idx[t + 2] = c
			idx[t + 3] = b; idx[t + 4] = d; idx[t + 5] = c
			t += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	return mesh


func _ground_ring_mesh(mat: Material) -> ArrayMesh:
	var y := _mean_h - TERRAIN_UNDER_ROAD
	var x0 := _hm_origin.x
	var z0 := _hm_origin.y
	var x1 := x0 + (_hm_w - 1) * TERRAIN_STEP
	var z1 := z0 + (_hm_d - 1) * TERRAIN_STEP
	var far := 3000.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	st.set_color(Color.WHITE)
	var rects := [
		Rect2(x0 - far, z0 - far, (x1 - x0) + far * 2.0, far),   # 北
		Rect2(x0 - far, z1, (x1 - x0) + far * 2.0, far),         # 南
		Rect2(x0 - far, z0, far, z1 - z0),                       # 西
		Rect2(x1, z0, far, z1 - z0),                             # 東
	]
	for rc in rects:
		var a := Vector3(rc.position.x, y, rc.position.y)
		var b := Vector3(rc.end.x, y, rc.position.y)
		var c := Vector3(rc.end.x, y, rc.end.y)
		var d := Vector3(rc.position.x, y, rc.end.y)
		_quad_out(st, a, b, c, d, Vector3.UP)
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


# ---------------------------------------------------------------- 護牆

func _build_walls() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # 平面著色：方塊邊緣不要被平滑成圓弧
	var city := def.style == TrackDefinition.Style.CITY
	var h := 1.2 if city else 1.0
	var thick := 0.5
	var step := 3.0
	var off := track.wall_offset
	var palette: Array[Color]
	if city:
		palette = [Color(0.78, 0.78, 0.76), Color(0.78, 0.78, 0.76), Color(0.9, 0.15, 0.12), Color(0.78, 0.78, 0.76), Color(0.1, 0.35, 0.8), Color(0.95, 0.75, 0.1)]
	else:
		palette = [Color(0.85, 0.85, 0.85), Color(0.12, 0.3, 0.7), Color(0.85, 0.85, 0.85), Color(0.8, 0.12, 0.1)]
	var n := int(track.length / step)
	for side in [-1.0, 1.0]:
		var prev_ok := false
		var prev_in := Vector2.ZERO
		var prev_out := Vector2.ZERO
		var prev_y := 0.0
		for i in n + 1:
			var f: Array = _frame2(i * step)
			var p_in: Vector2 = f[0] + f[2] * side * off
			var p_out: Vector2 = f[0] + f[2] * side * (off + thick)
			# 牆底高度 = 該處路面 / 地形高度（含側傾）
			var wall_y: float = f[3] + clampf(side * off, -track.surface_edge, track.surface_edge) * f[4]
			var ok := dist_to_track(p_in, off + 2.0) >= off - 0.4
			if ok and prev_ok and prev_in.distance_to(p_in) < step * 3.0:
				var col: Color = palette[int(i * step / 8.0) % palette.size()]
				_wall_segment(st, prev_in, p_in, prev_out, p_out, prev_y, wall_y, h, col)
			prev_ok = ok
			prev_in = p_in
			prev_out = p_out
			prev_y = wall_y
	st.generate_normals()
	var mesh := st.commit()
	if mesh.get_surface_count() == 0:
		return
	mesh.surface_set_material(0, _vc_mat)
	var body := StaticBody3D.new()
	body.name = "Walls"
	body.set_meta(&"surface", Surfaces.RUNOFF)
	add_child(body)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	if not Engine.is_editor_hint():
		var shape := mesh.create_trimesh_shape() as ConcavePolygonShape3D
		shape.backface_collision = true
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)


## 護牆一段；ya / yb 是兩端的路面高度，牆底往下埋一點避免地形起伏露縫。
func _wall_segment(st: SurfaceTool, a_in: Vector2, b_in: Vector2, a_out: Vector2, b_out: Vector2, ya: float, yb: float, h: float, col: Color) -> void:
	st.set_color(col)
	const BURY := 0.8
	var ai0 := Vector3(a_in.x, ya - BURY, a_in.y)
	var bi0 := Vector3(b_in.x, yb - BURY, b_in.y)
	var ao0 := Vector3(a_out.x, ya - BURY, a_out.y)
	var bo0 := Vector3(b_out.x, yb - BURY, b_out.y)
	var up := Vector3(0, h + BURY, 0)
	var inward := ai0 - ao0  # 朝賽道
	_quad_out(st, ai0, bi0, bi0 + up, ai0 + up, inward)
	_quad_out(st, ao0, bo0, bo0 + up, ao0 + up, -inward)
	_quad_out(st, ai0 + up, bi0 + up, bo0 + up, ao0 + up, Vector3.UP)


# ---------------------------------------------------------------- 看台 / 維修區

func _grandstand_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # 平面著色：方塊邊緣不要被平滑成圓弧
	var length := 40.0
	var tiers := 7
	var seat_cols := [Color(0.1, 0.3, 0.75), Color(0.85, 0.85, 0.85), Color(0.8, 0.1, 0.1)]
	for t in tiers:
		var c: Color = seat_cols[t % seat_cols.size()]
		_box(st, Vector3(0, 0.45 + t * 0.9, 1.0 + t * 1.2), Vector3(length, 0.9 + t * 1.8, 1.2), c, true)
	# 屋頂與柱子
	var roof_y := 0.9 * tiers + 4.0
	_box(st, Vector3(0, roof_y, 1.0 + tiers * 0.6), Vector3(length + 2.0, 0.4, tiers * 1.2 + 3.0), Color(0.9, 0.9, 0.92))
	for x in [-length * 0.5, 0.0, length * 0.5]:
		_box(st, Vector3(x, roof_y * 0.5, 1.0 + tiers * 1.2), Vector3(0.4, roof_y, 0.4), Color(0.3, 0.3, 0.32))
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, _vc_mat)
	return mesh


func _build_grandstands() -> void:
	var mesh := _grandstand_mesh()
	var spots: Array[Vector2] = []  # (progress, side)
	# 主看台：起終點直線外側
	var pit_side := _pit_side()
	for k in [-1, 0, 1, 2]:
		spots.append(Vector2(k * 44.0 - 30.0, -pit_side))
	# 彎道看台：找曲率最大的幾個彎，放在彎外側
	var corners := _top_corners(5, 250.0)
	for c in corners:
		spots.append(Vector2(c.x, -signf(c.y)))
	var placed := 0
	for s in spots:
		var f: Array = _frame2(s.x)
		var base_off := track.wall_offset + 6.0
		var pos: Vector2 = f[0] + f[2] * s.y * base_off
		# 看台背面是 +Z，正面朝賽道
		var facing: Vector2 = -f[2] * s.y
		if dist_to_track(pos, base_off + 20.0) < base_off - 1.0:
			continue
		if dist_to_track(pos + (-facing) * 12.0, base_off + 30.0) < base_off + 4.0:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.name = "Grandstand%d" % placed
		var z := Vector3(-facing.x, 0, -facing.y)
		var x := Vector3.UP.cross(z).normalized()
		mi.transform = Transform3D(Basis(x, Vector3.UP, z), Vector3(pos.x, _footing(pos, 20.0), pos.y))
		add_child(mi)
		placed += 1


func _build_pit_building() -> void:
	var side := _pit_side()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # 平面著色：方塊邊緣不要被平滑成圓弧
	var building_off := track.wall_offset + 16.0
	var lane_off := track.wall_offset + 6.0
	var any := false
	for i in range(-12, 12):
		var prog := i * 12.0
		var f: Array = _frame2(prog)
		var pos: Vector2 = f[0] + f[2] * side * building_off
		if dist_to_track(pos, building_off + 10.0) < building_off - 1.0:
			continue
		any = true
		var z := Vector3(f[2].x, 0, f[2].y) * side
		var x := Vector3.UP.cross(z).normalized()
		var b := Basis(x, Vector3.UP, z)
		var o := Vector3(pos.x, _footing(pos, 9.0), pos.y)
		# 牆往下延伸 2 m，坡地上不會懸空
		_box_basis(st, o + Vector3(0, 3.0, 0), Vector3(12.4, 10.0, 14.0), b, Color(0.92, 0.92, 0.94) if i % 2 == 0 else Color(0.85, 0.86, 0.9))
		# 車庫門（深色）
		_box_basis(st, o + b * Vector3(0, 2.0, -7.05), Vector3(9.0, 3.6, 0.1), b, Color(0.12, 0.12, 0.14))
		# 維修道
		var lane: Vector2 = f[0] + f[2] * side * lane_off
		_box_basis(st, Vector3(lane.x, ground_height(lane) - 0.45, lane.y), Vector3(12.4, 1.0, 10.0), b, Color(0.22, 0.22, 0.24))
	if not any:
		return
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, _vc_mat)
	var mi := MeshInstance3D.new()
	mi.name = "PitBuilding"
	mi.mesh = mesh
	add_child(mi)


## 物件底座高度：取周圍 radius 內地形的最低點（讓物件底部不懸空）。
func _footing(p: Vector2, radius: float) -> float:
	var h := ground_height(p)
	for k in 8:
		var a := k * TAU / 8.0
		h = minf(h, ground_height(p + Vector2(cos(a), sin(a)) * radius))
	return h


## 維修區在賽道「內側」（朝賽道中心的那一側）。
func _pit_side() -> float:
	var f: Array = _frame2(0.0)
	var to_center: Vector2 = _bounds.get_center() - f[0]
	return 1.0 if to_center.dot(f[2]) > 0.0 else -1.0


## 回傳 [Vector2(progress, turn_rate)]，依彎道急度排序，彼此至少間隔 min_gap 公尺。
func _top_corners(count: int, min_gap: float) -> Array[Vector2]:
	var cand: Array[Vector2] = []
	var step := 10.0
	var o := 0.0
	while o < track.length:
		cand.append(Vector2(o, _turn_rate(o)))
		o += step
	cand.sort_custom(func(a, b): return absf(a.y) > absf(b.y))
	var out: Array[Vector2] = []
	for c in cand:
		var ok := true
		for p in out:
			var d := absf(c.x - p.x)
			if minf(d, track.length - d) < min_gap:
				ok = false
				break
		if ok:
			out.append(c)
			if out.size() >= count:
				break
	return out


# ---------------------------------------------------------------- 樹 / 城市 / 燈

func _tree_mesh(palm: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if palm:
		_prism(st, Vector3.ZERO, 0.2, 0.14, 7.0, 6, Color(0.55, 0.42, 0.28))
		for k in 7:
			var a := k * TAU / 7.0
			var dir := Vector3(cos(a), 0, sin(a))
			var side := dir.cross(Vector3.UP) * 0.5
			var root := Vector3(0, 7.0, 0)
			var tip := root + dir * 3.2 + Vector3(0, -1.4, 0)
			var mid := root + dir * 1.6 + Vector3(0, 0.4, 0)
			st.set_color(Color(0.25, 0.5, 0.18))
			_tri_out(st, root, mid + side, mid - side, Vector3.UP)
			_tri_out(st, mid + side, tip, mid - side, Vector3.UP)
	else:
		_prism(st, Vector3.ZERO, 0.3, 0.25, 2.6, 6, Color(0.4, 0.28, 0.18))
		_cone(st, Vector3(0, 1.8, 0), 2.6, 3.6, 8, Color(0.17, 0.4, 0.15))
		_cone(st, Vector3(0, 3.8, 0), 1.9, 3.2, 8, Color(0.2, 0.46, 0.17))
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, _vc_mat_double)
	return mesh


func _build_trees(palm: bool, count: int) -> void:
	var xforms: Array[Transform3D] = []
	var min_off := track.wall_offset + 5.0
	var tries := count * 3
	while xforms.size() < count and tries > 0:
		tries -= 1
		var f: Array = _frame2(rng.randf() * track.length)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var off := min_off + pow(rng.randf(), 1.6) * 150.0
		var pos: Vector2 = f[0] + f[2] * side * off
		if dist_to_track(pos, min_off + 1.0) < min_off:
			continue
		var s := rng.randf_range(0.75, 1.5)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s))
		xforms.append(Transform3D(b, Vector3(pos.x, ground_height(pos) - 0.3, pos.y)))
	_multimesh_chunks("Trees", _tree_mesh(palm), xforms, [], true)


func _build_city() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.6
	mat.metallic = 0.2
	if def.night:
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.85, 0.6)
		mat.emission_energy_multiplier = 0.25
	box.material = mat
	var tall := def.night  # 夜賽城市（新加坡 / 拉斯維加斯 / 吉達）大樓較高
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var base_off := track.wall_offset + 4.0
	var o := 0.0
	while o < track.length:
		for side in [-1.0, 1.0]:
			for row in 2:
				var w := rng.randf_range(10.0, 26.0)
				var d := rng.randf_range(10.0, 24.0)
				var h := rng.randf_range(8.0, 28.0) if row == 0 else rng.randf_range(15.0, 45.0)
				if tall and rng.randf() < 0.35:
					h = rng.randf_range(40.0, 140.0)
				var f: Array = _frame2(o + rng.randf_range(-4.0, 4.0))
				var off := base_off + d * 0.5 + row * 30.0 + rng.randf_range(0.0, 6.0)
				var pos: Vector2 = f[0] + f[2] * side * off
				var clearance := base_off + maxf(w, d) * 0.5
				if dist_to_track(pos, clearance + 2.0) < clearance:
					continue
				var z := Vector3(f[2].x, 0, f[2].y)
				var x := Vector3.UP.cross(z).normalized()
				# 建築底部埋到坡地最低處以下
				var base := _footing(pos, maxf(w, d) * 0.5) - 1.0
				var hh := h + 1.0
				var b := Basis(x * w, Vector3.UP * hh, z * d)
				xforms.append(Transform3D(b, Vector3(pos.x, base + hh * 0.5, pos.y)))
				var g := rng.randf_range(0.45, 0.85)
				colors.append(Color(g, g * rng.randf_range(0.95, 1.02), g * rng.randf_range(0.95, 1.08)))
		o += rng.randf_range(24.0, 34.0)
	_multimesh_chunks("Buildings", box, xforms, colors, true)


func _build_lights() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # 平面著色：方塊邊緣不要被平滑成圓弧
	_prism(st, Vector3.ZERO, 0.15, 0.12, 10.0, 6, Color(0.35, 0.35, 0.38))
	_box(st, Vector3(0, 10.0, 1.2), Vector3(0.2, 0.2, 2.6), Color(0.35, 0.35, 0.38))
	st.generate_normals()
	var pole := st.commit()
	pole.surface_set_material(0, _vc_mat)
	var head := BoxMesh.new()
	head.size = Vector3(0.9, 0.25, 1.4)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1, 0.95, 0.85)
	glow.emission_enabled = true
	glow.emission = Color(1, 0.93, 0.8)
	glow.emission_energy_multiplier = 6.0
	head.material = glow
	var poles: Array[Transform3D] = []
	var heads: Array[Transform3D] = []
	var off := track.wall_offset + 1.0
	var o := 0.0
	var side := 1.0
	while o < track.length:
		var f: Array = _frame2(o)
		var pos: Vector2 = f[0] + f[2] * side * off
		if dist_to_track(pos, off + 2.0) >= off - 0.5:
			var z := Vector3(-f[2].x, 0, -f[2].y) * side  # 燈臂朝賽道
			var x := Vector3.UP.cross(z).normalized()
			var b := Basis(x, Vector3.UP, z)
			var p3 := Vector3(pos.x, ground_height(pos) - 0.2, pos.y)
			poles.append(Transform3D(b, p3))
			heads.append(Transform3D(b, p3 + b * Vector3(0, 9.85, 2.4)))
		o += 30.0
		side = -side
	_multimesh_chunks("LightPoles", pole, poles, [], false)
	_multimesh_chunks("LightHeads", head, heads, [], false)


# ---------------------------------------------------------------- 網格工具

func _multimesh_chunks(prefix: String, mesh: Mesh, xforms: Array[Transform3D], colors: Array[Color], shadows: bool) -> void:
	var buckets := {}
	for i in xforms.size():
		var o := xforms[i].origin
		var key := Vector2i(floori(o.x / CHUNK), floori(o.z / CHUNK))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(i)
	for key in buckets:
		var idx: Array = buckets[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = not colors.is_empty()
		mm.mesh = mesh
		mm.instance_count = idx.size()
		for k in idx.size():
			mm.set_instance_transform(k, xforms[idx[k]])
			if mm.use_colors:
				mm.set_instance_color(k, colors[idx[k]])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [prefix, key.x, key.y]
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


func _box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color, _no_bottom := false) -> void:
	_box_basis(st, c, s, Basis.IDENTITY, col)


func _box_basis(st: SurfaceTool, c: Vector3, s: Vector3, b: Basis, col: Color) -> void:
	st.set_color(col)
	var h := s * 0.5
	var v: Array[Vector3] = []
	for corner in [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1),
			Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]:
		v.append(c + b * (corner * h))
	var faces := [[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [3, 7, 6, 2], [0, 1, 5, 4]]
	for f in faces:
		var fc: Vector3 = (v[f[0]] + v[f[2]]) * 0.5
		_quad_out(st, v[f[0]], v[f[1]], v[f[2]], v[f[3]], fc - c)


func _prism(st: SurfaceTool, base: Vector3, r0: float, r1: float, h: float, sides: int, col: Color) -> void:
	st.set_color(col)
	for i in sides:
		var a0 := i * TAU / sides
		var a1 := (i + 1) * TAU / sides
		var p0 := base + Vector3(cos(a0) * r0, 0, sin(a0) * r0)
		var p1 := base + Vector3(cos(a1) * r0, 0, sin(a1) * r0)
		var q0 := base + Vector3(cos(a0) * r1, h, sin(a0) * r1)
		var q1 := base + Vector3(cos(a1) * r1, h, sin(a1) * r1)
		var out := Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))
		_quad_out(st, p0, q0, q1, p1, out)


func _cone(st: SurfaceTool, base: Vector3, r: float, h: float, sides: int, col: Color) -> void:
	st.set_color(col)
	var tip := base + Vector3(0, h, 0)
	for i in sides:
		var a0 := i * TAU / sides
		var a1 := (i + 1) * TAU / sides
		var p0 := base + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := base + Vector3(cos(a1) * r, 0, sin(a1) * r)
		var out := Vector3(cos((a0 + a1) * 0.5), r / h, sin((a0 + a1) * 0.5))
		_tri_out(st, p0, tip, p1, out)
		_tri_out(st, p0, p1, base, Vector3.DOWN)


## 加一個三角形，並讓正面朝向 out（Godot 以順時針為正面）。
func _tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	if (b - a).cross(c - a).dot(out) > 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _quad_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	_tri_out(st, a, b, c, out)
	_tri_out(st, a, c, d, out)
