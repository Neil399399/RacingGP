@tool
class_name TrackEnvironment
extends Node3D
## 依賽道風格程序化生成周邊環境：
## - 全部：起伏地形（依賽道高度內插）、護牆（含碰撞）、看台與觀眾、維修區、廣告牌、旗幟
## - PARK（常設賽道）：樹林、灌木、遠山
## - CITY（街道賽）：沿賽道的城市建築，牆緊貼路面，全程廣告牆與防護網
## - DESERT（沙漠）：沙地、棕櫚樹、遠方沙丘
## - 夜賽：沿賽道的照明燈桿、大樓亮燈
##
## 物件的網格與材質在 TracksideKit，這裡只決定放在哪裡。
## 大量重複物件都用 MultiMesh，並依 300m 區塊切分，讓視錐剔除仍然有效。
## 所有擺放都會檢查與賽道中心線的距離，避免物件蓋到賽道上（交叉 / 平行路段也安全）。

const CELL := 40.0           ## 距離查詢用空間雜湊格大小
const CHUNK := 300.0         ## MultiMesh 分塊大小
const TERRAIN_STEP := 10.0   ## 地形網格間距
const TERRAIN_MARGIN := 500.0  ## 地形網格超出賽道範圍的距離，外面接平面
const COARSE := 40.0         ## 遠處地形（調和內插）的粗網格間距
## 地形在賽道附近比路面低多少（藏在路面 / 緩衝區厚度之下）
const TERRAIN_UNDER_ROAD := 0.3
## 主直道（起終點前後這麼多公尺內）用混凝土牆 + 廣告牌 + 防護網
const MAIN_STRAIGHT := 300.0
const AD_PITCH := 8.0        ## 牆上一塊廣告牌的長度（護牆每段 2 m 的整數倍）
## 夜賽照明燈的群組，Race 依畫質開關
const FLOODLIGHT_GROUP := &"floodlights"
const TREE_CHUNK := 200.0
const TREE_LOD := 230.0      ## 超過這個距離的樹換成低面數團塊
const TREE_VARIANTS := 2
const PAINTED_MAT_PATH := "res://resources/materials/vertex_color.tres"
## 各風格的地面 PBR 材質（Poly Haven / ambientCG，CC0）
const GROUND_MATS := {
	TrackDefinition.Style.PARK: "res://resources/materials/grass.tres",
	TrackDefinition.Style.DESERT: "res://resources/materials/sand.tres",
	TrackDefinition.Style.CITY: "res://resources/materials/concrete_ground.tres",
}

var track: Track
var geo: TrackGeometry
var def: TrackDefinition
var rng := RandomNumberGenerator.new()

var _grid := {}              ## Vector2i -> PackedVector2Array
var _samples := PackedVector2Array()
var _vc_mat: Material
var _bounds := Rect2()
## 地形高度網格（列優先，x 方向 _hm_w 個點）
var _hm := PackedFloat32Array()
var _hm_w := 0
var _hm_d := 0
var _hm_origin := Vector2.ZERO
var _mean_h := 0.0
## 看台位置 (progress, side)、彎道外側區段、大型物件佔地圓 (x, z, 半徑)
var _stand_spots: Array[Vector2] = []
var _stand_xforms: Array[Transform3D] = []
var _corner_zones: Array[Vector3] = []
var _occupied: Array[Vector3] = []
var _home_ad := -1           ## 本賽道地名的廣告牌編號，-1 = 沒有


func build(p_track: Track, p_def: TrackDefinition) -> void:
	track = p_track
	geo = track.geometry
	def = p_def
	rng.seed = def.env_seed
	# 護牆 / 看台 / 維修區：顏色來自頂點色，表面細節來自混凝土 PBR 貼圖
	_vc_mat = load(PAINTED_MAT_PATH)

	_home_ad = TracksideKit.AD_TEXTS.find(def.location.to_upper(), TracksideKit.AD_GENERIC)
	_index_centerline()
	_find_corner_zones()
	_build_ground()
	# 先放看台 / 維修區 / 看板並登記佔地，樹與大樓再避開；護牆外觀要知道看台在哪
	_build_grandstands()
	_build_pit_building()
	_build_walls()
	_build_trackside_signs()
	_build_flags()
	if def.style != TrackDefinition.Style.CITY:
		_build_hills()
	match def.style:
		TrackDefinition.Style.PARK:
			_build_trees(false, int(geo.length / 1.1))
			GrassVerge.new().build(self, load(GROUND_MATS[def.style]))
		TrackDefinition.Style.DESERT:
			_build_trees(true, int(geo.length / 20.0))
		TrackDefinition.Style.CITY:
			_build_city()
	if def.night:
		_build_lights()


# ---------------------------------------------------------------- 距離查詢

func _index_centerline() -> void:
	_samples = geo.centerline_2d(3.0)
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
	var t := geo.transform_at_progress(progress)
	var fwd := -t.basis.z
	var r := t.basis.x
	var slope := r.y / maxf(Vector2(r.x, r.z).length(), 0.01)
	return [Vector2(t.origin.x, t.origin.z), Vector2(fwd.x, fwd.z).normalized(), Vector2(r.x, r.z).normalized(), t.origin.y, slope]


# ---------------------------------------------------------------- 地面

func _build_ground() -> void:
	var surfaces := {
		TrackDefinition.Style.PARK: Surfaces.GRASS,
		TrackDefinition.Style.DESERT: Surfaces.SAND,
		TrackDefinition.Style.CITY: Surfaces.RUNOFF,
	}
	_build_heightmap()
	_choose_stand_sites()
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


func terrain_surface_height(p: Vector2) -> float:
	var gx := clampf((p.x - _hm_origin.x) / TERRAIN_STEP, 0.0, _hm_w - 1.001)
	var gz := clampf((p.y - _hm_origin.y) / TERRAIN_STEP, 0.0, _hm_d - 1.001)
	var k := int(gz) * _hm_w + int(gx)
	var fx := gx - int(gx)
	var fz := gz - int(gz)
	var b := _hm[k + 1]
	var c := _hm[k + _hm_w]
	if fx + fz <= 1.0:
		return _hm[k] + (b - _hm[k]) * fx + (c - _hm[k]) * fz
	var d := _hm[k + _hm_w + 1]
	return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)


## 地形高度網格：
## 1. 粗網格：有賽道經過的格子固定為賽道平均高度，外框固定為全賽道平均，
##    其餘以 SOR 解拉普拉斯方程（調和內插）→ 賽道之間是平滑的丘陵 / 谷地。
## 2. 細網格：賽道附近（到護牆外一點）直接用最近中心線的高度（略低於路面），
##    再往外平滑過渡到粗網格。
func _build_heightmap() -> void:
	var cl := geo.centerline_banked(3.0)
	var pts: PackedVector3Array = cl[0]
	var rights: PackedVector2Array = cl[1]
	var slopes: PackedFloat32Array = cl[2]
	var edge := geo.surface_edge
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
	var band := maxf(geo.wall_offset + 2.0, geo.road_half_width + geo.runoff_width + 16.0)
	var blend := band + 40.0
	# 路面 / 緩衝區周圍一格內若有「另一段」賽道（髮夾彎、立體交叉），取兩段中較低的高度，
	# 地形才不會從較低那段的路面冒出來。同一段前後的點不算（否則坡道旁的地形會被壓低成溝）。
	var zone := geo.surface_edge + TERRAIN_STEP * 1.5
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
		TracksideKit.quad_out(st, a, b, c, d, Vector3.UP)
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh


