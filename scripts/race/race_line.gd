class_name RaceLine
extends RefCounted
## AI 車手用的賽道資料：賽車線位置、每點的安全速度，以及「某個位置在賽道的哪裡」。
## 由 Track 的中心線與賽車線（Track.racing_line_at）取樣一次，所有 AI 車共用。

const STEP := 4.0

var length := 0.0
var step := STEP
var count := 0
## 最遠可以開到離中心線多遠（車身中心）
var limit := 4.0
var center := PackedVector3Array()
var right := PackedVector3Array()
## 賽車線的橫向位置（> 0 = 行駛方向的右側）
var lateral := PackedFloat32Array()
## 中心線曲率，帶正負號（> 0 = 右彎）
var turn := PackedFloat32Array()

var _curv_line := PackedFloat32Array()
var _curv_center := PackedFloat32Array()
var _downhill := PackedFloat32Array()
var _bank := PackedFloat32Array()


## 一台車在每個取樣點的安全速度（m/s），輪胎狀態最差 / 最佳兩組。
class Profile:
	var line_low: PackedFloat32Array
	var line_high: PackedFloat32Array
	var center_low: PackedFloat32Array
	var center_high: PackedFloat32Array


func _init(track: Track) -> void:
	length = track.length
	count = maxi(12, int(length / STEP))
	step = length / count
	limit = maxf(track.road_half_width - 1.1, 1.0)
	for arr: PackedFloat32Array in [_curv_line, _curv_center, _downhill, _bank, turn]:
		arr.resize(count)
	var lat := PackedFloat32Array()
	for i in count:
		var f := track.transform_at_progress(i * step)
		center.append(f.origin)
		right.append(f.basis.x)
		_bank[i] = sin(absf(track.bank_at(i * step + track.start_offset)))
		lat.append(track.racing_line_at(i * step).x)
	lateral = Track.smooth_loop(lat, 2.0)
	var line := PackedVector2Array()
	var mid := PackedVector2Array()
	for i in count:
		var p := center[i] + right[i] * lateral[i]
		line.append(Vector2(p.x, p.z))
		mid.append(Vector2(center[i].x, center[i].z))
		_downhill[i] = (center[i].y - center[(i + 1) % count].y) / step
	for i in count:
		_curv_line[i] = absf(_curvature(line, i))
		turn[i] = _curvature(mid, i)
		_curv_center[i] = absf(turn[i])


## 前後各兩個取樣點的方向差 / 弧長。
func _curvature(pts: PackedVector2Array, i: int) -> float:
	var a := pts[i] - pts[posmod(i - 2, count)]
	var b := pts[(i + 2) % count] - pts[i]
	return a.angle_to(b) / maxf((a.length() + b.length()) * 0.5, 0.1)


func make_profile(setup: CarSetup, tyre_grip_coef: float) -> Profile:
	var mu := SpeedLine.base_mu(setup, tyre_grip_coef)
	var p := Profile.new()
	p.line_low = SpeedLine.solve(_curv_line, _downhill, _bank, step, setup, mu * SpeedLine.GRIP_LOW)
	p.line_high = SpeedLine.solve(_curv_line, _downhill, _bank, step, setup, mu)
	p.center_low = SpeedLine.solve(_curv_center, _downhill, _bank, step, setup, mu * SpeedLine.GRIP_LOW)
	p.center_high = SpeedLine.solve(_curv_center, _downhill, _bank, step, setup, mu)
	return p


## 進度 progress 處的安全速度；off_line = 0 走賽車線，1 = 走在別的車道（彎道較緊、較慢）。
func safe_speed(profile: Profile, progress: float, grip_blend: float, off_line: float) -> float:
	var i := posmod(int(progress / step), count)
	var v := lerpf(profile.line_low[i], profile.line_high[i], grip_blend)
	if off_line > 0.0:
		v = lerpf(v, minf(v, lerpf(profile.center_low[i], profile.center_high[i], grip_blend)), off_line)
	return v


func lateral_at(progress: float) -> float:
	var x := fposmod(progress, length) / step
	var i := int(x) % count
	return lerpf(lateral[i], lateral[(i + 1) % count], x - int(x))


## 路面上的點（進度、橫向位置）。
func point_at(progress: float, lat: float) -> Vector3:
	var x := fposmod(progress, length) / step
	var i := int(x) % count
	var j := (i + 1) % count
	var t := x - int(x)
	return center[i].lerp(center[j], t) + right[i].lerp(right[j], t) * lat


## 位置 → Vector2(進度, 橫向位置)。只在上次進度 last 附近找（8 字形賽道不會跳到另一段）；
## last < 0 或附近找不到時搜尋整條賽道。
func locate(pos: Vector3, last: float) -> Vector2:
	var best := INF
	var best_i := 0
	if last >= 0.0:
		var c := int(last / step)
		for k in range(c - 5, c + 7):
			var i := posmod(k, count)
			var d := center[i].distance_squared_to(pos)
			if d < best:
				best = d
				best_i = i
	if best > 45.0 * 45.0:
		for i in count:
			var d := center[i].distance_squared_to(pos)
			if d < best:
				best = d
				best_i = i
	# 投影到最近點前後兩段中較近的那一段
	var fwd := center[(best_i + 1) % count] - center[best_i]
	if (pos - center[best_i]).dot(fwd) < 0.0:
		best_i = posmod(best_i - 1, count)
	var j := (best_i + 1) % count
	var seg := center[j] - center[best_i]
	var t := clampf((pos - center[best_i]).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
	var on := center[best_i] + seg * t
	var r := right[best_i].lerp(right[j], t).normalized()
	return Vector2(fposmod((best_i + t) * step, length), (pos - on).dot(r))


## 兩個進度的差（公尺），以最短方向計算：> 0 表示 a 在 b 前方。
func gap(a: float, b: float) -> float:
	return wrapf(a - b, -length * 0.5, length * 0.5)
