extends Node
## Headless 測試：每種輸入裝置換算成駕駛指令。
## 用法：godot --headless res://tests/player_driver_check.tscn
## 1. 表格：直接填原始輸入，驗算出來的指令。
## 2. 重播 InputScript 的事件，指令要和 #38 改動前錄下的（data/driver_input_trace.json）一樣。
## 3. 同時用多種裝置：誰管轉向、踏板怎麼合併。
## 4. 換檔與震動。
## 5. 真的開比賽場景：按鍵一路傳到車上。

const TRACE := "res://tests/data/driver_input_trace.json"
const TICK := InputScript.TICK
## 表格用的轉向速率：0 km/h 每秒 5，260 km/h 以上每秒 1.4（f1_car_setup.tres）
const SETUP := "res://resources/cars/f1_car_setup.tres"

## [說明, 裝置, 原始轉向, 之前的轉向, 車速, 經過秒數, 預期轉向]
const STEER := [
	["keyboard turns at the car's rate", &"keyboard", 1.0, 0.2, 0.0, 0.1, 0.7],
	["keyboard turns slower at speed", &"keyboard", -1.0, -0.2, 300.0, 0.1, -0.34],
	["keyboard returns twice as fast", &"keyboard", 0.0, 1.0, 300.0, 0.1, 0.72],
	["gamepad follows the response curve", &"gamepad", 0.5, 0.0, 0.0, 1.0, 0.37893],
	["gamepad is 2.5 x faster", &"gamepad", 1.0, 0.0, 300.0, 0.1, 0.35],
	["gamepad returns at the same rate", &"gamepad", 0.0, 1.0, 300.0, 0.1, 0.65],
	["wheel is passed straight through", &"wheel", -0.7, 1.0, 300.0, 0.001, -0.7],
	["touch follows the response curve", &"touch", 0.5, 0.0, 0.0, 1.0, 0.37893],
	["touch turns at the car's rate", &"touch", 1.0, 0.2, 300.0, 0.1, 0.34],
	["touch returns twice as fast", &"touch", 0.0, 1.0, 300.0, 0.1, 0.72],
]
## [說明, 裝置, 原始油門, 之前踩到哪裡, 經過秒數, 預期油門]
const THROTTLE := [
	["keyboard throttle ramps up", &"keyboard", 1.0, 0.0, 0.15, 0.5],
	["keyboard throttle releases quickly", &"keyboard", 0.0, 1.0, 0.05, 0.5],
	["trigger is direct", &"gamepad", 0.6, 0.0, 0.001, 0.6],
	["button on a gamepad ramps up", &"gamepad_button", 1.0, 0.0, 0.15, 0.5],
	["wheel pedal is direct", &"wheel", 0.3, 1.0, 0.001, 0.3],
	["touch pedal ramps up", &"touch", 1.0, 0.0, 0.15, 0.5],
]

var _fail := 0
var _setup: CarSetup = load(SETUP)


