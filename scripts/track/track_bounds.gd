@tool
class_name TrackBounds
extends RefCounted
## 賽道的合法範圍：中心線兩側到護牆為止，所有路段的聯集。護牆網格與每台車的 BoundsGuard 共用這份定義，
## 所以「牆在哪裡」和「哪裡算出界」一定一致。
##
## 立體交叉（鈴鹿）：上層與下層的平面範圍重疊，但高度差很多 → 互不相通，各自有完整的兩側護牆。
## 上層是高架，沒有緩衝區以外的地面，護牆收到緩衝區邊緣。

const STEP := 3.0            ## 中心線取樣間距（公尺）
const CELL := 30.0
## 兩段路面平面上重疊、且高度差超過此值才算立體交叉
const LEVEL_GAP := 4.0
## 交叉點前後：高架護欄維持收窄的距離、再放寬回一般護牆的距離、兩層視為互不相通的距離
const BRIDGE_HALF := 50.0
const BRIDGE_TAPER := 90.0
const LEVEL_HALF := 180.0

enum Level { GROUND, UNDER, BRIDGE }

var _geo: TrackGeometry
var _pts := PackedVector3Array()
var _off := PackedFloat32Array()
var _level := PackedByteArray()
var _step := STEP
var _grid := {}              ## Vector2i -> PackedInt32Array（取樣點編號）
var _max_off := 0.0


func _init(geometry: TrackGeometry) -> void:
	_geo = geometry
	var n := maxi(8, int(geometry.length / STEP))
	_step = geometry.length / n
	_pts.resize(n)
	_off.resize(n)
	_off.fill(geometry.wall_offset)
	_level.resize(n)
	_max_off = geometry.wall_offset
	for i in n:
		var p := geometry.transform_at_progress(i * _step).origin
		_pts[i] = p
		var key := _cell(Vector2(p.x, p.z))
		if not _grid.has(key):
			_grid[key] = PackedInt32Array()
		_grid[key].append(i)
	_find_crossings()


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _index(progress: float) -> int:
	return posmod(roundi(progress / _step), _pts.size())


## 兩個取樣點沿賽道的距離（公尺）。
func _along(i: int, j: int) -> float:
	var d := absi(i - j)
	return mini(d, _pts.size() - d) * _step


func _find_crossings() -> void:
	var n := _pts.size()
	var reach := _geo.road_half_width * 2.0
	for i in n:
		var p := Vector2(_pts[i].x, _pts[i].z)
		var best := reach
		var other := -1
		var c := _cell(p)
		for x in range(-1, 2):
			for y in range(-1, 2):
				for j: int in _grid.get(c + Vector2i(x, y), PackedInt32Array()):
					var d := p.distance_to(Vector2(_pts[j].x, _pts[j].z))
					if d < best and _pts[i].y - _pts[j].y > LEVEL_GAP and _along(i, j) > LEVEL_HALF:
						best = d
						other = j
		if other >= 0:
			_mark_crossing(i, other)


func _mark_crossing(upper: int, lower: int) -> void:
	var n := _pts.size()
	var narrow := _geo.road_half_width + _geo.runoff_width
	for k in range(-int(LEVEL_HALF / _step), int(LEVEL_HALF / _step) + 1):
		var i := posmod(upper + k, n)
		_level[i] = Level.BRIDGE
		_level[posmod(lower + k, n)] = Level.UNDER
		var t := smoothstep(BRIDGE_HALF, BRIDGE_HALF + BRIDGE_TAPER, absf(k * _step))
		_off[i] = minf(_off[i], lerpf(narrow, _geo.wall_offset, t))


## 進度 progress 處，中心線到護牆內側的距離。
func wall_offset_at(progress: float) -> float:
	var x := fposmod(progress / _step, _pts.size())
	var i := int(x)
	return lerpf(_off[i % _off.size()], _off[(i + 1) % _off.size()], x - i)


## 是否在高架段（護牆收窄的範圍）。
func on_bridge(progress: float) -> bool:
	var i := _index(progress)
	return _level[i] == Level.BRIDGE and _off[i] < _geo.wall_offset - 0.5


## 是否在立體交叉的下層。
func under_bridge(progress: float) -> bool:
	return _level[_index(progress)] == Level.UNDER


## 俯視位置 p 超出合法範圍多少公尺（<= 0 = 在範圍內）。progress 是車子 / 護牆所屬的路段，
## 用來分辨立體交叉的上下層。超出很多時傳回的是到最近取樣點附近的估計值。
func overshoot(p: Vector2, progress: float) -> float:
	return _nearest(p, _index(progress)).x


## 護牆斷面 p（屬於 progress 處）是否該放：沒有落在別段賽道的範圍內。
func is_boundary(p: Vector2, progress: float) -> bool:
	var i := _index(progress)
	# 護牆收窄的漸變段不和自己比：斜著的牆離前後取樣點會比該點的寬度略近
	var skip := BRIDGE_TAPER if _off[i] < _geo.wall_offset or _level[i] == Level.BRIDGE else 0.0
	return _nearest(p, i, skip).x >= -0.2


## 從 p 回到賽道最近的方向（俯視單位向量）。
func inward(p: Vector2, progress: float) -> Vector2:
	var j := int(_nearest(p, _index(progress)).y)
	return (Vector2(_pts[j].x, _pts[j].z) - p).normalized()


## [超出距離, 決定它的取樣點編號]。skip_along：略過沿線這個距離內的取樣點。
func _nearest(p: Vector2, ref: int, skip_along := 0.0) -> Vector2:
	var best := INF
	var best_i := ref
	var c := _cell(p)
	var r := ceili((_max_off + 2.0) / CELL)
	for x in range(-r, r + 1):
		for y in range(-r, r + 1):
			for j: int in _grid.get(c + Vector2i(x, y), PackedInt32Array()):
				if _level[ref] != Level.GROUND and _level[j] != Level.GROUND and _level[ref] != _level[j]:
					continue
				if skip_along > 0.0 and _along(ref, j) < skip_along:
					continue
				var a := _pts[j]
				var b := _pts[(j + 1) % _pts.size()]
				var q := Geometry2D.get_closest_point_to_segment(p, Vector2(a.x, a.z), Vector2(b.x, b.z))
				var d := p.distance_to(q) - _off[j]
				if d < best:
					best = d
					best_i = j
	if best == INF and skip_along == 0.0:
		best = p.distance_to(Vector2(_pts[ref].x, _pts[ref].z)) - _off[ref]
	return Vector2(best, best_i)
