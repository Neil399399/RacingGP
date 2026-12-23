extends Node
## 比賽設定與完賽流程：設定存讀與範圍、設定畫面的操作、發車格、名次表、完賽後的成績表。
## 用法：godot --headless --fixed-fps 120 res://tests/race_setup_check.tscn

const TMP := "user://race_setup_check.cfg"

var _failed := 0


func _ready() -> void:
	get_node(^"/root/LapRecords").save_path = "user://smoke_test_lap_records.cfg"
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	_check_settings()
	await _check_menu()
	_check_rows()
	await _check_race()
	print("RACE SETUP CHECK ", "PASS" if _failed == 0 else "FAIL (%d)" % _failed)
	get_tree().quit(1 if _failed else 0)


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1


func _check_settings() -> void:
	DirAccess.remove_absolute(TMP)
	var s := RaceSettings.new()
	s.opponents = 7
	s.laps = 5
	s.level = RaceSettings.Level.HARD
	s.grid = RaceSettings.Grid.BACK
	s.contact = false
	s.save(TMP)
	var r := RaceSettings.load_saved(TMP)
	_check(r.opponents == 7 and r.laps == 5 and r.level == RaceSettings.Level.HARD and r.grid == RaceSettings.Grid.BACK and not r.contact, "settings survive save / load")
	s.opponents = 500
	s.laps = 7
	s.level = 99
	s.save(TMP)
	r = RaceSettings.load_saved(TMP)
	_check(r.opponents == RaceSettings.max_opponents() and r.laps in RaceSettings.LAP_CHOICES and r.level == RaceSettings.Level.EXPERT, "out-of-range values are corrected")
	DirAccess.remove_absolute(TMP)
	_check(not RaceSettings.practice().is_race(), "practice is not a race")
	s.opponents = 6
	s.grid = RaceSettings.Grid.POLE
	_check(s.player_slot() == 0, "pole = first slot")
	s.grid = RaceSettings.Grid.BACK
	_check(s.player_slot() == 6, "back = last slot")


func _press(action: StringName) -> void:
	for down: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = down
		Input.parse_input_event(ev)
		await get_tree().process_frame


func _check_menu() -> void:
	var menu: Control = load("res://scenes/menu/race_setup.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu.settings.opponents = 3
	menu.settings.laps = 3
	menu._refresh()
	await _press(&"ui_right")
	_check(menu.settings.opponents == 4, "right arrow adds an opponent")
	await _press(&"ui_down")
	await _press(&"ui_left")
	_check(menu.settings.laps == 2, "down + left lowers the lap count")
	menu.settings.opponents = 0
	menu._change(&"opponents", -1)
	_check(menu.settings.opponents == 0, "opponents stop at 0")
	menu._change(&"opponents", 100)
	_check(menu.settings.opponents == RaceSettings.max_opponents(), "opponents stop at the maximum")
	menu.queue_free()
	await get_tree().process_frame


func _check_rows() -> void:
	_check(HudStandingsCard.rows_for(6, 2, 11).size() == 6, "standings: small field shown in full")
	for pos in 20:
		var rows := Array(HudStandingsCard.rows_for(20, pos, 11))
		var sorted := rows.duplicate()
		sorted.sort()
		if not (rows.size() == 11 and rows == sorted and pos in rows and rows[-1] < 20):
			_check(false, "standings rows for P%d: %s" % [pos + 1, rows])
	_check(5 in Array(HudStandingsCard.rows_for(20, 5, 5)), "standings: touch layout still shows the player")


func _check_race() -> void:
	seed(5)
	var s := RaceSettings.new()
	s.opponents = 4
	s.laps = 1
	s.level = RaceSettings.Level.HARD
	s.grid = RaceSettings.Grid.MIDDLE
	GameState.race_settings = s
	var race: Race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	var d := race.director
	_check(d != null and d.entries.size() == 5, "four opponents and the player on the grid")
	_check(d.entries[2].is_player and d.player.position == 3, "midfield start = P3 of 5")
	var clear := true
	for i in d.entries.size():
		for j in range(i + 1, d.entries.size()):
			clear = clear and d.entries[i].car.global_position.distance_to(d.entries[j].car.global_position) > 6.0
	_check(clear, "grid slots do not overlap")
	_check(d.entries.all(func(e: RaceEntry) -> bool: return (e.car.driver is PlayerDriver) == e.is_player), "opponents ignore the player's controls")
	race.begin()
	var from := d.entries[0].car.global_position
	while not d.running:
		await get_tree().physics_frame
	_check(d.entries[0].car.global_position.distance_to(from) < 0.5, "nobody jumps the start")

	# 玩家停在原地：其他車要繞過去；重置不能疊到別台車上
	d.player.car.driver = Driver.new()
	while d.time < 7.0:
		await get_tree().physics_frame
	_check(d.player.position == 5, "a stationary player drops to last")
	d.order[3].car.teleport(d.player.car.global_transform.translated_local(Vector3(0, 0, -3.0)))
	await get_tree().physics_frame
	await get_tree().physics_frame
	race._reset_car()
	var gap := INF
	for e in d.entries:
		if not e.is_player:
			gap = minf(gap, e.car.global_position.distance_to(d.player.car.global_position))
	_check(gap > 2.9, "resetting next to another car finds a free spot (%.1f m)" % gap)

	d.take_over_player()  # 由 AI 代跑到終點
	while not race.hud.results.visible and d.time < 120.0:
		await get_tree().physics_frame
	_check(d.player.finished and race.hud.results.visible, "results appear after the player finishes")
	_check(race.timer.process_mode == Node.PROCESS_MODE_DISABLED and race.timer.last_lap < INF, "last lap timed, then the lap timer stops")
	_check(absf(race.timer.last_lap - d.player.best_lap) < 15.0, "race lap and timed lap agree")
	while not d.entries.all(func(e: RaceEntry) -> bool: return e.finished) and d.time < 150.0:
		await get_tree().physics_frame
	var times := d.order.map(func(e: RaceEntry) -> float: return e.finish_time)
	var sorted := times.duplicate()
	sorted.sort()
	_check(times == sorted and times[-1] < INF, "everyone finishes, ordered by time")
	race.queue_free()
	await get_tree().process_frame

	s.contact = false
	s.opponents = 1
	race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	_check(race.car.collision_mask & CarController.LAYER_CARS == 0, "contact off: cars only collide with the track")
	race.queue_free()
	GameState.race_settings = RaceSettings.practice()
	race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	_check(race.director == null and not race.hud.standings.visible, "practice has no opponents or standings")
	race.queue_free()