func _ready() -> void:
	await get_tree().process_frame
	_check_tables()
	await _check_trace()
	_check_sharing()
	_check_shift()
	_check_rumble()
	await _check_race()
	print("RESULT: %s (%d failed)" % ["OK" if _fail == 0 else "FAILED", _fail])
	get_tree().quit(1 if _fail > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		_fail += 1


func _device(kind: StringName) -> DrivingDevice:
	match kind:
		&"keyboard":
			return KeyboardDevice.new()
		&"gamepad", &"gamepad_button":
			var pad := GamepadDevice.new()
			pad.digital_throttle = kind == &"gamepad_button"
			return pad
		&"wheel":
			return WheelDevice.new()
	return TouchDevice.new()


func _check_tables() -> void:
	var settings := InputSetup.settings
	for row in STEER:
		var d := _device(row[1])
		d.raw_steer = row[2]
		var got := d.steer(row[3], row[5], row[4], _setup, settings)
		_check(absf(got - row[6]) < 0.0001, "%s (%.4f, expected %.4f)" % [row[0], got, row[6]])
	for row in THROTTLE:
		var d := _device(row[1])
		d.raw_throttle = row[3]
		d.throttle(10.0, settings)
		d.raw_throttle = row[2]
		var got := d.throttle(row[4], settings)
		_check(absf(got - row[5]) < 0.0001, "%s (%.4f, expected %.4f)" % [row[0], got, row[5]])


func _check_trace() -> void:
	var before: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TRACE))
	_check(before.size() == InputScript.SCENARIOS.size(), "every scenario was recorded")
	for scenario: String in InputScript.SCENARIOS:
		InputScript.plug_in(scenario)
		var script := InputScript.new()
		var driver := PlayerDriver.new()
		if scenario == "touch":
			script.touch = TouchControls.new()
			add_child(script.touch)
			await get_tree().process_frame
			driver.add_device(script.touch.device)
		var command := DriveCommand.new()
		var worst := 0.0
		var where := 0
		for t in InputScript.TICKS:
			script.play(scenario, t)
			driver.drive(command, TICK, InputScript.speed_kmh(t), _setup)
			if t % InputScript.SAMPLE == 0:
				var old: Array = before[scenario][t / InputScript.SAMPLE]
				var off := maxf(absf(command.steer - old[0]), maxf(absf(command.throttle - old[1]), absf(command.brake - old[2])))
				if off > worst:
					worst = off
					where = t
		_check(worst < 0.0001, "%s: same commands as before (largest difference %.5f at tick %d)" % [scenario, worst, where])
		if script.touch:
			script.touch.free()
		_let_go()


