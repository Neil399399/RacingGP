class_name TrackGeometry
extends RefCounted
## 賽道的幾何：只需要 TrackDefinition，不用建立節點或場景就能查。場景、煞車線、環境、3D 沙盤、
## 計時、HUD、AI 與檢查都問這裡，同一件事只有一種算法。
##
## - 位置一律用「進度」（公尺，0 = 起終點線，往行駛方向遞增到 length），超出範圍會自動繞圈。
## - 左右一律是行駛方向的右側為正；座標是賽道本地座標（賽道場景放在原點，所以等於世界座標）。
## - 側傾、彎道、賽車線第一次查才計算；只要中心線的地方（例如選單）不用付這些時間。

## 有高度時，3D 曲線控制點間距（公尺）
const RESAMPLE_STEP := 4.0
## 緩衝區外緣斜坡寬度（往下接到地形）
const RUNOFF_RAMP := 3.0
## 街道賽牆就在旁邊、放不下斜坡：緩衝區平鋪到牆底下多深
const UNDER_WALL := 0.3
## 一般彎道的自動側傾：角度 = 曲率 × AUTO_BANK_PER_CURVATURE（°·m），上限 AUTO_BANK_MAX_DEG
const AUTO_BANK_MAX_DEG := 3.0
const AUTO_BANK_PER_CURVATURE := 250.0
const BANK_STEP := 2.0
## 賽車線取樣間距，以及離路邊至少多遠
const RACING_LINE_STEP := 4.0
const RACING_LINE_MARGIN := 1.8
## 賽車線的鬆弛：每一層幾輪，以及每次多走幾成（> 1 收斂較快，≥ 2 會發散）
const RACING_LINE_ROUNDS := 160
const RACING_LINE_RELAX := 1.6
## 曲率半徑小於此值（公尺）的連續路段算一個彎
const CORNER_RADIUS := 160.0
const CORNER_STEP := 5.0
## 三個分段的邊界（佔一圈的比例）；第 i 段 = SECTOR_SPLITS[i] ~ SECTOR_SPLITS[i + 1]
const SECTORS := 3
const SECTOR_SPLITS: Array[float] = [0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0]


## 一個彎：進度範圍與方向。
class Turn:
	var start: float
	var end: float
	## 1 = 右彎，-1 = 左彎
	var side: float

	func _init(p_start: float, p_end: float, p_side: float) -> void:
		start = p_start
		end = p_end
		side = p_side

	func middle() -> float:
		return (start + end) * 0.5


var definition: TrackDefinition
## 中心線（閉合）
var curve := Curve3D.new()
var length := 0.0
var start_offset := 0.0
var road_half_width := 7.0
## 路面外緣再往外的緩衝區寬度
var runoff_width := 3.0
## 中心線到護牆的距離（立體交叉的高架段較窄，見 TrackBounds）
var wall_offset := 20.0
## 緩衝區外緣有沒有斜坡接到地形
var has_ramp := true
## 路面 / 緩衝區（含斜坡）最外緣到中心線的距離
var surface_edge := 10.0
## 彎道清單，依進度排序。轉向改變就拆成新的彎（例如減速彎）。
var corners: Array[Turn]:
	get:
		if not _corners_ready:
			_corners_ready = true
			_find_corners()
		return corners

var _baked := PackedVector3Array()
var _baked_off := PackedFloat64Array()
var _corners_ready := false
## 側傾角（弧度，繞行駛方向；< 0 = 右側較低），每 BANK_STEP 公尺（曲線 offset）一個；空的 = 沒有側傾
var _bank := PackedFloat32Array()
var _bank_ready := false
## 沿曲線 offset 等距：Vector2(橫向位置, 胎膠濃度 0~1)
var _racing_line := PackedVector2Array()


func _init(def: TrackDefinition) -> void:
	definition = def
	start_offset = def.start_offset
	road_half_width = def.road_width * 0.5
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
	var runoff_edge := road_half_width + runoff_width
	has_ramp = wall_offset - runoff_edge >= RUNOFF_RAMP
	surface_edge = runoff_edge + RUNOFF_RAMP if has_ramp else wall_offset + UNDER_WALL
	_build_curve()


# ---------------------------------------------------------------- 位置與方向

## 中心線上的點。
func position_at(progress: float) -> Vector3:
	return curve.sample_baked(fposmod(progress + start_offset, length), true)


## 進度處的 Transform（-Z 為行駛方向，X / Y 隨坡度與側傾傾斜）。
func transform_at_progress(progress: float, lateral := 0.0, height := 0.0) -> Transform3D:
	var f := frame_at(progress, 2.0)
	return Transform3D(Basis(f[2], f[3], -f[1]), f[0] + f[2] * lateral + f[3] * height)


