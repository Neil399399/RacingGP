extends Check
## 分割畫面的玩家入座頁：加入、選車、選輪胎、準備、退出、倒數，以及選好的東西有帶進比賽。
## 用法：godot --headless --fixed-fps 120 res://tests/split_seats_check.tscn

const A := JOY_BUTTON_A
const B := JOY_BUTTON_B

var seats: SplitSeats


func _init() -> void:
	time_limit = 200.0


func _press(device: int, button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = device
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


func _stick(device: int, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = JOY_AXIS_LEFT_X
	ev.axis_value = value
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _taken() -> Array:
	return seats.players.map(func(p: SplitPlayer) -> int: return p.device if p else -1)


func _run() -> void:
	survive_scene_changes()
	GameState.selected_track = load("res://resources/tracks/it-1922.tres")
	GameState.split_screen = true
	get_tree().change_scene_to_file(SplitSeats.TRACK_SELECT_SCENE)
	await wait(0.3)
	get_tree().current_scene._start()
	await wait(0.3)
	seats = get_tree().current_scene as SplitSeats
	if not expect(seats != null, "track select goes to the players page"):
		return
	for d in [2, 4, 7]:
		InputSetup._on_joy_connection_changed(d, true)
	expect(_taken() == [-1, -1, -1, -1], "nobody is in before pressing A")
	_press(4, A)
	_press(2, A)
	expect(_taken() == [4, 2, -1, -1], "seats fill in the order people press A")

	var garage := GameState.get_garage()
	var p1 := seats.players[0]
	var p2 := seats.players[1]
	expect(p1.car == garage.cars[0] and p2.car == garage.cars[1], "everybody starts on a different car")
	_press(2, JOY_BUTTON_DPAD_RIGHT)
	expect(p2.car == garage.cars[2] and p1.car == garage.cars[0], "a gamepad changes its own car only")
	for v in [0.7, 0.9, 1.0, 0.5, 0.8, 0.0]:
		_stick(4, v)
	expect(p1.car == garage.cars[1], "one push of the stick moves one car")
	var tyre := garage.tyres.find(p2.tyre)
	_press(2, JOY_BUTTON_DPAD_DOWN)
	expect(p2.tyre == garage.tyres[wrapi(tyre + 1, 0, garage.tyres.size())] and p2.tyre != p1.tyre, "up / down changes the tyres")

	expect(GameState.split_laps == 3, "three laps unless changed")
	_press(7, JOY_BUTTON_RIGHT_SHOULDER)
	expect(GameState.split_laps == 5, "any gamepad can change the laps")
	_press(7, JOY_BUTTON_LEFT_SHOULDER)

	_press(4, A)
	expect(p1.ready and seats.countdown < 0.0, "one of two ready: no start yet")
	_press(4, JOY_BUTTON_DPAD_RIGHT)
	expect(p1.car == garage.cars[1], "the choice is locked once ready")
	_press(2, A)
	expect(seats.countdown > 0.0, "all ready: the countdown starts")
	_press(7, A)
	expect(_taken() == [4, 2, 7, -1] and seats.countdown < 0.0, "somebody joining stops the countdown")
	_press(7, B)
	expect(_taken() == [4, 2, -1, -1] and seats.countdown > 0.0, "B leaves again")
	_press(2, B)
	expect(not p2.ready and _taken()[1] == 2, "B after ready only unlocks the choice")
	_press(2, A)

	await wait(SplitSeats.COUNTDOWN + 0.3)
	expect(get_tree().current_scene == null or not get_tree().current_scene is SplitSeats, "the race starts loading after the countdown")
	await _check_race(garage)

	# 沒有人入座時 B 回選賽道
	get_tree().change_scene_to_file(SplitSeats.SCENE)
	await wait(0.3)
	seats = get_tree().current_scene as SplitSeats
	_press(4, A)
	InputSetup._on_joy_connection_changed(4, false)
	expect(_taken() == [-1, -1, -1, -1], "a lost gamepad gives up its seat")
	_press(2, B)
	await wait(0.3)
	expect(get_tree().current_scene.scene_file_path == SplitSeats.TRACK_SELECT_SCENE, "B with nobody in goes back to track select")


func _check_race(garage: GarageCatalog) -> void:
	get_tree().change_scene_to_file(SplitRace.SCENE)
	await frames(3)
	var race := get_tree().current_scene as SplitRace
	var pads := race.seats.map(func(s: SplitSeat) -> int: return s.pad())
	expect(pads == [4, 2, -1, -1], "each gamepad drives the seat it joined; the one that left stays out")
	expect(race.screens == 2, "two players: two screens")
	var picked := race.director.entries.map(func(e: RaceEntry) -> CarDefinition: return e.car_def)
	expect(picked[0] == garage.cars[1] and picked[1] == garage.cars[2], "the chosen cars are on the grid")
	expect(picked[2] != picked[3] and not picked[2] in picked.slice(0, 2) and not picked[3] in picked.slice(0, 2), "the AI takes the cars nobody chose")
	expect(race.director.entries[1].tyre == GameState.split_players[1].tyre and race.seats[1].entry.car.tyre == GameState.split_players[1].tyre, "with the chosen tyres")
	InputSetup._on_joy_connection_changed(2, false)
	expect(race.seats[1].pad() == -1, "an idle gamepad does not take over a lost seat")
	InputSetup._on_joy_connection_changed(2, true)
	expect(race.seats[1].pad() == 2, "reconnecting does")
	expect(race.director.settings.laps == 3, "the race runs the chosen laps")
	await _check_results(race)


## 不真的開三圈：直接把過線次數改掉，讓車完賽。
func _check_results(race: SplitRace) -> void:
	race.begin()
	while not race.director.running:
		await frames()
	var e := race.director.entries
	e[1].line_count = 3
	await wait(SplitRace.RESULTS_DELAY + 0.5)
	expect(e[1].finished and e[1].car.driver is AiDriver, "a finished car is driven on by the AI")
	expect(not race.results.visible, "the results wait for the other player")
	e[0].line_count = 3
	await wait(SplitRace.RESULTS_DELAY + 0.5)
	expect(race.results.visible and not e[2].finished, "they do not wait for the AI cars")
	expect(race.director.order[0] == e[1] and race.director.order[1] == e[0], "first over the line wins")
	expect(race.results._title.text == "P2 WINS", "the winner is named by player")
	_press(4, A)
	expect(get_tree().current_scene == race and race.results.buttons[0].disabled, "A is ignored at first")
	await wait(SplitResults.LOCK_TIME)
	_press(4, A)
	await wait(0.5)
	var again := get_tree().current_scene as SplitRace
	expect(again != null and again != race and not again.results.visible, "RACE AGAIN starts a new race")
	expect(again.seats[0].pad() == 4 and again.seats[1].pad() == 2 and again.director.entries[1].car_def == GameState.split_players[1].car, "with the same players and cars")
	again.go_to_players()
	await wait(0.3)
	expect(get_tree().current_scene is SplitSeats, "CHANGE CARS goes to the players page")