# ---------------------------------------------------------------- 護牆

enum Barrier { ARMCO, TECPRO, BOARDS }

## 碰撞用的護牆是一整片連續的牆（各風格都一樣），比看得到的護欄高（COLLISION_HEIGHT），車子彈起來也飛不過去；
## 位置由 TrackBounds 決定。看得到的護欄另外依路段換外觀：
## - 街道賽、主直道、看台前、高架段：混凝土牆 + 廣告牌 + 防護網
## - 彎道外側：紅白防撞塊
## - 其他：雙層波形鋼護欄
func _build_walls() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := ceili(geo.length / 1.5)
	var step := geo.length / n
	for side in [-1.0, 1.0]:
		var prev := _wall_point(0.0, side)
		for i in range(1, n + 1):
			var cur := _wall_point(i * step, side)
			var span := _wall_span(prev, cur, side)
			if not span.is_empty():
				_wall_segment(st, span[0], span[1])
			prev = cur
	var mesh := st.commit()
	if mesh.get_surface_count() == 0:
		return
	var body := StaticBody3D.new()
	body.name = "Walls"
	body.set_meta(&"surface", Surfaces.RUNOFF)
	add_child(body)
	if not Engine.is_editor_hint():
		var shape := mesh.create_trimesh_shape() as ConcavePolygonShape3D
		# 只擋從賽道內往外的車：萬一有車在牆外，才不會被牆擋著回不來
		shape.backface_collision = false
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
	_build_barriers()


func _wall_height() -> float:
	return 1.2 if def.style == TrackDefinition.Style.CITY else 1.0


## 進度 o 處的護牆斷面：內 / 外側位置、牆底高度（路面 / 地形高度，含側傾）、是否可放（沒有蓋到另一段賽道）。
## extra：比護牆再往外多少公尺。
func _wall_point(o: float, side: float, extra := 0.0, thick := 0.5) -> Dictionary:
	var f: Array = _frame2(o)
	var off := track.bounds.wall_offset_at(o) + extra
	var inner: Vector2 = f[0] + f[2] * side * off
	var y: float = f[3] + clampf(side * off, -geo.surface_edge, geo.surface_edge) * f[4]
	if off > geo.surface_edge + 0.5:
		# 牆在路面 / 緩衝區之外就立在地形上：兩段高度不同的賽道相鄰時，牆底才不會懸空讓車鑽過去
		y = ground_height(inner) + TERRAIN_UNDER_ROAD
	return {
		"inner": inner,
		"outer": f[0] + f[2] * side * (off + thick),
		"to_track": -f[2] * side,
		"y": y,
		"o": o,
		"ok": track.bounds.is_boundary(inner, o),
	}


## 兩個相鄰斷面之間要放的牆 [起點, 終點]，不用放則為空。只有一端可放時（牆接到另一段賽道的牆），
## 用二分法找出交界，讓兩段牆真的接在一起、不留缺口。
func _wall_span(a: Dictionary, b: Dictionary, side: float) -> Array:
	if a.ok and b.ok:
		return [a, b]
	if not a.ok and not b.ok:
		return []
	var good := a if a.ok else b
	var bad := b if a.ok else a
	for _i in 6:
		var mid := _wall_point((good.o + bad.o) * 0.5, side)
		if mid.ok:
			good = mid
		else:
			bad = mid
	return [a, good] if a.ok else [good, b]


## 碰撞牆的高度：高速衝過坡頂會飛起來好幾公尺，所以比看得到的護欄高很多。
## 立體交叉的下層例外（鈴鹿上下層差約 7 m），牆不能頂到上層路面。
const COLLISION_HEIGHT := 12.0
const COLLISION_HEIGHT_UNDER := 5.0


## 進度 progress 處碰撞牆比地面高多少。
func collision_height(progress: float) -> float:
	return COLLISION_HEIGHT_UNDER if track.bounds.under_bridge(progress) else COLLISION_HEIGHT


## 護牆一段（碰撞用，朝賽道的單面牆）；牆底往下埋一點避免地形起伏露縫。
func _wall_segment(st: SurfaceTool, a: Dictionary, b: Dictionary) -> void:
	const BURY := 1.5
	var a0 := Vector3(a.inner.x, a.y - BURY, a.inner.y)
	var b0 := Vector3(b.inner.x, b.y - BURY, b.inner.y)
	var up := Vector3(0, collision_height(a.o) + BURY, 0)
	TracksideKit.quad_out(st, a0, b0, b0 + up, a0 + up, Vector3(a.to_track.x, 0, a.to_track.y))


## progress 是否在 center ± half 公尺內（環狀）。
func _within(progress: float, center: float, half: float) -> bool:
	var d := absf(fposmod(progress - center + geo.length * 0.5, geo.length) - geo.length * 0.5)
	return d <= half


func _barrier_kind(o: float, side: float) -> Barrier:
	if def.style == TrackDefinition.Style.CITY or _within(o, 0.0, MAIN_STRAIGHT) or track.bounds.on_bridge(o):
		return Barrier.BOARDS
	for s in _stand_spots:
		if s.y == side and _within(o, s.x, TracksideKit.STAND_LENGTH * 0.5 + 6.0):
			return Barrier.BOARDS
	for c in _corner_zones:
		if c.z == side and _within(o, (c.x + c.y) * 0.5, (c.y - c.x) * 0.5):
			return Barrier.TECPRO
	return Barrier.ARMCO


## 彎道外側區段：Vector3(開始進度, 結束進度, 外側 ±1)，出彎側多留一段。
func _find_corner_zones() -> void:
	_corner_zones.clear()
	for c in geo.corners:
		_corner_zones.append(Vector3(c.start - 10.0, c.end + 40.0, -c.side))