## 進度處的 [位置, 前方, 右方, 上方]；右 / 上方含坡度與側傾。前方 = 往前 chord 公尺那一點的方向。
func frame_at(progress: float, chord := 1.0) -> Array:
	var p := position_at(progress)
	var fwd := (position_at(progress + chord) - p).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	var phi := bank_at(progress)
	if phi != 0.0:
		right = right * cos(phi) + up * sin(phi)
		up = right.cross(fwd)
	return [p, fwd, right, up]


## 側傾角（弧度，< 0 = 右側較低）。
func bank_at(progress: float) -> float:
	if not _bank_ready:
		_bank_ready = true
		_build_bank()
	var n := _bank.size()
	if n == 0:
		return 0.0
	var x := fposmod(progress + start_offset, length) / BANK_STEP
	var i := int(x)
	return lerpf(_bank[i % n], _bank[(i + 1) % n], x - i)


## 俯視的行駛方向（單位向量 x, z）：往前 chord 公尺那一點的方向。
func heading_at(progress: float, chord := 2.0) -> Vector2:
	var d := position_at(progress + chord) - position_at(progress)
	return Vector2(d.x, d.z).normalized()


## 俯視曲率（1 / 半徑，> 0 = 右彎）：前後各 reach 公尺兩處的方向差。
## reach 是平滑程度：小 = 貼近每個小轉折，大 = 看整個彎的走勢。
func curvature_at(progress: float, reach: float, chord := 2.0) -> float:
	return heading_at(progress - reach, chord).angle_to(heading_at(progress + reach, chord)) / (reach * 2.0)


