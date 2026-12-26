extends Check
## 生涯模式：積分與同分規則、存檔、完賽時的名次、開新賽季、比完一站、固定的對手、賽季結束。
## 用法：godot --headless --fixed-fps 120 res://tests/career_check.tscn


func _run() -> void:
	_check_points()
	_check_save()
	_check_lapped_order()
	await _check_name()
	await _check_flow()


## 每站的名次：先列出指定的車手，其餘照編號補在後面。
func _order(c: Career, first: Array) -> Array:
	var out := first.duplicate()
	for d in c.drivers.size():
		if not d in out:
			out.append(d)
	return out


func _check_points() -> void:
	for cal: Array in Career.CALENDARS:
		expect(cal.all(func(id: String) -> bool: return Career.find_track(id) != null), "all %d circuits of the calendar exist" % cal.size())
	var c := Career.create(Career.Length.SHORT, "gp1", 3, RaceSettings.Level.HARD, true)
	expect(c.drivers.size() == RaceSettings.max_opponents() + 1, "a full field of drivers")
	var names := {}
	for d in c.drivers:
		names[d.name] = true
	expect(names.size() == c.drivers.size(), "every driver has a different name")
	expect(c.grid().find(Career.PLAYER) == (c.drivers.size() - 1) / 2, "first race: the player starts in midfield")

	c.record(0, _order(c, [3, 1, 2]))
	expect(c.points(3) == 25 and c.points(1) == 18 and c.points(2) == 15, "25 / 18 / 15 points for the podium")
	expect(c.points(c.results[0][9]) == 1 and c.points(c.results[0][10]) == 0, "tenth scores 1, eleventh nothing")
	expect(c.grid()[0] == 3, "later races: the championship leader starts first")
	c.record(0, _order(c, [1, 3, 2]))
	expect(c.round_index() == 1 and c.points(1) == 25, "saving the same race again replaces it")

	# 1 號：1 勝 + 第 11 名 = 25；2 號：第 5 + 第 3 = 10 + 15 = 25，沒有冠軍
	c.results = [_order(c, [1, 3, 4, 5, 2]), _order(c, [3, 4, 2, 5, 6, 7, 8, 9, 10, 11, 1])]
	expect(c.points(1) == 25 and c.points(2) == 25, "two drivers level on points")
	var table := c.standings()
	expect(table.find(1) < table.find(2), "level on points: the one with a win is ahead")


func _check_save() -> void:
	expect(Career.load_saved() != null, "the season is saved after a race")
	var c := Career.create(Career.Length.FULL, "df2", 5, RaceSettings.Level.EXPERT, false)
	c.record(0, _order(c, [4, 0]))
	var r := Career.load_saved()
	expect(r.calendar == c.calendar and r.drivers == c.drivers and r.results == c.results and r.laps == 5 and r.level == RaceSettings.Level.EXPERT and not r.contact, "a season survives save / load")
	c.calendar[2] = "no-such-circuit"
	c.save()
	expect(Career.load_saved() == null, "a save that cannot be used is ignored")
	DirAccess.remove_absolute(SaveFolder.file(Career.SAVE_FILE))
	expect(Career.load_saved() == null, "no save, no season")


## 被套圈的車緊跟在冠軍後面過線時，不能排到還差半圈完賽的第二名前面。
func _check_lapped_order() -> void:
	var d := RaceDirector.new()
	d.leader_finished = true
	d.time = 100.0
	d._lap_length = 1000.0
	d._winner_speed = 100.0
	for it: Array in [["lapped", 9, 100.0, 9000.0], ["winner", 10, 99.0, 10000.0], ["second", 9, INF, 9600.0], ["lapped, still running", 8, INF, 8500.0]]:
		var e := RaceEntry.new()
		e.driver_name = it[0]
		e.laps_done = it[1]
		e.finish_time = it[2]
		e.finished = it[2] < INF
		e.distance = it[3]
		d.order.append(e)
	d._update_positions()
	var got := d.order.map(func(e: RaceEntry) -> String: return e.driver_name)
	expect(got == ["winner", "second", "lapped", "lapped, still running"], "a lapped car stays behind the lead lap at the finish: %s" % [got])
	d.free()


func _key(k: Key, letter := "") -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.unicode = letter.unicode_at(0) if letter else 0
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await frames()


func _check_name() -> void:
	expect(PlayerName.display() == "YOU", "without a name the player is YOU")
	for path: String in ["res://scenes/menu/race_setup.tscn", Career.NEW_SEASON_SCENE]:
		PlayerName.save("a")
		var menu: Control = load(path).instantiate()
		add_child(menu)
		await frames(2)
		menu.rows[-1].grab_focus()
		await _press(&"ui_down")
		var edit: LineEdit = menu.name_row.edit
		expect(edit.has_focus(), "down from the last setting reaches the name")
		await _key(KEY_ENTER)
		expect(edit.is_editing(), "Enter starts typing")
		await _key(KEY_X, "x")
		await _key(KEY_SPACE, " ")
		await _key(KEY_N, "尼")
		expect(edit.text == "ax 尼" and PlayerName.display() == "ax 尼", "letters, spaces and Chinese are added to the name and saved")
		await _key(KEY_ESCAPE)
		expect(not edit.is_editing() and is_instance_valid(menu) and menu.is_inside_tree(), "Esc ends typing and stays on the page")
		await _press(&"ui_down")
		expect(menu.start_button.has_focus(), "down goes on to the start button")
		menu.queue_free()
		await frames(2)
	PlayerName._loaded_path = ""
	expect(PlayerName.get_saved() == "ax 尼", "the name survives a restart")
	PlayerName.save("  a name that is far too long ")
	expect(PlayerName.get_saved().length() == PlayerName.MAX_LENGTH, "long names are cut")
	var s := RaceSettings.new()
	s.save()
	I18n.set_language(I18n.ZH_TW)
	I18n.set_language(I18n.EN)
	PlayerName._loaded_path = ""
	expect(PlayerName.get_saved() != "", "saving other settings keeps the name")
	PlayerName.save("")