func _build_barriers() -> void:
	var step := 2.0
	var h := _wall_height()
	var n := ceili(geo.length / step)
	var concrete := Color(0.74, 0.74, 0.72)
	var fence_posts: Array[Transform3D] = []
	var armco_posts: Array[Transform3D] = []
	var tools := {}  # "種類_區塊" -> SurfaceTool
	var layer := func(kind: String, chunk: int) -> SurfaceTool:
		var key := "%s_%d" % [kind, chunk]
		if not tools.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.set_smooth_group(-1)
			tools[key] = st
		return tools[key]
	# 雙層波形鋼護欄的斷面：(往賽道凸出, 高度)
	var wave := PackedVector2Array([Vector2(0, 0.14), Vector2(0.08, 0.2), Vector2(0.08, 0.27), Vector2(0.01, 0.33), Vector2(0.08, 0.39), Vector2(0.08, 0.46), Vector2(0, 0.52)])
	var red := Color(0.72, 0.035, 0.035)
	var white := Color(0.88, 0.88, 0.88)
	for side: float in [-1.0, 1.0]:
		var prev := _wall_point(0.0, side)
		for i in range(1, n + 1):
			var o := minf(i * step, geo.length)
			var cur := _wall_point(o, side)
			var span := _wall_span(prev, cur, side)
			prev = cur
			if span.is_empty():
				continue
			var from: Dictionary = span[0]
			var to: Dictionary = span[1]
			var chunk := int(o / CHUNK) * 2 + (1 if side > 0.0 else 0)
			# 以一塊廣告牌為單位決定護欄種類，換段時廣告牌才不會被切一半
			var mid := (floorf((i - 1) * step / AD_PITCH) + 0.5) * AD_PITCH
			var inward := Vector3(to.to_track.x, 0, to.to_track.y)
			var a := Vector3(from.inner.x, from.y, from.inner.y)
			var b := Vector3(to.inner.x, to.y, to.inner.y)
			var kind := _barrier_kind(mid, side)
			match kind:
				Barrier.BOARDS:
					var st: SurfaceTool = layer.call("Painted", chunk)
					st.set_color(concrete)
					_profile(st, a, b, inward, 0.0, -0.8, 0.0, 0.1, inward)
					_profile(st, a, b, inward, 0.0, h, -0.5, h, Vector3.UP)
					_profile(st, a, b, inward, -0.5, h, -0.5, -0.8, -inward)
					# 廣告牌：一塊 = AD_PITCH 公尺，從賽道看文字由左到右
					var per := int(AD_PITCH / step)
					var ad := _ad_index(int((i - 1) / per) + (3 if side > 0.0 else 0))
					var uv := TracksideKit.ad_uv(ad)
					var k := (i - 1) % per
					uv.size.x /= per
					uv.position.x += uv.size.x * (k if side < 0.0 else per - 1 - k)
					var lo := Vector3(0, 0.1, 0) + inward * 0.01
					var hi := Vector3(0, h, 0) + inward * 0.01
					var left := a if side < 0.0 else b
					var right := b if side < 0.0 else a
					TracksideKit.quad_uv(layer.call("Boards", chunk), left + lo, right + lo, right + hi, left + hi, uv, inward)
					# 防護網：直立 2.6 m，上緣往賽道內彎
					var net: SurfaceTool = layer.call("Fence", chunk)
					var base := Vector3(0, h, 0) - inward * 0.3
					var top := base + Vector3(0, 2.6, 0)
					var lip := top + Vector3(0, 0.55, 0) + inward * 0.5
					TracksideKit.quad_uv(net, a + base, b + base, b + top, a + top, Rect2(i * 10, 0, 10, 13), inward)
					TracksideKit.quad_uv(net, a + top, b + top, b + lip, a + lip, Rect2(i * 10, 0, 10, 3.7), inward)
					var foot := b + base
					# 和另一段賽道的牆相接處略微伸進對方範圍，不立柱子
					if i % 2 == 0 and track.bounds.overshoot(Vector2(foot.x, foot.z), o) > 0.1:
						fence_posts.append(_facing(foot, inward))
				Barrier.TECPRO:
					var st: SurfaceTool = layer.call("Painted", chunk)
					# 每塊 2 m，尾端留深色接縫
					var e := b.lerp(a, 0.05)
					for band in [[-0.6, 0.42, red], [0.42, 0.62, white], [0.62, 1.0, red]]:
						st.set_color(band[2])
						_profile(st, a, e, inward, 0.0, band[0], 0.0, band[1], inward)
					st.set_color(red)
					_profile(st, a, e, inward, 0.0, 1.0, -0.5, 1.0, Vector3.UP)
					_profile(st, a, b, inward, -0.5, 1.0, -0.5, -0.8, -inward)
					st.set_color(Color(0.05, 0.05, 0.055))
					_profile(st, e, b, inward, -0.06, -0.6, -0.06, 0.96, inward)
					_profile(st, e, b, inward, -0.06, 0.96, -0.5, 0.96, Vector3.UP)
				Barrier.ARMCO:
					var st: SurfaceTool = layer.call("Armco", chunk)
					st.set_color(Color(0.62, 0.64, 0.66))
					for row in 2:
						for q in wave.size() - 1:
							var p0 := wave[q]
							var p1 := wave[q + 1]
							var out := inward * absf(p1.y - p0.y) + Vector3.UP * (p0.x - p1.x)
							_profile(st, a, b, inward, p0.x - 0.08, p0.y + row * 0.44, p1.x - 0.08, p1.y + row * 0.44, out)
							# 背面
							_profile(st, a, b, inward, p0.x - 0.1, p0.y + row * 0.44, p1.x - 0.1, p1.y + row * 0.44, -out)
					if i % 2 == 0:
						armco_posts.append(_facing(b - inward * 0.18, inward))
	var mats := {
		"Painted": _vc_mat, "Boards": TracksideKit.ad_material(),
		"Fence": TracksideKit.fence_material(), "Armco": TracksideKit.metal_material(),
	}
	for key: String in tools:
		var st: SurfaceTool = tools[key]
		st.generate_normals()
		var layer_name := key.get_slice("_", 0)
		var mi := _add_mesh("Barrier" + key, st.commit(), mats[layer_name])
		if layer_name != "Painted":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 防護網柱：直立段 + 往內彎的上段
	var post := SurfaceTool.new()
	post.begin(Mesh.PRIMITIVE_TRIANGLES)
	post.set_smooth_group(-1)
	TracksideKit.box(post, Vector3(0, 1.2, 0.05), Vector3(0.09, 2.8, 0.09), Color(0.45, 0.47, 0.49))
	TracksideKit.box_basis(post, Vector3(0, 2.87, -0.2), Vector3(0.07, 0.76, 0.07), Basis(Vector3.RIGHT, -0.74), Color(0.45, 0.47, 0.49))
	post.generate_normals()
	var post_mesh := post.commit()
	post_mesh.surface_set_material(0, mats["Armco"])
	_multimesh_chunks("FencePosts", post_mesh, fence_posts, [], false, CHUNK, 0.0, 450.0)
	var stub := SurfaceTool.new()
	stub.begin(Mesh.PRIMITIVE_TRIANGLES)
	stub.set_smooth_group(-1)
	TracksideKit.box(stub, Vector3(0, 0.2, 0), Vector3(0.12, 1.7, 0.14), Color(0.42, 0.43, 0.44))
	stub.generate_normals()
	var stub_mesh := stub.commit()
	stub_mesh.surface_set_material(0, mats["Armco"])
	_multimesh_chunks("ArmcoPosts", stub_mesh, armco_posts, [], false, CHUNK, 0.0, 300.0)


## 沿護牆一段的長條面：斷面從 (x0, y0) 到 (x1, y1)，x 往賽道為正。
func _profile(st: SurfaceTool, a: Vector3, b: Vector3, inward: Vector3, x0: float, y0: float, x1: float, y1: float, out: Vector3) -> void:
	var p0 := inward * x0 + Vector3.UP * y0
	var p1 := inward * x1 + Vector3.UP * y1
	TracksideKit.quad_out(st, a + p0, b + p0, b + p1, a + p1, out)