func _let_go() -> void:
	for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_C, KEY_UP, KEY_RIGHT]:
		InputScript.send_key(k, false)
	for a in [JOY_AXIS_LEFT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		InputScript.send_axis(InputScript.PAD, a, 0.0)


func _drive(driver: PlayerDriver, command: DriveCommand, ticks: int) -> void:
	for i in ticks:
		driver.drive(command, TICK, 100.0, _setup)


func _check_sharing() -> void:
	InputScript.plug_in("wheel")
	InputScript.send_axis(InputScript.WHEEL, InputScript.STEER_AXIS, 0.3)
	var driver := PlayerDriver.new()
	var command := DriveCommand.new()
	_drive(driver, command, 5)
	_check(command.steer == 0.0, "a wheel resting off centre does not steer until it moves")
	InputScript.send_axis(InputScript.WHEEL, InputScript.STEER_AXIS, 0.2)
	_drive(driver, command, 1)
	_check(absf(command.steer - 0.5) < 0.001, "turning the wheel steers")

	InputScript.send_key(KEY_C, true)
	_drive(driver, command, 60)
	InputScript.send_key(KEY_C, false)
	_check(InputSetup.last_device == InputSetup.KEYBOARD and absf(command.steer - 0.5) < 0.001, "held wheel: pressing C does not change the steering (%.3f)" % command.steer)
	InputScript.send_key(KEY_W, true)
	InputScript.send_axis(InputScript.WHEEL, InputScript.THROTTLE_AXIS, 0.0)
	_drive(driver, command, 60)
	_check(command.throttle == 1.0 and absf(command.steer - 0.5) < 0.001, "held wheel: keyboard throttle adds to the pedal, steering stays")
	InputScript.send_key(KEY_W, false)
	_drive(driver, command, 60)
	_check(absf(command.throttle - InputSetup.wheel_throttle()) < 0.001 and command.throttle > 0.4, "wheel pedal takes over when the key is released")
	InputScript.send_axis(InputScript.PAD, JOY_AXIS_TRIGGER_LEFT, 1.0)
	_drive(driver, command, 60)
	_check(command.brake == 1.0 and absf(command.steer - 0.5) < 0.001, "held wheel: a gamepad trigger brakes, steering stays")
	InputScript.send_axis(InputScript.PAD, JOY_AXIS_TRIGGER_LEFT, 0.0)

	InputScript.send_key(KEY_A, true)
	_drive(driver, command, 60)
	_check(command.steer == -1.0, "a steering key takes over from a held wheel")
	InputScript.send_key(KEY_A, false)
	_drive(driver, command, 60)
	_check(command.steer == 0.0, "releasing it centres the steering")
	InputScript.send_axis(InputScript.WHEEL, InputScript.STEER_AXIS, 0.21)
	_drive(driver, command, 1)
	_check(absf(command.steer - 0.525) < 0.001, "the wheel takes over again as soon as it moves")
	InputScript.send_key(KEY_A, true)
	_drive(driver, command, 60)
	_check(command.steer == -1.0, "the same key can take over a second time")
	_let_go()

	var raw := DriveCommand.new()
	driver.read_raw(raw)
	_check(raw.steer == 0.0 and absf(raw.throttle - InputSetup.wheel_throttle()) < 0.001, "F3 meters use the same merge rule")


func _check_shift() -> void:
	var driver := PlayerDriver.new()
	var command := DriveCommand.new()
	driver.shift(1)
	driver.shift(1)
	_drive(driver, command, 1)
	_check(command.shift == 2, "two presses in one tick shift twice")
	_drive(driver, command, 1)
	_check(command.shift == 0, "a press shifts once")
	driver.shift(-1)
	driver.let_go()
	_drive(driver, command, 1)
	_check(command.shift == 0, "a press while the controls are off is forgotten")

	var car: CarController = (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate()
	# [原本的檔位, 換幾檔, 之後的檔位]
	for row in [[1, 1, 2], [3, 2, 5], [3, -1, 2], [1, -1, 1], [-1, 1, 1], [-1, -1, 1], [8, 1, 8]]:
		car.gear = row[0]
		car.auto_gearbox = true
		car.command.shift = row[1]
		car._shift_manually()
		_check(car.gear == row[2] and not car.auto_gearbox and car.command.shift == 0, "gear %d, shift %+d: gear %d, manual" % [row[0], row[1], car.gear])
	car.free()


func _check_rumble() -> void:
	var car: CarController = (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate()
	car.speed_kmh = 200.0
	_check(GamepadRumble.strength(car) == Vector2.ZERO, "no rumble on asphalt")
	car.wheels_on_kerb = 2
	_check(GamepadRumble.strength(car).is_equal_approx(Vector2(1.2, 0.0)), "kerbs: high frequency")
	car.wheels_on_kerb = 0
	car.wheels_on_loose = 4
	_check(GamepadRumble.strength(car).is_equal_approx(Vector2(0.0, 1.2)), "grass: low frequency")
	car.wheels_on_loose = 0
	car.wheels_slipping = 2
	_check(GamepadRumble.strength(car).is_equal_approx(Vector2(0.0, 0.16)), "wheelspin: low frequency")
	car.command.brake = 1.0
	_check(GamepadRumble.strength(car).is_equal_approx(Vector2(0.3, 0.0)), "lock-up: high frequency")
	car.speed_kmh = 10.0
	_check(GamepadRumble.strength(car) == Vector2.ZERO, "no rumble when almost stopped")
	car.free()

	InputScript.plug_in("gamepad")
	var driver := PlayerDriver.new()
	var command := DriveCommand.new()
	_check(driver.gamepad_in_use() == -1, "no gamepad in use before it steers")
	InputScript.send_axis(InputScript.PAD, JOY_AXIS_LEFT_X, 0.8)
	_drive(driver, command, 1)
	_check(driver.gamepad_in_use() == InputScript.PAD, "the gamepad that steers is the one that rumbles")
	_let_go()


func _check_race() -> void:
	LapRecords.save_path = "user://player_driver_check_lap_records.cfg"
	GameState.race_settings = RaceSettings.practice()
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	InputScript.plug_in("keyboard")
	var race: Race = (load("res://scenes/race.tscn") as PackedScene).instantiate()
	add_child(race)
	InputScript.send_key(KEY_E, true)
	InputScript.send_key(KEY_E, false)
	race.begin()
	InputScript.send_key(KEY_W, true)
	InputScript.send_key(KEY_A, true)
	for i in 60:
		await get_tree().physics_frame
	var car := race.car
	_check(car.gear == 1 and car.auto_gearbox, "shifting before the session starts does nothing")
	_check(car.command.throttle == 1.0 and car.command.steer < -0.9 and car.steer_angle < 0.0, "keys reach the car in a race")
	InputScript.send_key(KEY_E, true)
	InputScript.send_key(KEY_E, false)
	for i in 3:
		await get_tree().physics_frame
	_check(car.gear == 2 and not car.auto_gearbox, "E shifts up and switches to manual")
	_let_go()
	race.queue_free()
	await get_tree().process_frame
