extends Node
## 比賽中按 X 換驅動方式：換的那一圈不計，之後的圈存進新組合，HUD 的 PB / 分段 / Delta 也跟著換。
## 不開車，直接把車沿著賽道中線移動來跑圈。
## 用法：godot --headless --fixed-fps 120 res://tests/drivetrain_records_check.tscn

const SAVE := "user://drivetrain_records_check.cfg"

var _failed := 0
var _race: Race
var _timer: LapTimer
var _track_id := ""
var _rwd := ""
var _awd := ""
var _p := 0.0


func _ready() -> void:
	LapRecords.save_path = SAVE
	LapRecords.clear()
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	GameState.race_settings = RaceSettings.practice()
	GameState.drivetrain = CarSetup.Drivetrain.RWD
	_race = load("res://scenes/race.tscn").instantiate()
	add_child(_race)
	_timer = _race.timer
	_track_id = _race.track.def.id
	var car_id := GameState.get_selected_car().id
	var tyre_id := GameState.get_selected_tyre().id
	_rwd = LapRecords.combo_key(car_id, tyre_id, CarSetup.Drivetrain.RWD)
	_awd = LapRecords.combo_key(car_id, tyre_id, CarSetup.Drivetrain.AWD)
	await _run()
	LapRecords.clear()
	DirAccess.remove_absolute(SAVE)
	print("DRIVETRAIN RECORDS CHECK ", "PASS" if _failed == 0 else "FAIL (%d)" % _failed)
	get_tree().quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _run() -> void:
	# 後驅跑一圈當基準
	_p = _race.track.geometry.length - 30.0
	await _drive_to(0.05, 4.0)
	await _drive_to(0.05, 4.0, true)
	var rwd_time := _saved(_rwd)
	_check(rwd_time < INF and _saved(_awd) == INF, "RWD lap saved as RWD")

	# 後驅 → 四驅，四驅還沒有紀錄
	await _drive_to(0.5, 4.8)
	_check(_timer.delta_to_best < 0.0, "RWD lap compared with the RWD record")
	await _press_x()
	_check(_race.car.setup.drivetrain == CarSetup.Drivetrain.AWD, "X switches to AWD")
	await _drive_to(0.55, 4.8)
	_check(_timer.record_lap == INF and _timer.best_lap == INF, "AWD without a record: PB and best lap are empty")
	_check(_timer.best_sectors == [INF, INF, INF], "AWD without a record: best sectors are empty")
	_check(is_nan(_timer.delta_to_best), "AWD without a record: no delta")
	_check(_race.hud.timing._sector_color(0) != UiStyle.PURPLE, "sector driven before the switch is not shown as a best")
	await _drive_to(0.05, 4.8, true)
	_check(_saved(_rwd) == rwd_time and _saved(_awd) == INF, "the lap with the switch is not saved")

	# 完整的四驅圈，比後驅紀錄快
	await _drive_to(0.05, 4.8, true)
	var awd_time := _saved(_awd)
	_check(awd_time < rwd_time, "full AWD lap saved as AWD")
	_check(_saved(_rwd) == rwd_time, "RWD record unchanged by a faster AWD lap")
	await _drive_to(0.5, 4.0)
	_check(_timer.delta_to_best > 0.0, "delta now compares with the AWD lap")

	# 四驅 → 後驅，後驅已有紀錄
	await _press_x()
	await _drive_to(0.55, 4.0)
	_check(_timer.record_lap == rwd_time and _timer.best_lap == INF, "back to RWD: PB is the RWD record")
	var sectors: Array = LapRecords.get_record(_track_id, _rwd).sectors
	_check(_timer.best_sectors == sectors, "back to RWD: best sectors are the RWD ones")
	_check(absf(_timer.delta_to_best) < 0.1, "back to RWD: delta compares with the RWD lap (%.3f)" % _timer.delta_to_best)
	await _drive_to(0.05, 10.0, true)
	_check(_saved(_rwd) == rwd_time and _saved(_awd) == awd_time, "switching back: that lap is not saved either")
	# 比紀錄慢的一圈不能影響紀錄；更快的一圈只改後驅
	await _drive_to(0.05, 3.5, true)
	_check(_saved(_rwd) == rwd_time, "slower RWD lap does not replace the record")
	await _drive_to(0.05, 6.0, true)
	_check(_saved(_rwd) < rwd_time and _saved(_awd) == awd_time, "faster RWD lap changes only the RWD record")


func _saved(combo: String) -> float:
	return LapRecords.get_record(_track_id, combo).get("time", INF)


func _press_x() -> void:
	for down: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = &"toggle_drivetrain"
		ev.pressed = down
		Input.parse_input_event(ev)
		await get_tree().process_frame


## 每個物理步前進 step 公尺，開到賽道的 frac 處；next_lap = 先通過終點線。
## 會拿來比 Delta 的圈，step 要小於 LapTimer.TRACE_STEP，軌跡才沒有空格。
func _drive_to(frac: float, step: float, next_lap := false) -> void:
	var length := _race.track.geometry.length
	var target := floorf(_p / length) * length + frac * length
	if next_lap or target <= _p:
		target += length
	while _p < target:
		_p += step
		_race.car.global_transform = _race.track.geometry.transform_at_progress(fposmod(_p, length), 0.0, 0.3)
		await get_tree().physics_frame