## 直立、-Z 朝 dir（水平）的 Transform。
func _facing(origin: Vector3, dir: Vector3) -> Transform3D:
	var z := -dir.normalized()
	return Transform3D(Basis(Vector3.UP.cross(z).normalized(), Vector3.UP, z), origin)


## 第 k 塊廣告牌要用哪一格：每三塊穿插一塊本賽道的地名。
func _ad_index(k: int) -> int:
	if k % 3 == 0 and _home_ad >= 0:
		return _home_ad
	return posmod(k * 5 + def.env_seed, TracksideKit.AD_GENERIC)


func _add_mesh(node_name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	if mat:
		mesh.surface_set_material(0, mat)
	add_child(mi)
	return mi


# ---------------------------------------------------------------- 佔地

## 登記大型物件的佔地圓，之後放的樹 / 大樓會避開。
func _occupy(p: Vector2, radius: float) -> void:
	_occupied.append(Vector3(p.x, p.y, radius))


func _is_free(p: Vector2, radius: float) -> bool:
	for o in _occupied:
		var r := o.z + radius
		if p.distance_squared_to(Vector2(o.x, o.y)) < r * r:
			return false
	return true


# ---------------------------------------------------------------- 看台 / 維修區

## 選看台位置並登記佔地，然後把佔地內高過看台前緣的地形削平（街道賽旁常是陡坡）。
## 必須在地形高度算好之後、地形網格產生之前呼叫。
func _choose_stand_sites() -> void:
	var spots: Array[Vector2] = []  # (progress, side)
	# 主看台：起終點直線外側
	var pit_side := _pit_side()
	for k in [-3, -2, -1, 0, 1, 2]:
		spots.append(Vector2(k * 44.0 - 8.0, -pit_side))
	# 彎道看台：找曲率最大的幾個彎，放在彎外側
	for c in _top_corners(7, 250.0):
		spots.append(Vector2(c.x, -signf(c.y)))
	var base_off := geo.wall_offset + 6.0
	var half := TracksideKit.STAND_LENGTH * 0.5
	var depth := TracksideKit.STAND_DEPTH
	for s in spots:
		var f: Array = _frame2(s.x)
		var back: Vector2 = f[2] * s.y  # 遠離賽道
		var pos: Vector2 = f[0] + back * base_off
		# 四個角都不能碰到賽道，也不能疊到別的看台
		var ok := _is_free(pos + back * depth * 0.5, 8.0)
		for corner: Vector2 in [Vector2(-half, 0), Vector2(half, 0), Vector2(-half, depth), Vector2(half, depth), Vector2(0, depth)]:
			var q: Vector2 = pos + f[1] * corner.x + back * corner.y
			ok = ok and dist_to_track(q, geo.wall_offset + 3.0) > geo.wall_offset + 1.0
		if not ok:
			continue
		var ground := -INF
		for x: float in [-half, 0.0, half]:
			ground = maxf(ground, ground_height(pos + f[1] * x))
		_stand_spots.append(s)
		_stand_xforms.append(_facing(Vector3(pos.x, ground, pos.y), Vector3(-back.x, 0, -back.y)))
		for x: float in [-half * 0.7, 0.0, half * 0.7]:
			_occupy(pos + f[1] * x + back * depth * 0.5, 11.0)
	for t in _stand_xforms:
		_cut_terrain(t, Rect2(-half, -4.0, half * 2.0, depth + 4.0))


## 把 t 的局部矩形 area（x, z）內的地形壓到 t 的高度以下，外圍以 1:1 的邊坡接回原地形。
## 只會削低、不會填高，也不動護牆以內（路面旁）的地形。
func _cut_terrain(t: Transform3D, area: Rect2) -> void:
	var inv := t.affine_inverse()
	var margin := TERRAIN_STEP  # 網格間距大於邊坡，多留一格才蓋得到整個佔地
	var reach := area.size.length() + 60.0
	var ci := roundi((t.origin.x - _hm_origin.x) / TERRAIN_STEP)
	var cj := roundi((t.origin.z - _hm_origin.y) / TERRAIN_STEP)
	var r := ceili(reach / TERRAIN_STEP)
	for j in range(maxi(cj - r, 0), mini(cj + r + 1, _hm_d)):
		for i in range(maxi(ci - r, 0), mini(ci + r + 1, _hm_w)):
			var k := j * _hm_w + i
			if _hm[k] <= t.origin.y:
				continue
			var p := Vector2(_hm_origin.x + i * TERRAIN_STEP, _hm_origin.y + j * TERRAIN_STEP)
			if dist_to_track(p, geo.wall_offset + 3.0) < geo.wall_offset + 2.0:
				continue
			var l := inv * Vector3(p.x, t.origin.y, p.y)
			var dx := maxf(maxf(area.position.x - l.x, l.x - area.end.x), 0.0)
			var dz := maxf(maxf(area.position.y - l.z, l.z - area.end.y), 0.0)
			_hm[k] = minf(_hm[k], t.origin.y + maxf(0.0, Vector2(dx, dz).length() - margin))


func _build_grandstands() -> void:
	var meshes: Array[ArrayMesh] = []
	for v in 2:
		var ads: Array[int] = []
		for k in 5:
			ads.append(_ad_index(k + v * 4 + 1))
		meshes.append(TracksideKit.grandstand_mesh(ads))
	var crowd := _crowd_variants()
	for i in _stand_xforms.size():
		var node := Node3D.new()
		node.name = "Grandstand%d" % i
		node.transform = _stand_xforms[i]
		add_child(node)
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[i % meshes.size()]
		node.add_child(mi)
		for mm: MultiMesh in crowd[i % crowd.size()]:
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 900.0
			node.add_child(mmi)


## 三種座椅配色 + 觀眾分布，各看台輪流共用：[[座椅 MultiMesh, 觀眾 MultiMesh], ...]。
func _crowd_variants() -> Array:
	var seats := TracksideKit.seat_positions()
	var seat_mesh := TracksideKit.seat_mesh()
	var person := TracksideKit.spectator_mesh()
	var seat_cols := [Color(0.08, 0.2, 0.55), Color(0.75, 0.1, 0.08), Color(0.8, 0.8, 0.8), Color(0.9, 0.55, 0.05)]
	var shirts := [Color(0.85, 0.85, 0.85), Color(0.75, 0.05, 0.05), Color(0.95, 0.42, 0.02), Color(0.05, 0.12, 0.4),
		Color(0.03, 0.42, 0.38), Color(0.05, 0.05, 0.06), Color(0.9, 0.75, 0.1), Color(0.1, 0.35, 0.75)]
	var out := []
	for v in 3:
		var base: Color = seat_cols[v]
		var alt: Color = seat_cols[(v + 2) % seat_cols.size()]
		var sm := _new_multimesh(seat_mesh, seats.size())
		var people := PackedVector3Array()
		for i in seats.size():
			var p := seats[i]
			sm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
			# 走道之間一區一色
			sm.set_instance_color(i, base if posmod(floori((p.x + 5.0) / 10.0), 2) == 0 else alt)
			if rng.randf() < 0.72:
				people.append(p)
		var pm := _new_multimesh(person, people.size())
		for i in people.size():
			var b := Basis(Vector3.UP, rng.randf_range(-0.35, 0.35)).scaled(Vector3.ONE * rng.randf_range(0.88, 1.08))
			pm.set_instance_transform(i, Transform3D(b, people[i]))
			var c: Color = shirts[rng.randi() % shirts.size()]
			pm.set_instance_color(i, c * rng.randf_range(0.8, 1.1))
		out.append([sm, pm])
	return out


func _new_multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


## 維修區：車庫（一間一色）、二樓玻璃貴賓室、外挑屋頂，一端是控制塔；後方是圍場的卡車與接待中心。
func _build_pit_building() -> void:
	var side := _pit_side()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # 平面著色：方塊邊緣不要被平滑成圓弧
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	glass.set_smooth_group(-1)
	var building_off := geo.wall_offset + 16.0
	var lane_off := geo.wall_offset + 6.0
	var white := Color(0.88, 0.89, 0.9)
	var teams := [Color(0.05, 0.1, 0.35), Color(0.75, 0.04, 0.05), Color(0.02, 0.55, 0.5), Color(0.55, 0.56, 0.58),
		Color(0.95, 0.42, 0.02), Color(0.02, 0.3, 0.2), Color(0.1, 0.4, 0.85), Color(0.9, 0.35, 0.6)]
	var any := false
	var prev_floor := INF
	for i in range(-12, 12):
		var prog := i * 12.0
		var f: Array = _frame2(prog)
		var pos: Vector2 = f[0] + f[2] * side * building_off
		if dist_to_track(pos, building_off + 10.0) < building_off - 1.0:
			continue
		any = true
		var team := (teams[posmod(floori(i / 3.0), teams.size())] as Color).srgb_to_linear()  # painted_detail 的頂點色是線性值
		var o_t := _facing(Vector3(pos.x, 0, pos.y), Vector3(-f[2].x, 0, -f[2].y) * side)
		var b := o_t.basis
		# 維修道高度就是車庫地板；牆往下延伸，坡地上不會懸空
		var lane: Vector2 = f[0] + f[2] * side * lane_off
		var floor_y := ground_height(lane) + 0.05
		var o := Vector3(pos.x, floor_y, pos.y)
		var put := func(tool: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
			TracksideKit.box_basis(tool, o + b * c, s, b, col)
		put.call(st, Vector3(0, 0.15, 0.6), Vector3(12.4, 8.3, 12.8), white)                  # 一樓主體
		put.call(st, Vector3(0, 1.75, -5.82), Vector3(9.4, 3.5, 0.1), Color(0.045, 0.045, 0.05)) # 車庫內部（深色）
		for x: float in [-6.0, 6.0]:
			put.call(st, Vector3(x, 1.9, -6.1), Vector3(0.7, 4.8, 0.7), white)
		put.call(st, Vector3(0, 3.9, -6.2), Vector3(12.4, 0.75, 0.5), team)                    # 隊伍色帶
		put.call(st, Vector3(0, 4.4, -6.6), Vector3(12.4, 0.2, 2.0), white)                    # 二樓陽台
		put.call(glass, Vector3(0, 5.9, 1.4), Vector3(12.4, 3.2, 10.6), white)                 # 玻璃貴賓室
		put.call(st, Vector3(6.1, 5.9, -3.95), Vector3(0.18, 3.2, 0.18), white)
		put.call(st, Vector3(0, 7.65, -0.2), Vector3(12.4, 0.3, 15.6), Color(0.94, 0.94, 0.95)) # 外挑屋頂
		TracksideKit.box_basis(st, Vector3(lane.x, floor_y - 0.52, lane.y), Vector3(12.4, 1.0, 10.0), b, Color(0.22, 0.22, 0.24))
		_occupy(pos, 12.0)
		if prev_floor == INF:  # 第一間旁邊是控制塔
			put.call(st, Vector3(0, 6.0, 3.0), Vector3(7.0, 20.0, 7.0), white)
			for lvl in 3:
				put.call(glass, Vector3(0, 9.8 + lvl * 2.6, 3.0), Vector3(7.3, 1.5, 7.3), white)
			put.call(st, Vector3(0, 16.6, 3.0), Vector3(8.6, 0.35, 8.6), Color(0.94, 0.94, 0.95))
			put.call(st, Vector3(0, 19.0, 3.0), Vector3(0.18, 5.0, 0.18), Color(0.4, 0.42, 0.44))
		prev_floor = floor_y
		_build_paddock_row(st, glass, f, side, building_off, team, i)
	if not any:
		return
	st.generate_normals()
	_add_mesh("PitBuilding", st.commit(), _vc_mat)
	glass.generate_normals()
	_add_mesh("PitGlass", glass.commit(), TracksideKit.glass_material(def.night))


## 圍場一格：貨櫃車與接待中心（放不下就略過，街道賽沒有空間通常不會出現）。
func _build_paddock_row(st: SurfaceTool, glass: SurfaceTool, f: Array, side: float, building_off: float, team: Color, i: int) -> void:
	if def.style == TrackDefinition.Style.CITY:
		return
	var b := _facing(Vector3.ZERO, Vector3(-f[2].x, 0, -f[2].y) * side).basis
	for row in 2:
		var p: Vector2 = f[0] + f[2] * side * (building_off + (19.0 if row == 0 else 42.0))
		if dist_to_track(p, geo.wall_offset + 14.0) < geo.wall_offset + 12.0:
			continue
		var o := Vector3(p.x, _footing(p, 7.0), p.y)
		if row == 0:
			for x: float in [-3.0, 3.0]:  # 兩輛貨櫃車
				TracksideKit.box_basis(st, o + b * Vector3(x, 2.5, 1.0), Vector3(2.6, 3.0, 11.0), b, team if x < 0.0 else team.lerp(Color.WHITE, 0.75))
				TracksideKit.box_basis(st, o + b * Vector3(x, 1.7, -6.2), Vector3(2.5, 2.7, 2.4), b, team)
				TracksideKit.box_basis(st, o + b * Vector3(x, 0.4, -0.6), Vector3(2.2, 1.4, 12.6), b, Color(0.05, 0.05, 0.055))
		elif posmod(i, 2) == 0:
			TracksideKit.box_basis(st, o + b * Vector3(0, 1.4, 0), Vector3(16.0, 5.2, 9.0), b, Color(0.86, 0.86, 0.87))
			TracksideKit.box_basis(glass, o + b * Vector3(0, 5.0, 0), Vector3(15.0, 2.4, 8.2), b, Color.WHITE)
			TracksideKit.box_basis(st, o + b * Vector3(0, 6.4, 0), Vector3(17.0, 0.5, 10.0), b, team)
		_occupy(p, 9.0)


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
	while o < geo.length:
		cand.append(Vector2(o, geo.curvature_at(o, 15.0)))
		o += step
	cand.sort_custom(func(a, b): return absf(a.y) > absf(b.y))
	var out: Array[Vector2] = []
	for c in cand:
		var ok := true
		for p in out:
			var d := absf(c.x - p.x)
			if minf(d, geo.length - d) < min_gap:
				ok = false
				break
		if ok:
			out.append(c)
			if out.size() >= count:
				break
	return out


# ---------------------------------------------------------------- 賽道旁小物件

## 煞車距離牌（150 / 100 / 50）、彎道外側的大型廣告看板、賽會崗亭。
func _build_trackside_signs() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var ads := SurfaceTool.new()
	ads.begin(Mesh.PRIMITIVE_TRIANGLES)
	ads.set_smooth_group(-1)
	var grey := Color(0.4, 0.42, 0.44)
	var any := false
	for i in geo.corners.size():
		var c := geo.corners[i]
		var outer := -c.side
		var prev_end := geo.corners[i - 1].end - (geo.length if i == 0 else 0.0)
		# 前面有夠長的直線才需要距離牌；放在彎外側的牆頂，面向來車
		if c.start - prev_end > 220.0:
			for k in 3:
				var w := _wall_point(c.start - (150.0 - k * 50.0), outer, 0.2, 0.0)
				if not w.ok:
					continue
				var f: Array = _frame2(c.start - (150.0 - k * 50.0))
				var t := _facing(Vector3(w.inner.x, w.y, w.inner.y), Vector3(-f[1].x, 0, -f[1].y))
				TracksideKit.box_basis(st, t * Vector3(0, 1.2, 0.08), Vector3(0.1, 2.4, 0.08), t.basis, grey)
				TracksideKit.box_basis(st, t * Vector3(0, 2.2, 0.03), Vector3(1.3, 1.3, 0.06), t.basis, grey)
				_sign_quad(ads, t, Vector3(0, 2.2, -0.01), Vector2(1.24, 1.24), TracksideKit.sign_uv(k))
				any = true
		var mid := c.middle()
		var size := Vector2(12.8, 1.6)
		for k in 2:
			var prog := mid + (k - 0.5) * 15.0
			var f: Array = _frame2(prog)
			var p: Vector2 = f[0] + f[2] * outer * (geo.wall_offset + 4.0)
			if def.style == TrackDefinition.Style.CITY or not _is_free(p, 7.0) or dist_to_track(p, geo.wall_offset + 5.0) < geo.wall_offset + 3.0:
				continue
			var t := _facing(Vector3(p.x, ground_height(p), p.y), Vector3(-f[2].x, 0, -f[2].y) * outer)
			for x: float in [-5.0, 0.0, 5.0]:
				TracksideKit.box_basis(st, t * Vector3(x, 0.9, 0.2), Vector3(0.14, 3.8, 0.14), t.basis, grey)
			TracksideKit.box_basis(st, t * Vector3(0, 2.2, 0.06), Vector3(size.x, size.y, 0.1), t.basis, grey)
			_sign_quad(ads, t, Vector3(0, 2.2, 0.0), size, TracksideKit.ad_uv(_ad_index(i * 2 + k)))
			_occupy(p, 5.0)
			any = true
		# 賽會崗亭：彎道入口外側
		var fm: Array = _frame2(c.start - 15.0)
		var q: Vector2 = fm[0] + fm[2] * outer * (geo.wall_offset + 2.6)
		if def.style != TrackDefinition.Style.CITY and _is_free(q, 2.0) and dist_to_track(q, geo.wall_offset + 4.0) > geo.wall_offset + 1.5:
			var t := _facing(Vector3(q.x, ground_height(q), q.y), Vector3(-fm[2].x, 0, -fm[2].y) * outer)
			var orange := Color(0.95, 0.35, 0.02)
			TracksideKit.box_basis(st, t * Vector3(0, 0.3, 0), Vector3(2.4, 1.6, 2.0), t.basis, orange)
			for x: float in [-1.1, 1.1]:
				for z: float in [-0.9, 0.9]:
					TracksideKit.box_basis(st, t * Vector3(x, 1.7, z), Vector3(0.1, 1.4, 0.1), t.basis, grey)
			TracksideKit.box_basis(st, t * Vector3(0, 2.45, 0), Vector3(2.9, 0.14, 2.5), t.basis, Color(0.9, 0.9, 0.9))
			_occupy(q, 2.0)
			any = true
	any = _build_mode_boards(st, ads) or any
	any = _build_ad_bridges(st, ads) or any
	if not any:
		return
	st.generate_normals()
	_add_mesh("TracksideSigns", st.commit(), _vc_mat)
	ads.generate_normals()
	_add_mesh("TracksideAds", ads.commit(), TracksideKit.ad_material()).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 直線模式（SM）與超車模式（OT）的立牌：兩側牆頂各一面，面向來車。啟動點就在最後一段直線模式的起點，疊在 SM 上面。
func _build_mode_boards(st: SurfaceTool, ads: SurfaceTool) -> bool:
	var boards: Array[Vector3] = []  # (進度, 牌子編號, 中心高度)
	for z in def.straight_zones:
		boards.append(Vector3(z.x, 3, 2.3))
	var lines := geo.overtake_lines(def.straight_zones)
	boards.append(Vector3(lines.x, 4, 2.3))
	boards.append(Vector3(lines.y, 5, 2.3 if def.straight_zones.is_empty() else 3.9))
	var grey := Color(0.4, 0.42, 0.44)
	var any := false
	for b in boards:
		var f: Array = _frame2(b.x)
		for side: float in [-1.0, 1.0]:
			var w := _wall_point(b.x, side, 0.2, 0.0)
			if not w.ok:
				continue
			var t := _facing(Vector3(w.inner.x, w.y, w.inner.y), Vector3(-f[1].x, 0, -f[1].y))
			TracksideKit.box_basis(st, t * Vector3(0, b.z * 0.5, 0.08), Vector3(0.12, b.z, 0.08), t.basis, grey)
			TracksideKit.box_basis(st, t * Vector3(0, b.z, 0.03), Vector3(1.56, 1.56, 0.06), t.basis, grey)
			_sign_quad(ads, t, Vector3(0, b.z, -0.01), Vector2(1.5, 1.5), TracksideKit.sign_uv(int(b.y)))
			any = true
	return any


## t 的 -Z 面上、以 c 為中心的貼圖面。
func _sign_quad(st: SurfaceTool, t: Transform3D, c: Vector3, size: Vector2, uv: Rect2) -> void:
	var h := size * 0.5
	# 從 -Z 側看過來，+X 在左邊
	TracksideKit.quad_uv(st, t * (c + Vector3(h.x, -h.y, 0)), t * (c + Vector3(-h.x, -h.y, 0)),
		t * (c + Vector3(-h.x, h.y, 0)), t * (c + Vector3(h.x, h.y, 0)), uv, -t.basis.z)


## 橫跨賽道的廣告橋：放在最長的兩段直線中間（起終點有門架，避開）。
func _build_ad_bridges(st: SurfaceTool, ads: SurfaceTool) -> bool:
	var gaps: Array[Vector2] = []  # (長度, 中點)
	for i in geo.corners.size():
		var a := geo.corners[i - 1].end - (geo.length if i == 0 else 0.0)
		var b := geo.corners[i].start
		if not _within((a + b) * 0.5, 0.0, 250.0):
			gaps.append(Vector2(b - a, (a + b) * 0.5))
	gaps.sort_custom(func(p, q): return p.x > q.x)
	var built := 0
	var reach := geo.wall_offset + 1.2
	for g in gaps:
		if built >= 2 or g.x < 180.0:
			break
		var f: Array = _frame2(g.y)
		var ok := true
		for side: float in [-1.0, 1.0]:
			var leg: Vector2 = f[0] + f[2] * side * reach
			ok = ok and _is_free(leg, 2.0) and dist_to_track(leg, reach + 2.0) > reach - 0.4
		if not ok:
			continue
		# 面向來車
		var t := _facing(Vector3(f[0].x, f[3], f[0].y), Vector3(-f[1].x, 0, -f[1].y))
		var steel := Color(0.16, 0.17, 0.2)
		for side: float in [-1.0, 1.0]:
			var leg: Vector2 = f[0] + f[2] * side * reach
			var bottom: float = ground_height(leg) - f[3] - 1.0
			TracksideKit.box_basis(st, t * Vector3(side * reach, (8.6 + bottom) * 0.5, 0), Vector3(0.9, 8.6 - bottom, 1.6), t.basis, steel)
			_occupy(leg, 3.0)
		var span := reach * 2.0 + 0.9
		TracksideKit.box_basis(st, t * Vector3(0, 7.7, 0), Vector3(span, 2.0, 1.4), t.basis, steel)
		var count := maxi(1, int(span / 14.4))
		for k in count:
			var x := (k - (count - 1) * 0.5) * 14.4
			_sign_quad(ads, t, Vector3(x, 7.7, -0.72), Vector2(13.6, 1.7), TracksideKit.ad_uv(_ad_index(k + built)))
			var back := t * Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
			_sign_quad(ads, back, Vector3(x, 7.7, -0.72), Vector2(13.6, 1.7), TracksideKit.ad_uv(_ad_index(k + built + 1)))
		built += 1
	return built > 0


## 主看台前的旗桿。
func _build_flags() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	TracksideKit.prism(st, Vector3(0, -0.5, 0), 0.07, 0.045, 9.5, 6, Color(0.8, 0.81, 0.82))
	st.generate_normals()
	var pole := st.commit()
	pole.surface_set_material(0, TracksideKit.metal_material())
	var cols := [Color(0.8, 0.05, 0.06), Color(0.05, 0.2, 0.65), Color(0.02, 0.45, 0.25), Color(0.95, 0.65, 0.05), Color(0.08, 0.08, 0.1)]
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var side := -_pit_side()
	for k in 22:
		var f: Array = _frame2(-150.0 + k * 13.0)
		var off := geo.wall_offset + 3.2
		var p: Vector2 = f[0] + f[2] * side * off
		if dist_to_track(p, off + 2.0) < off - 0.5:
			continue
		# 旗面大致順著賽道方向（同一陣風）
		xforms.append(_facing(Vector3(p.x, ground_height(p), p.y), Vector3(f[2].x, 0, f[2].y)))
		colors.append(cols[k % cols.size()])
	_multimesh_chunks("FlagPoles", pole, xforms, [], false)
	_multimesh_chunks("Flags", TracksideKit.flag_mesh(), xforms, colors, false)


# ---------------------------------------------------------------- 樹 / 城市 / 燈 / 遠山

## 針葉樹比例（依賽道所在地的植被），沒列的用 DEFAULT_CONIFER。
const CONIFER_SHARE := {"Spa Francorchamps": 0.75, "Spielberg": 0.75, "Suzuka": 0.45, "Zandvoort": 0.4, "Montreal": 0.4, "São Paulo": 0.0, "Melbourne": 0.05}
const DEFAULT_CONIFER := 0.18


## 樹：近處是有樹葉的模型，TREE_LOD 公尺外換成低面數團塊（MultiMesh 分塊切換）。
func _build_trees(palm: bool, count: int) -> void:
	var bark := TracksideKit.bark_material()
	var leaves := TracksideKit.leaf_material()
	var core := TracksideKit.plain_material()
	var min_off := geo.wall_offset + 7.0
	var kinds := {}  # Plant -> Array[Transform3D]
	var clump := FastNoiseLite.new()
	clump.seed = def.env_seed
	clump.frequency = 1.0 / 90.0
	var conifer: float = CONIFER_SHARE.get(def.location, DEFAULT_CONIFER)
	var placed := 0
	var tries := count * 4
	while placed < count and tries > 0:
		tries -= 1
		var f: Array = _frame2(rng.randf() * geo.length)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var off := min_off + pow(rng.randf(), 1.5) * 150.0
		var pos: Vector2 = f[0] + f[2] * side * off
		# 成片的樹林與空地交錯；離賽道越遠越密
		if not palm and clump.get_noise_2dv(pos) < lerpf(0.05, -0.35, clampf((off - min_off) / 80.0, 0.0, 1.0)):
			continue
		if not _is_free(pos, 4.5) or dist_to_track(pos, min_off + 1.0) < min_off:
			continue
		var kind: TracksideKit.Plant = TracksideKit.Plant.PALM
		if not palm:
			# 同一片樹林以同一種樹為主
			var mix_v := rng.randf() * 0.5 + clampf(clump.get_noise_2d(pos.x * 0.6 + 900.0, pos.y * 0.6) + 0.5, 0.0, 1.0) * 0.5
			kind = TracksideKit.Plant.CONIFER if mix_v < conifer * 0.9 + 0.05 * signf(conifer) else (TracksideKit.Plant.TALL if rng.randf() < 0.22 else TracksideKit.Plant.BROADLEAF)
		if not kinds.has(kind):
			kinds[kind] = [] as Array[Transform3D]
		kinds[kind].append(_plant(pos, rng.randf_range(1.0, 1.75)))
		placed += 1
	for kind: TracksideKit.Plant in kinds:
		var spots: Array[Transform3D] = kinds[kind]
		if palm:
			_multimesh_chunks("Palms", TracksideKit.tree_mesh(kind, bark, leaves, def.env_seed + kind), spots, [], true)
			continue
		for v in TREE_VARIANTS:
			var share: Array[Transform3D] = []
			for i in range(v, spots.size(), TREE_VARIANTS):
				share.append(spots[i])
			var shape_seed := def.env_seed + kind + v * 100
			_multimesh_chunks("Trees%d_%d" % [kind, v], TracksideKit.tree_mesh(kind, bark, leaves, shape_seed), share, [], false, TREE_CHUNK, 0.0, TREE_LOD)
			var far := TracksideKit.tree_far_mesh(kind, core, leaves, shape_seed)
			_multimesh_chunks("TreesFar%d_%d" % [kind, v], far, share, [], false, TREE_CHUNK, TREE_LOD, 0.0)
			_multimesh_chunks("TreesShadow%d_%d" % [kind, v], far, share, [], true, TREE_CHUNK, 0.0, TREE_LOD, true)
	# 護牆外的灌木
	var shrubs: Array[Transform3D] = []
	for k in int(geo.length / (18.0 if palm else 6.0)):
		var f: Array = _frame2(rng.randf() * geo.length)
		var pos: Vector2 = f[0] + f[2] * (-1.0 if rng.randf() < 0.5 else 1.0) * (geo.wall_offset + rng.randf_range(2.5, 30.0))
		if _is_free(pos, 1.0) and dist_to_track(pos, geo.wall_offset + 3.0) > geo.wall_offset + 2.0:
			shrubs.append(_plant(pos, rng.randf_range(0.7, 1.7)))
	_multimesh_chunks("Shrubs", TracksideKit.tree_mesh(TracksideKit.Plant.SHRUB, bark, leaves, 5), shrubs, [], false, TREE_CHUNK, 0.0, 260.0)


func _plant(pos: Vector2, s: float) -> Transform3D:
	var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s))
	return Transform3D(b, Vector3(pos.x, ground_height(pos) - 0.1, pos.y))


