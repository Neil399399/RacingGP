class_name LapTimer
extends Node
## 以賽道進度（Curve3D 最近點）計算單圈與 S1/S2/S3 分段。
## 在物理步內累加時間，跟畫面幀率無關。

signal timing_started
## 本圈因為四輪都離開賽道而作廢（每圈最多一次）
signal track_limits_exceeded
signal sector_completed(index: int, time: float, is_best: bool)
signal lap_completed(lap_time: float, is_best: bool, valid: bool)
## 打破存檔紀錄（本車款 / 輪胎 / 驅動組合）；is_track_record = 也是整條賽道最快
signal record_broken(lap_time: float, previous: float, is_track_record: bool)

enum State { WAITING, RUNNING }

var track: Track
var car: CarController

var state := State.WAITING
var lap := 0
var lap_time := 0.0
var current_sector := 0
var lap_valid := true
var sector_times := [0.0, 0.0, 0.0]   ## 本圈
var last_sectors := [0.0, 0.0, 0.0]   ## 上一圈
var best_sectors := [INF, INF, INF]
var sector_is_best := [false, false, false]   ## 本圈各分段完成時是否刷新最佳
var last_lap := INF
var best_lap := INF

## 存檔紀錄（LapRecords）：record_track_id 為空就不讀寫
var record_track_id := ""
var record_combo := ""
var record_lap := INF          ## 本組合的最快圈（跨遊戲保存）
var track_record := {}         ## 整條賽道最快圈（任何組合），見 LapRecords.get_record()

## Delta：每 TRACE_STEP 公尺記錄一次本圈時間，和最佳圈比較
const TRACE_STEP := 5.0
var _trace := PackedFloat32Array()
var _best_trace := PackedFloat32Array()
## _best_trace 是存檔紀錄的軌跡；沒有的話 Delta 改和這次比賽的最快圈比
var _trace_from_record := false
var delta_to_best := NAN
## 目前賽道進度（公尺），HUD 用
var progress := 0.0

var _last_progress := -1.0
var _sector_start := 0.0


func setup(p_track: Track, p_car: CarController) -> void:
	track = p_track
	car = p_car
	_last_progress = track.geometry.progress_near(car.global_position, -1.0)


## 讀取存檔最快圈：Delta 從第一圈起就和紀錄比，紫色分段 = 破個人紀錄分段。
## 比賽中換組合時也會呼叫，所以先清掉舊組合的最快圈、最快分段與 Delta 軌跡。
func load_records(track_id: String, combo: String) -> void:
	record_track_id = track_id
	record_combo = combo
	var rec: Dictionary = LapRecords.get_record(track_id, combo)
	track_record = LapRecords.get_track_record(track_id)
	record_lap = rec.get("time", INF)
	best_lap = INF
	best_sectors = [INF, INF, INF]
	sector_is_best = [false, false, false]
	_best_trace = PackedFloat32Array()
	_trace_from_record = false
	delta_to_best = NAN
	# 起終點移動過或車子性能改過：整圈時間仍留著，分段和軌跡不能再比
	if rec.is_empty() or int(rec.get("start_revision", 0)) != _start_revision() \
			or int(rec.get("car_revision", 0)) != LapRecords.CAR_REVISION:
		return
	var secs: Array = rec.get("sectors", [])
	for i in mini(3, secs.size()):
		if float(secs[i]) > 0.0:
			best_sectors[i] = float(secs[i])
	var trace := LapRecords.get_trace(track_id, combo)
	if track and trace.size() == int(track.geometry.length / TRACE_STEP) + 1:
		_best_trace = trace
		_trace_from_record = true


func _start_revision() -> int:
	return track.def.start_revision if track and track.def else 0


func invalidate_lap() -> void:
	lap_valid = false


func _physics_process(delta: float) -> void:
	if track == null or car == null:
		return
	var p := track.geometry.progress_near(car.global_position, _last_progress)
	progress = p
	if _last_progress < 0.0:
		_last_progress = p
		return
	var L := track.geometry.length
	var crossed_line := _last_progress > L - 60.0 and p < 60.0

	if state == State.WAITING:
		if crossed_line:
			_start_lap()
		_last_progress = p
		return

	_check_track_limits()
	lap_time += delta
	_record_trace(p)
	if current_sector < TrackGeometry.SECTORS - 1:
		if _crossed(_last_progress, p, track.geometry.sector_start(current_sector + 1)):
			_finish_sector(current_sector)
	elif crossed_line:
		_finish_sector(current_sector)
		_finish_lap()
	_last_progress = p


## 四輪都壓在路面和路緣石外面，這一圈就作廢。騰空的輪子不算出界。
func _check_track_limits() -> void:
	if lap_valid and car.wheels_off_track >= 4:
		invalidate_lap()
		track_limits_exceeded.emit()


func _record_trace(p: float) -> void:
	var n := int(track.geometry.length / TRACE_STEP) + 1
	if _trace.size() != n:
		_trace.resize(n)
		_trace.fill(-1.0)
	var idx := clampi(int(p / TRACE_STEP), 0, n - 1)
	if _trace[idx] < 0.0 and p < track.geometry.length - 30.0:
		_trace[idx] = lap_time
	if _best_trace.size() == n and _best_trace[idx] >= 0.0 and p < track.geometry.length - 30.0:
		delta_to_best = lap_time - _best_trace[idx]
	else:
		delta_to_best = NAN


func _crossed(a: float, b: float, boundary: float) -> bool:
	return a < boundary and b >= boundary and b - a < 60.0


func _start_lap() -> void:
	state = State.RUNNING
	lap += 1
	lap_time = 0.0
	_sector_start = 0.0
	current_sector = 0
	lap_valid = true
	sector_times = [0.0, 0.0, 0.0]
	sector_is_best = [false, false, false]
	_trace.fill(-1.0)
	delta_to_best = NAN
	timing_started.emit()


func _finish_sector(i: int) -> void:
	var t := lap_time - _sector_start
	sector_times[i] = t
	_sector_start = lap_time
	var is_best: bool = lap_valid and t < best_sectors[i]
	sector_is_best[i] = is_best
	if is_best:
		best_sectors[i] = t
	current_sector = i + 1
	sector_completed.emit(i, t, is_best)


func _finish_lap() -> void:
	last_lap = lap_time
	last_sectors = sector_times.duplicate()
	var valid := lap_valid
	var is_best: bool = valid and lap_time < best_lap
	if is_best:
		best_lap = lap_time
		if lap_time < record_lap or not _trace_from_record:
			_best_trace = _trace.duplicate()
	lap_completed.emit(lap_time, is_best, valid)
	if valid and record_track_id != "" and lap_time < record_lap:
		var res: Dictionary = LapRecords.submit(record_track_id, record_combo, lap_time, last_sectors, _trace.duplicate(), _start_revision())
		if res.combo:
			record_lap = lap_time
			track_record = LapRecords.get_track_record(record_track_id)
			record_broken.emit(lap_time, res.previous, res.track)
	_start_lap()


## 目前分段即時時間（HUD 用）。
func current_sector_time() -> float:
	return lap_time - _sector_start


static func format_time(t: float) -> String:
	if t == INF or t <= 0.0:
		return "--:--.---"
	var m := int(t / 60.0)
	var s := fmod(t, 60.0)
	return "%d:%06.3f" % [m, s]