## 俯視中心線（x, z），從起終點線開始每 step 公尺一點。
func centerline_2d(step := 10.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in centerline_3d(step):
		out.append(Vector2(p.x, p.z))
	return out


## 中心線（x, 高度, z），從起終點線開始每 step 公尺一點。
func centerline_3d(step := 10.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	var o := 0.0
	while o < length:
		out.append(position_at(o))
		o += step
	return out


## 沿中心線每 step 公尺取樣：[3D 點, 水平右方向 (x, z), 側傾造成的橫向坡度（每公尺水平距離的高度變化）]。
func centerline_banked(step := 10.0) -> Array:
	var pts := PackedVector3Array()
	var rights := PackedVector2Array()
	var slopes := PackedFloat32Array()
	var o := 0.0
	while o < length:
		var f := frame_at(o)
		var r: Vector3 = f[2]
		var flat := Vector2(r.x, r.z)
		pts.append(f[0])
		rights.append(flat.normalized())
		slopes.append(r.y / maxf(flat.length(), 0.01))
		o += step
	return [pts, rights, slopes]


# ---------------------------------------------------------------- 最近的進度

## 離 pos 最近的進度。last = 上一次的進度，只在它前後 window 公尺內找：交叉賽道（鈴鹿）或兩段賽道
## 很接近（巴庫）時不會跳到另一段。只有不知道上一次在哪裡（last < 0）時才找整條賽道，
## 這時可能落在隔壁路段。附近 60 公尺內都沒有賽道（被傳送到很遠的地方）時也退回找整條。
func progress_near(pos: Vector3, last: float, window := 80.0) -> float:
	var n := _baked.size()
	if n == 0 or last < 0.0:
		return _progress_anywhere(pos)
	var center := _baked_off.bsearch(fposmod(last + start_offset, length))
	var half := int(window)
	var best := INF
	var best_i := center
	for k in range(-half, half + 1):
		var i := posmod(center + k, n)
		var d := _baked[i].distance_squared_to(pos)
		if d < best:
			best = d
			best_i = i
	if best > 60.0 * 60.0:
		return _progress_anywhere(pos)
	# 在最近點前後的線段上投影，得到連續的進度
	var a := _baked[best_i]
	var j := (best_i + 1) % n
	var seg := _baked[j] - a
	var t := clampf((pos - a).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
	var off := _baked_off[best_i] + t * seg.length()
	return fposmod(off - start_offset, length)


func _progress_anywhere(pos: Vector3) -> float:
	return fposmod(curve.get_closest_offset(pos) - start_offset, length)


# ---------------------------------------------------------------- 彎道與分段

## 目前所在或前方 look_ahead 公尺內的彎道編號（1 起算），沒有則回傳 0。
func corner_at(progress: float, look_ahead := 60.0) -> int:
	for i in corners.size():
		if progress >= corners[i].start - look_ahead and progress <= corners[i].end:
			return i + 1
	return 0


## 第 i 段（0 起算）開始的進度；i = SECTORS 是整圈的終點。
func sector_start(i: int) -> float:
	return length * SECTOR_SPLITS[i]


## 進度在第幾段（0 起算）。
func sector_at(progress: float) -> int:
	for i in range(SECTORS - 1, 0, -1):
		if progress >= sector_start(i):
			return i
	return 0


## 進度在第 i 段裡走了多少（0~1）。
func sector_fraction(i: int, progress: float) -> float:
	return clampf(inverse_lerp(sector_start(i), sector_start(i + 1), progress), 0.0, 1.0)


## 超車模式的 (偵測點, 啟動點)：啟動點是最後一段直線模式區段的起點，偵測點在它前面那個彎的中間。
## 沒有直線區段的賽道，啟動點用最後一彎的出口。真實位置各站不同，也沒有完整的公開資料，所以一律這樣推算。
func overtake_lines(straight_zones: PackedVector2Array) -> Vector2:
	if corners.is_empty():
		return Vector2(length - 100.0, length - 50.0)
	var activation := 0.0
	for z in straight_zones:
		activation = maxf(activation, z.x)
	if straight_zones.is_empty():
		activation = corners[-1].end
	var before := corners[0]
	for c in corners:
		if c.middle() < activation:
			before = c
	return Vector2(before.middle(), activation)


func _find_corners() -> void:
	var threshold := 1.0 / CORNER_RADIUS
	var in_corner := false
	var start := 0.0
	var sign_cur := 0.0
	var o := 0.0
	while o < length:
		var rate := curvature_at(o, 10.0)
		var on := absf(rate) > threshold
		if on and in_corner and signf(rate) != sign_cur and o - start > 30.0:
			corners.append(_corner(start, o))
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
				if not corners.is_empty() and start - corners[-1].end < 25.0 and corners[-1].side == sign_cur:
					corners[-1] = _corner(corners[-1].start, o)
				else:
					corners.append(_corner(start, o))
		o += CORNER_STEP
	if in_corner:
		corners.append(_corner(start, length))


## 彎的方向看整個彎總共往哪邊轉，不是只看中點：彎中央剛好較直或有小反折時，中點會判反。
func _corner(start: float, end: float) -> Turn:
	var turned := 0.0
	var o := start
	while o < end:
		turned += curvature_at(o, 10.0)
		o += CORNER_STEP
	return Turn.new(start, end, -1.0 if turned < 0.0 else 1.0)


# ---------------------------------------------------------------- 賽車線（畫胎痕、煞車參考線、AI 車手走線）

## 進度處的賽車線：Vector2(橫向位置, 胎膠濃度)。
func racing_line_at(progress: float) -> Vector2:
	if _racing_line.is_empty():
		_build_racing_line()
	var n := _racing_line.size()
	var x := fposmod((progress + start_offset) / length, 1.0) * n
	var i := int(x)
	return _racing_line[i % n].lerp(_racing_line[(i + 1) % n], x - i)


## 俯視路線上第 i 點的曲率（1 / 半徑，> 0 = 右彎）：前後各 reach 個點的方向差 / 弧長。pts 是閉合的。
static func path_curvature(pts: PackedVector2Array, i: int, reach: int) -> float:
	var n := pts.size()
	var a := pts[i] - pts[posmod(i - reach, n)]
	var b := pts[(i + reach) % n] - pts[i]
	return a.angle_to(b) / maxf((a.length() + b.length()) * 0.5, 0.1)


## 在路寬內找彎曲最少的線（外側入彎、切彎心、外側出彎）：由粗到細鬆弛，讓每點靠近前後四點的平滑內插。
## 最細一層要夠密（RACING_LINE_STEP），線才會拉直中心線本身的小轉折，而不是跟著它扭。
## 胎膠濃度：直線上淡，煞車區與彎中濃。
func _build_racing_line() -> void:
	var limit := maxf(road_half_width - RACING_LINE_MARGIN, 0.0)
	var lat := PackedFloat32Array()
	for level: float in [8.0, 4.0, 2.0, 1.0]:
		var n := maxi(12, int(length / (RACING_LINE_STEP * level)))
		var center := PackedVector2Array()
		var right := PackedVector2Array()
		var x := PackedFloat32Array()
		var pts := PackedVector2Array()
		for i in n:
			var f := frame_at(length * i / n - start_offset)
			var r := Vector2(f[2].x, f[2].z).normalized()
			center.append(Vector2(f[0].x, f[0].z))
			right.append(r)
			var v := 0.0
			if not lat.is_empty():
				var t := float(i) * lat.size() / n
				v = lerpf(lat[int(t) % lat.size()], lat[(int(t) + 1) % lat.size()], t - int(t))
			x.append(v)
			pts.append(center[i] + r * v)
		for _iter in RACING_LINE_ROUNDS:
			for i in n:
				var q := ((pts[i - 1] + pts[(i + 1) % n]) * 4.0 - pts[i - 2] - pts[(i + 2) % n]) / 6.0
				x[i] = clampf(x[i] + (q - pts[i]).dot(right[i]) * RACING_LINE_RELAX, -limit, limit)
				pts[i] = center[i] + right[i] * x[i]
		lat = x
	var count := lat.size()
	var rubber := PackedFloat32Array()
	rubber.resize(count)
	rubber.fill(0.45)
	for c in corners:
		var o := c.start - 90.0
		while o < c.end + 40.0:
			var k := 1.0 if o < c.end else 1.0 - (o - c.end) / 40.0
			k *= clampf((o - c.start + 90.0) / 40.0, 0.0, 1.0)
			var i := posmod(int((o + start_offset) / length * count), count)
			rubber[i] = maxf(rubber[i], lerpf(0.45, 1.0, k))
			o += RACING_LINE_STEP * 0.5
	rubber = smooth_loop(rubber, 3.0)
	for i in count:
		_racing_line.append(Vector2(lat[i], rubber[i]))


# ---------------------------------------------------------------- 曲線與側傾

## 中心線點以 Catmull-Rom 平滑成閉合曲線；有高度剖面時再換成 3D 曲線。
func _build_curve() -> void:
	var points := definition.points
	var n := points.size()
	if n < 3:
		return
	for i in n + 1:  # 多加一個點與起點重合 → 閉合
		var p := points[i % n]
		var prev := points[(i - 1 + n) % n]
		var next := points[(i + 1) % n]
		var tangent := (next - prev).normalized()
		var len_in := p.distance_to(prev) / 3.0
		var len_out := p.distance_to(next) / 3.0
		curve.add_point(
			Vector3(p.x, 0.0, p.y),
			Vector3(-tangent.x, 0.0, -tangent.y) * len_in,
			Vector3(tangent.x, 0.0, tangent.y) * len_out)
	curve.bake_interval = 1.0
	if not definition.elevation.is_empty():
		_apply_elevation()
	length = curve.get_baked_length()
	_baked = curve.get_baked_points()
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
func _apply_elevation() -> void:
	var flat_len := curve.get_baked_length()
	var m := maxi(16, int(flat_len / RESAMPLE_STEP))
	var pts := PackedVector3Array()
	pts.resize(m)
	for k in m:
		var off := flat_len * k / m
		var p := curve.sample_baked(off, true)
		p.y = definition.height_at_fraction(float(k) / m)
		pts[k] = p
	curve.clear_points()
	for k in m + 1:
		var p := pts[k % m]
		var prev := pts[(k - 1 + m) % m]
		var next := pts[(k + 1) % m]
		var t := (next - prev) / 6.0  # Catmull-Rom：(next - prev) / 2 再除以 3（Bezier 控制柄）
		curve.add_point(p, -t, t)


## 依曲率算每個彎的自動側傾，再和 TrackDefinition.banking 指定的真實傾斜彎取大者。
func _build_bank() -> void:
	var n := int(length / BANK_STEP)
	if n < 8:
		return
	var curv := PackedFloat32Array()
	curv.resize(n)
	for i in n:
		curv[i] = curvature_at(i * BANK_STEP - start_offset, 8.0, 1.0)
	curv = smooth_loop(curv, 8.0)
	# 街道賽是一般市區道路，不加自動側傾
	var max_auto := 0.0 if definition.style == TrackDefinition.Style.CITY else AUTO_BANK_MAX_DEG
	var deg := PackedFloat32Array()
	deg.resize(n)
	var any := false
	for i in n:
		var auto := minf(absf(curv[i]) * AUTO_BANK_PER_CURVATURE, max_auto)
		var real := definition.bank_deg_at_fraction(float(i) / n)
		# 朝彎內：右彎右側較低 → 繞前進方向的角度為負
		deg[i] = -signf(curv[i]) * maxf(auto, real)
		any = any or deg[i] != 0.0
	if not any:
		return
	deg = smooth_loop(deg, 6.0)
	_bank.resize(n)
	for i in n:
		_bank[i] = deg_to_rad(deg[i])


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