## 地平線上的低矮山丘（沙漠是沙丘），把平坦的遠方遮掉。
func _build_hills() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = def.env_seed + 11
	noise.frequency = 1.0 / 900.0
	var c := _bounds.get_center()
	var r0 := _bounds.size.length() * 0.5 + TERRAIN_MARGIN + 250.0
	var height := 60.0 if def.style == TrackDefinition.Style.DESERT else 150.0
	var segs := 160
	var rings := 9
	var width := 1500.0
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in rings:
		var t := float(j) / (rings - 1)
		for i in segs:
			var a := TAU * i / segs
			var p := c + Vector2(cos(a), sin(a)) * (r0 + width * t)
			var n := maxf(0.0, noise.get_noise_2dv(p) + 0.42)
			verts.append(Vector3(p.x, _mean_h - 2.0 + sin(PI * t * 0.75) * n * height, p.y))
			if j < rings - 1:
				var k := j * segs + i
				var k1 := j * segs + (i + 1) % segs
				idx.append_array([k, k + segs, k1, k1, k + segs, k1 + segs])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in verts:
		st.add_vertex(v)
	for k in range(0, idx.size(), 3):
		# 以順時針（從上往下看）為正面
		var a := verts[idx[k]]
		var up := (verts[idx[k + 1]] - a).cross(verts[idx[k + 2]] - a).y
		st.add_index(idx[k])
		st.add_index(idx[k + 2] if up > 0.0 else idx[k + 1])
		st.add_index(idx[k + 1] if up > 0.0 else idx[k + 2])
	st.generate_normals()
	_add_mesh("Hills", st.commit(), load(GROUND_MATS[def.style])).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_city() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = TracksideKit.facade_material(def.night)
	var tall := def.night  # 夜賽城市（新加坡 / 拉斯維加斯 / 吉達）大樓較高
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	# 外牆色：米白、砂岩、灰、磚紅、淡黃
	var walls := [Color(0.72, 0.69, 0.62), Color(0.62, 0.5, 0.38), Color(0.5, 0.52, 0.54), Color(0.45, 0.24, 0.18), Color(0.74, 0.62, 0.4)]
	var base_off := geo.wall_offset + 4.0
	var o := 0.0
	while o < geo.length:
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
				if not _is_free(pos, maxf(w, d) * 0.5) or dist_to_track(pos, clearance + 2.0) < clearance:
					continue
				var z := Vector3(f[2].x, 0, f[2].y)
				var x := Vector3.UP.cross(z).normalized()
				# 建築底部埋到坡地最低處以下
				var base := _footing(pos, maxf(w, d) * 0.5) - 1.0
				var hh := h + 1.0
				var b := Basis(x * w, Vector3.UP * hh, z * d)
				xforms.append(Transform3D(b, Vector3(pos.x, base + hh * 0.5, pos.y)))
				var tone: Color = walls[rng.randi() % walls.size()]
				colors.append(tone * rng.randf_range(0.8, 1.1))
		o += rng.randf_range(24.0, 34.0)
	_multimesh_chunks("Buildings", box, xforms, colors, true)


