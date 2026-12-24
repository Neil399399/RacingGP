extends Check
## 四輪都離開路面和路緣石的圈要作廢、不能存成紀錄；只有一部分輪子出去的圈仍然有效。
## 不開車，直接把車沿著賽道移動來跑圈，只有指定的那一段偏到旁邊。
## 用法：godot --headless --fixed-fps 120 res://tests/track_limits_check.tscn

const STEP := 4.0
## 車子中心離路緣石外緣這麼遠時，內側輪還壓在路緣石上，外側輪在外面
const KERB_STRADDLE := 0.2

var _race: Race
var _timer: LapTimer
var _length := 0.0
var _edge := 0.0
var _p := 0.0
var _warnings := 0
## 這一圈看過的最多出界輪數、最多壓路緣石輪數
var _most_off := 0
var _most_kerb := 0


func _run() -> void:
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	GameState.race_settings = RaceSettings.practice()
	_race = load("res://scenes/race.tscn").instantiate()
	add_child(_race)
	_race.car.freeze = false  # 凍結時不會偵測路面
	_race.car.get_node(^"BoundsGuard").set_physics_process(false)
	_timer = _race.timer
	_timer.track_limits_exceeded.connect(func(): _warnings += 1)
	_length = _race.track.geometry.length
	_edge = _race.track.geometry.road_half_width

	var kerb_lateral := _edge + _race.track.kerb_width + KERB_STRADDLE
	var kerb := await _find_kerb(kerb_lateral)
	if not expect(kerb >= 0.0, "found a kerb to drive on"):
		return
	_p = _length - 30.0
	await _drive_to(_length + 20.0)

	await _lap(0.0, 0.0)
	var record := _saved()
	expect(_most_off == 0 and _warnings == 0 and record < INF, "lap on the road is valid and saved")

	# 之後每圈都抄近路（少跑一段），比紀錄快；差別只在輪子有沒有全部出去
	await _lap(_length * 0.5, _edge, 40.0)
	expect(_most_off == 2 and _warnings == 0, "two wheels off: no warning")
	expect(_saved() < record, "two wheels off: the faster lap is saved")
	record = _saved()

	await _lap(kerb, kerb_lateral, 80.0)
	expect(_most_kerb >= 1 and _most_off in [1, 2, 3] and _warnings == 0, "on the kerb with the outer wheels off: no warning")
	expect(_saved() < record, "on the kerb: the faster lap is saved")
	record = _saved()

	await _lap(_length * 0.5, _edge + 2.5, 120.0)
	expect(_most_off == 4 and _warnings == 1, "four wheels off: warned once (%d)" % _warnings)
	expect(_race.hud.toast_label.text == "Track limits (lap invalidated)", "four wheels off: the message says why")
	expect(_timer.last_lap < record and _saved() == record and _timer.best_lap == record, "four wheels off: the faster lap is not saved")
	expect(_timer.lap_valid, "the next lap starts valid")

	_warnings = 0
	await _lap(0.0, 0.0, 160.0)
	expect(_warnings == 0 and _saved() < record, "the next lap is saved again")


func _saved() -> float:
	return LapRecords.get_record(_race.track.def.id, LapRecords.current_combo(_race.car.setup.drivetrain)).get("time", INF)


## 跑完一圈。從 out_at 起 20 公尺偏到 lateral，回到路上後跳過 cut 公尺。
func _lap(out_at: float, lateral: float, cut := 0.0) -> void:
	var start := floorf(_p / _length) * _length
	_most_off = 0
	_most_kerb = 0
	if lateral != 0.0:
		await _drive_to(start + out_at)
		await _drive_to(start + out_at + 20.0, lateral)
	await _drive_to(start + _length * 0.8)
	# 計時器一步最多認得 60 公尺，分幾次跳
	while cut > 0.0:
		_p += minf(cut, 40.0)
		cut -= 40.0
		await _place(0.0)
	await _drive_to(start + _length + 20.0)


func _drive_to(target: float, lateral := 0.0) -> void:
	while _p < target:
		_p += STEP
		await _place(lateral)


## 把車放好，等車子偵測完路面、計時器也算完這一步。
func _place(lateral: float) -> void:
	# 賽道外的地面比路面低一點，車子要放低，輪子才碰得到
	var height := 0.05 if lateral == 0.0 else -0.08
	_race.car.teleport(_race.track.geometry.transform_at_progress(fposmod(_p, _length), lateral, height))
	await physics_frames()
	_most_off = maxi(_most_off, _race.car.wheels_off_track)
	_most_kerb = maxi(_most_kerb, _race.car.wheels_on_kerb)


## 找一段至少 20 公尺、放在 lateral 時一直有輪子壓著路緣石的地方；回傳起點，找不到回傳 -1。
func _find_kerb(lateral: float) -> float:
	var from := -1.0
	_p = 100.0
	while _p < _length - 200.0:
		_p += STEP
		await _place(lateral)
		if _race.car.wheels_on_kerb == 0:
			from = -1.0
		elif from < 0.0:
			from = _p
		elif _p - from >= 32.0:
			return from
	return -1.0
