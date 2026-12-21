class_name LapTimer
extends Node
## 以賽道進度（Curve3D 最近點）計算單圈與 S1/S2/S3 分段。
## 在物理步內累加時間，跟畫面幀率無關。

signal timing_started
signal sector_completed(index: int, time: float, is_best: bool)
signal lap_completed(lap_time: float, is_best: bool, valid: bool)

enum State { WAITING, RUNNING }

var track: Track
var car: Node3D

var state := State.WAITING
var lap := 0
var lap_time := 0.0
var current_sector := 0
var lap_valid := true
var sector_times := [0.0, 0.0, 0.0]   ## 本圈
var last_sectors := [0.0, 0.0, 0.0]   ## 上一圈
var best_sectors := [INF, INF, INF]
var last_lap := INF
var best_lap := INF

## Delta：每 TRACE_STEP 公尺記錄一次本圈時間，和最佳圈比較
const TRACE_STEP := 5.0
var _trace := PackedFloat32Array()
var _best_trace := PackedFloat32Array()
var delta_to_best := NAN
## 目前賽道進度（公尺），HUD 用
var progress := 0.0

var _last_progress := -1.0
var _sector_start := 0.0


func setup(p_track: Track, p_car: Node3D) -> void:
	track = p_track
	car = p_car
	_last_progress = track.get_progress(car.global_position)


func invalidate_lap() -> void:
	lap_valid = false


func _physics_process(delta: float) -> void:
	if track == null or car == null:
		return
	var p := track.get_progress_near(car.global_position, _last_progress)
	progress = p
	if _last_progress < 0.0:
		_last_progress = p
		return
	var L := track.length
	var crossed_line := _last_progress > L - 60.0 and p < 60.0

	if state == State.WAITING:
		if crossed_line:
			_start_lap()
		_last_progress = p
		return

	lap_time += delta
	_record_trace(p)
	var b1 := L / 3.0
	var b2 := L * 2.0 / 3.0
	if current_sector == 0 and _crossed(_last_progress, p, b1):
		_finish_sector(0)
	elif current_sector == 1 and _crossed(_last_progress, p, b2):
		_finish_sector(1)
	elif current_sector == 2 and crossed_line:
		_finish_sector(2)
		_finish_lap()
	_last_progress = p


func _record_trace(p: float) -> void:
	var n := int(track.length / TRACE_STEP) + 1
	if _trace.size() != n:
		_trace.resize(n)
		_trace.fill(-1.0)
	var idx := clampi(int(p / TRACE_STEP), 0, n - 1)
	if _trace[idx] < 0.0 and p < track.length - 30.0:
		_trace[idx] = lap_time
	if _best_trace.size() == n and _best_trace[idx] >= 0.0 and p < track.length - 30.0:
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
	_trace.fill(-1.0)
	delta_to_best = NAN
	timing_started.emit()


func _finish_sector(i: int) -> void:
	var t := lap_time - _sector_start
	sector_times[i] = t
	_sector_start = lap_time
	var is_best: bool = lap_valid and t < best_sectors[i]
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
		_best_trace = _trace.duplicate()
	lap_completed.emit(lap_time, is_best, valid)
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