func _build_lights() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # 平面著色：方塊邊緣不要被平滑成圓弧
	TracksideKit.prism(st, Vector3.ZERO, 0.15, 0.12, 10.0, 6, Color(0.35, 0.35, 0.38))
	TracksideKit.box(st, Vector3(0, 10.0, 1.2), Vector3(0.2, 0.2, 2.6), Color(0.35, 0.35, 0.38))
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
	var off := geo.wall_offset + 1.0
	var o := 0.0
	var side := 1.0
	while o < geo.length:
		var f: Array = _frame2(o)
		var pos: Vector2 = f[0] + f[2] * side * off
		if dist_to_track(pos, off + 2.0) >= off - 0.5:
			var z := Vector3(-f[2].x, 0, -f[2].y) * side  # 燈臂朝賽道
			var x := Vector3.UP.cross(z).normalized()
			var b := Basis(x, Vector3.UP, z)
			var p3 := Vector3(pos.x, ground_height(pos) - 0.2, pos.y)
			poles.append(Transform3D(b, p3))
			heads.append(Transform3D(b, p3 + b * Vector3(0, 9.85, 2.4)))
			_add_floodlight(p3 + b * Vector3(0, 9.6, 2.5), Vector3(f[0].x, f[3], f[0].y))
		o += 30.0
		side = -side
	_multimesh_chunks("LightPoles", pole, poles, [], false)
	_multimesh_chunks("LightHeads", head, heads, [], false)


