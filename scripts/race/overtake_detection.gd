class_name OvertakeDetection
extends RefCounted
## 超車模式的判定：過偵測點時，落後前一台車 MAX_GAP 秒以內就取得，過啟動點後可以用，
## 沒用完的到下一次過偵測點就失效。由 RaceDirector 每個物理步對每台車呼叫 update()。
## 前一台車是賽道上在前面的那台，不管差幾圈。起跑後第一圈不開放。

const MAX_GAP := 1.0

## 偵測點、啟動點的進度（公尺）
var detection := 0.0
var activation := 0.0

var _length := 1.0
var _last_time := -INF
var _last_entry: RaceEntry


func _init(geometry: TrackGeometry, straight_zones: PackedVector2Array) -> void:
	var lines := geometry.overtake_lines(straight_zones)
	detection = lines.x
	activation = lines.y
	_length = geometry.length


## last：上一步的總里程；time：現在的比賽時間。
func update(e: RaceEntry, last: float, time: float) -> void:
	if _crossed(e, last, detection):
		# 換算成剛好過線的時間
		var at := time - fposmod(e.distance - detection, _length) / maxf(e.speed, 5.0)
		var close := _last_entry != null and _last_entry != e and at - _last_time <= MAX_GAP
		_last_time = at
		_last_entry = e
		e.car.overtake.revoke()
		if close and e.distance > 0.0 and not e.finished:
			e.car.overtake.grant()
	if _crossed(e, last, activation):
		e.car.overtake.enable()


## 這一步有沒有往前通過 point；一步跳超過 50 公尺是被重置，不算。
func _crossed(e: RaceEntry, last: float, point: float) -> bool:
	var step := e.distance - last
	return step > 0.0 and step < 50.0 and floorf((e.distance - point) / _length) > floorf((last - point) / _length)
