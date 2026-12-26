extends Check
## 分割畫面試驗版：每格各自的畫面與車、一人一支手把、斷線換 AI、畫面數與畫質切換、離開後還原。
## 用法：godot --headless --fixed-fps 120 res://tests/split_screen_check.tscn

const PADS := [3, 5, 6, 9]  # 裝置編號不一定從 0 連續


func _init() -> void:
	time_limit = 200.0


func _plug(device: int, connected: bool) -> void:
	InputSetup._on_joy_connection_changed(device, connected)


func _axis(device: int, axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _button(device: int, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = device
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await frames(2)


func _pads(race: SplitRace) -> Array:
	return race.seats.map(func(s: SplitSeat) -> int: return s.pad())


func _run() -> void:
	survive_scene_changes()
	seed(1)
	GameState.split_screen = true
	GameState.selected_track = load("res://resources/tracks/it-1922.tres")
	var loading := (load("res://scenes/loading.tscn") as PackedScene).instantiate()
	loading.set_process(false)
	add_child(loading)
	expect(loading.target_scene == SplitRace.SCENE, "the loading screen loads the split-screen race")
	loading.queue_free()
	GameState.split_screen = false

	get_tree().change_scene_to_file(SplitRace.SCENE)
	await frames(3)
	var race := get_tree().current_scene as SplitRace
	if not expect(race != null and race.seats.size() == 4, "four seats"):
		return
	expect(get_tree().root.disable_3d, "the main window does not draw the 3D scene a fifth time")
	var scenery := race.track.get_node(^"Generated/Environment")
	expect(not (scenery.get_node(^"Grass") as Node3D).visible, "no grass blades in split screen")
	var cams := race.seats.map(func(s: SplitSeat) -> Camera3D: return s.view.get_camera_3d())
	expect(race.seats.all(func(s: SplitSeat) -> bool: return s.view.get_camera_3d() == s.camera and s.camera.target == s.entry.car), "every view follows its own car")
	expect(cams.all(func(c: Camera3D) -> bool: return c.get_world_3d() == race.get_world_3d()), "all views show the same race")
	expect(_pads(race) == [-1, -1, -1, -1], "without gamepads every car is driven by the AI")

	for d: int in PADS:
		_plug(d, true)
	expect(_pads(race) == PADS, "each gamepad gets its own seat")
	var seat: SplitSeat = race.seats[1]
	seat.entry.car.overtake.grant()
	seat.entry.car.overtake.enable()
	await frames(2)
	expect(seat._overtake.can_use() and seat._overtake.text().begins_with("OT  ") and not race.seats[0]._overtake.can_use(),
		"a view shows the overtake mode of its own car")
	seat.entry.car.overtake.revoke()
	while not race.director.running:
		await frames()
	# 只有第一支手把踩油門（桿位，前面沒有車會擋住）
	_axis(3, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_axis(9, JOY_AXIS_LEFT_X, 1.0)
	await wait(2.0)
	var cars := race.seats.map(func(s: SplitSeat) -> CarController: return s.entry.car)
	expect(cars[0].speed_kmh > 40.0, "gamepad 1 drives car 1 (%.0f km/h)" % cars[0].speed_kmh)
	expect([1, 2, 3].all(func(i: int) -> bool: return cars[i].speed_kmh < 5.0), "and no other car")
	expect(cars[3].command.steer > 0.9 and absf(cars[2].command.steer) < 0.01, "gamepad 4 steers car 4 only")
	_axis(3, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_axis(9, JOY_AXIS_LEFT_X, 0.0)

	_plug(5, false)
	expect(_pads(race) == [3, -1, 6, 9] and race.seats[1].entry.car.driver is AiDriver, "a lost gamepad hands its car to the AI")
	await wait(3.0)
	expect(cars[1].speed_kmh > 30.0, "the AI drives on (%.0f km/h)" % cars[1].speed_kmh)
	_plug(12, true)
	expect(_pads(race) == [3, 12, 6, 9], "reconnecting (with a new number) gives the same seat back")

	await _button(9, JOY_BUTTON_START)
	expect(get_tree().paused, "any gamepad pauses the race")
	await _button(3, JOY_BUTTON_START)
	expect(not get_tree().paused, "and any other one resumes it")

	_check_options(race)

	race.go_to_main_menu()
	await wait(0.3)
	expect(not get_tree().root.disable_3d, "leaving turns 3D in the main window back on")
	for d in [3, 12, 6, 9]:
		_plug(d, false)

	(get_tree().current_scene as MainMenu)._on_pressed(&"split")
	expect(GameState.split_screen, "SPLIT SCREEN is remembered for the loading screen")
	await wait(0.3)
	get_tree().change_scene_to_file(SplitRace.MAIN_MENU_SCENE)
	await wait(0.3)
	(get_tree().current_scene as MainMenu)._on_pressed(&"start")
	expect(not GameState.split_screen, "START RACE goes back to the normal race")
	await wait(0.3)


func _check_options(race: SplitRace) -> void:
	race._next_screens()
	expect(race.screens == 3 and _pads(race) == [3, 12, 6, -1], "three screens: the fourth car goes to the AI")
	race._next_screens()
	var drawing := race.seats.map(func(s: SplitSeat) -> bool: return s.view.render_target_update_mode == SubViewport.UPDATE_ALWAYS)
	expect(race.screens == 2 and drawing == [true, true, false, false], "two screens: only two are drawn")
	expect(race.seats[0].size.x > race.seats[0].size.y * 2.0, "one above the other")
	race._next_screens()
	expect(race.screens == 4 and _pads(race) == [3, 12, 6, 9], "four again: everybody is back")
	race._next_scale()
	race._next_msaa()
	race._toggle_shadows()
	race._next_distance()
	expect(race.seats.all(func(s: SplitSeat) -> bool:
		return is_equal_approx(s.view.scaling_3d_scale, 0.6) and s.view.msaa_3d == Viewport.MSAA_4X and s.camera.far == 1000.0),
		"the quality buttons change every view")
	expect(not (race.get_node(^"Sun") as DirectionalLight3D).shadow_enabled, "shadows can be switched off")