## 照向路面中央的聚光燈（不投影）；燈桿離路面越遠就越亮、照得越遠，常設賽道才不會比街道賽暗。
## 遠處淡出，畫面上同時只有附近十幾盞在算。
func _add_floodlight(from: Vector3, target: Vector3) -> void:
	var l := SpotLight3D.new()
	l.light_color = Color(0.96, 0.97, 1.0)
	var reach := from.distance_to(target)
	l.light_energy = 22.0 * pow(maxf(reach / 11.0, 1.0), 1.2)
	l.light_specular = 0.45
	l.spot_range = maxf(34.0, reach * 2.6)
	l.spot_angle = 68.0
	l.spot_angle_attenuation = 0.7
	l.spot_attenuation = 1.1
	l.distance_fade_enabled = true
	l.distance_fade_begin = 220.0
	l.distance_fade_length = 60.0
	l.add_to_group(FLOODLIGHT_GROUP)
	add_child(l)
	l.look_at_from_position(from, target, Vector3.UP)


# ---------------------------------------------------------------- 網格工具

func _multimesh_chunks(prefix: String, mesh: Mesh, xforms: Array[Transform3D], colors: Array[Color], shadows: bool, chunk := CHUNK, range_begin := 0.0, range_end := 0.0, shadow_only := false) -> void:
	var buckets := {}
	for i in xforms.size():
		var o := xforms[i].origin
		var key := Vector2i(floori(o.x / chunk), floori(o.z / chunk))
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
		mmi.visibility_range_begin = range_begin
		mmi.visibility_range_end = range_end
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if shadow_only:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		add_child(mmi)