func _press(action: StringName) -> void:
	for down: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await frames()


## 等到切換到指定的場景。
func _until_scene(path: String) -> bool:
	for i in 600:
		var s := get_tree().current_scene
		if s and s.scene_file_path == path and s.is_node_ready():
			await frames(2)
			return true
		await frames()
	return false


func _check_flow() -> void:
	survive_scene_changes()
	seed(5)
	get_tree().change_scene_to_file("res://scenes/menu/main_menu.tscn")
	await _until_scene("res://scenes/menu/main_menu.tscn")
	await _press(&"ui_down")
	await _press(&"ui_accept")
	expect(await _until_scene(Career.NEW_SEASON_SCENE), "CAREER without a season opens the new season page")
	var setup := get_tree().current_scene
	setup.laps = RaceSettings.LAP_CHOICES[1]
	setup._change(&"laps", -1)
	expect(setup.laps == 1, "laps cannot be set to unlimited")
	await _press(&"ui_right")
	expect(setup.length == Career.Length.FULL, "right arrow picks the full season")
	await _press(&"ui_accept")
	expect(await _until_scene(Career.HUB_SCENE), "starting a season opens the career page")

	# 縮成兩站、五台車、都在測試賽道，比完整季
	var c: Career = get_tree().current_scene.career
	expect(c.calendar.size() == 22 and c.laps == 1, "the season uses the chosen settings")
	c.calendar = ["test", "test"]
	c.drivers = c.drivers.slice(0, 5)
	c.level = RaceSettings.Level.HARD
	c.save()
	get_tree().reload_current_scene()
	await frames(3)
	var hub := get_tree().current_scene
	c = hub.career
	hub._change(&"tyres", -1)
	expect(GameState.get_selected_tyre().id == "soft", "tyres can be changed before each race")

	c.prepare_race()
	var race := await _open_race()
	var d := race.director
	expect(d.entries.size() == 5 and d.entries[2].is_player, "the season's drivers are on the grid, player in midfield")
	expect(d.entries.all(_matches_season.bind(c)), "every rival has the name and car of the season")
	race.begin()
	while not d.running:
		await physics_frames()
	race.go_to_career()
	expect(await _until_scene(Career.HUB_SCENE) and Career.load_saved().round_index() == 0, "leaving before the finish does not count as a result")

	c = get_tree().current_scene.career
	c.prepare_race()
	race = await _open_race()
	d = race.director
	race.begin()
	while not d.running:
		await physics_frames()
	d.take_over_player()  # 由 AI 代跑到終點
	while not d.player.finished and d.time < 150.0:
		await physics_frames()
	expect(Career.load_saved().round_index() == 1, "the result is saved as soon as the player finishes")
	while not race.hud.results.visible and d.time < 160.0:
		await physics_frames()
	var results := race.hud.results
	expect(results.visible and results._shown_buttons().map(func(b: Button) -> String: return b.text) == ["CONTINUE", "MAIN MENU"], "a career race cannot be raced again")
	await _press(&"restart_race")
	expect(get_tree().current_scene == race, "nor with the restart key")
	while not d.entries.all(func(e: RaceEntry) -> bool: return e.finished) and d.time < 200.0:
		await physics_frames()
	var order := d.order.map(func(e: RaceEntry) -> int: return e.career_driver)
	var place := d.player.position
	results.career_requested.emit()
	expect(await _until_scene(Career.HUB_SCENE), "CONTINUE returns to the career page")
	c = get_tree().current_scene.career
	expect(c.results == [order] and c.position_in(0, Career.PLAYER) == place, "the saved result is the one on the results table (P%d)" % place)

	c.prepare_race()
	race = await _open_race()
	expect(race.director.entries.map(func(e: RaceEntry) -> int: return e.career_driver) == order, "race 2 starts in championship order")
	expect(race.director.entries.all(_matches_season.bind(c)), "race 2 has the same rivals in the same cars")
	race.go_to_main_menu()
	await _until_scene("res://scenes/menu/main_menu.tscn")

	c.record(1, _order(c, [0]))
	c.results[0] = _order(c, [0])
	c.save()
	get_tree().change_scene_to_file(Career.HUB_SCENE)
	await _until_scene(Career.HUB_SCENE)
	hub = get_tree().current_scene
	expect(hub.headline.text == "YOU ARE THE CHAMPION!" and hub.rows.is_empty(), "winning every race makes the player champion")
	await _press(&"ui_accept")
	expect(await _until_scene(Career.NEW_SEASON_SCENE), "a finished season leads to a new one")


func _open_race() -> Race:
	get_tree().change_scene_to_file("res://scenes/race.tscn")
	await _until_scene("res://scenes/race.tscn")
	return get_tree().current_scene as Race


func _matches_season(e: RaceEntry, c: Career) -> bool:
	var who: Dictionary = c.drivers[e.career_driver]
	return e.is_player == (e.career_driver == Career.PLAYER) and e.driver_name == who.name and e.car_def.id == who.car
