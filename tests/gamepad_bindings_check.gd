extends Node
## Headless 測試：手把按鍵對應（F3 → 手把按鍵）：重新指定、互換、存檔、扳機當按鈕只觸發一次、選單鍵不受影響。
## 用法：godot --headless res://tests/gamepad_bindings_check.tscn
## 存到另一個檔案，不會動到玩家自己的設定。

const JOY := 0
const WHEEL_DEV := 5
const TEST_PATH := "user://gamepad_bindings_test.cfg"

var _fail := 0
var _shifts := 0


func _ready() -> void:
	_run.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"gear_up"):
		_shifts += 1


func _check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		_fail += 1


func _frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame


func _button(idx: int, pressed: bool, dev := JOY) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = dev
	ev.button_index = idx as JoyButton
	ev.pressed = pressed
	ev.pressure = 1.0 if pressed else 0.0
	Input.parse_input_event(ev)
	await _frames()


func _tap(idx: int, dev := JOY) -> void:
	await _button(idx, true, dev)
	await _button(idx, false, dev)


func _axis(axis: int, v: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = JOY
	ev.axis = axis as JoyAxis
	ev.axis_value = v
	Input.parse_input_event(ev)
	await _frames()


func _key(k: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
	await _frames()


func _codes(action: StringName) -> Array:
	return InputSetup.gamepad_bindings.codes(action)


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	var defaults := InputSetup._default_gamepad_bindings()
	InputSetup.gamepad_bindings = GamepadBindings.new(defaults, TEST_PATH)
	InputSetup.set_device_kind(JOY, &"joypad")
	InputSetup.set_device_kind(WHEEL_DEV, &"wheel")
	_check(defaults.size() == GamepadBindings.ACTIONS.size(), "every listed action exists in InputSetup")
	_check(_codes(&"accelerate") == ["a5+"] and _codes(&"gear_up") == ["b10"], "defaults: RT throttle, RB shift up")

	InputSetup.open_controller_setup()
	await _frames()
	var overlay: Node = InputSetup._overlay
	overlay._bindings_button.grab_focus()
	await _tap(JOY_BUTTON_A)
	var page: GamepadBindingsPanel = overlay._bindings_page
	_check(page.visible and not overlay._main_page.visible, "A on GAMEPAD BUTTONS opens the page")
	_check(page.rows[&"accelerate"].has_focus(), "first action is focused")
	await _tap(JOY_BUTTON_DPAD_UP)
	_check(page.reset_button.has_focus() or page.back_button.has_focus(), "focus wraps inside the page")
	await _tap(JOY_BUTTON_DPAD_DOWN)

	# 只用手把：選「升檔」按 A，再按 X（原本是切換驅動）→ 互換
	page.rows[&"gear_up"].grab_focus()
	await _tap(JOY_BUTTON_A)
	_check(page.is_listening(), "A on a row starts listening")
	await _tap(JOY_BUTTON_X, WHEEL_DEV)
	_check(page.is_listening(), "wheel buttons are ignored")
	await _tap(JOY_BUTTON_X)
	_check(_codes(&"gear_up") == ["b2"] and _codes(&"toggle_drivetrain") == ["b10"], "taken button swaps (%s / %s)" % [_codes(&"gear_up"), _codes(&"toggle_drivetrain")])
	_check(not page.is_listening() and page.rows[&"gear_up"].has_focus(), "listening ends, focus stays")

	# 指定成 A / B / 搖桿方向時，那次輸入不能同時操作選單
	page.listen(&"toggle_line")
	await _tap(JOY_BUTTON_A)
	_check(_codes(&"toggle_line") == ["b0"] and not page.is_listening(), "A can be assigned without re-triggering the row")
	page.listen(&"toggle_hud")
	await _tap(JOY_BUTTON_B)
	_check(_codes(&"toggle_hud") == ["b1"] and page.visible, "B can be assigned without closing the page")
	page.listen(&"accelerate")
	await _axis(JOY_AXIS_RIGHT_Y, -0.4)
	_check(page.is_listening(), "small stick movement is ignored")
	await _axis(JOY_AXIS_RIGHT_Y, -0.9)
	await _axis(JOY_AXIS_RIGHT_Y, 0.0)
	_check(_codes(&"accelerate") == ["a3-"], "stick direction can be assigned (%s)" % str(_codes(&"accelerate")))
	page.listen(&"steer_left")
	await _axis(JOY_AXIS_LEFT_X, -1.0)
	await _axis(JOY_AXIS_LEFT_X, -0.9)
	_check(page.rows[&"gear_up"].has_focus(), "held stick does not move the focus after assigning")
	await _axis(JOY_AXIS_LEFT_X, 0.0)
	page.listen(&"gear_down")
	await _key(KEY_ESCAPE)
	_check(not page.is_listening() and page.visible and _codes(&"gear_down") == ["b9"], "ESC cancels listening only")
	page.listen(&"gear_down")
	await _key(KEY_DELETE)
	_check(_codes(&"gear_down").is_empty(), "DELETE clears")
	page.listen(&"gear_down")
	page._time_left = 0.01
	await _frames()
	_check(not page.is_listening(), "listening times out")
	page.listen(&"gear_up")
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 0.9)
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_check(_codes(&"gear_up") == ["a5+"], "trigger assigned to shift up")
	_check(_shifts == 0, "nothing leaks to the game while the page is open")

	# 重新讀檔
	var again := GamepadBindings.new(defaults, TEST_PATH)
	_check(again._map == InputSetup.gamepad_bindings._map, "mapping survives a restart")

	await _tap(JOY_BUTTON_B)
	_check(not page.visible and InputSetup.is_controller_setup_open(), "B goes back to the controller page")
	await _key(KEY_ESCAPE)
	_check(not InputSetup.is_controller_setup_open(), "ESC closes the setup")

	# 遊戲中
	for v in [0.2, 0.5, 0.6, 0.8, 1.0, 0.7, 0.45, 0.55, 0.9]:
		await _axis(JOY_AXIS_TRIGGER_RIGHT, v)
	_check(_shifts == 1, "one trigger pull = one shift (%d)" % _shifts)
	_check(Input.get_action_strength(&"accelerate") == 0.0, "old throttle trigger no longer accelerates")
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_check(_shifts == 2, "second pull shifts again (%d)" % _shifts)
	await _axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await _axis(JOY_AXIS_RIGHT_Y, -1.0)
	_check(Input.get_action_strength(&"accelerate") > 0.95, "new throttle is analog")
	await _axis(JOY_AXIS_RIGHT_Y, 0.0)
	await _key(KEY_E)
	_check(_shifts == 3, "keyboard still works")

	# 按鍵當油門：漸進踩下
	InputSetup.gamepad_bindings.assign(&"accelerate", "b3")
	InputSetup.apply_gamepad_bindings()
	await _button(JOY_BUTTON_Y, true)
	var command := DriveCommand.new()
	PlayerDriver.new().drive(command, 0.016, 50.0, load("res://resources/cars/f1_car_setup.tres"))
	_check(command.throttle > 0.0 and command.throttle < 0.2, "button throttle ramps up (%.2f)" % command.throttle)
	await _button(JOY_BUTTON_Y, false)

	# 損壞的存檔
	var cfg := ConfigFile.new()
	cfg.set_value("gamepad", "pause", PackedStringArray(["zz", "b999", "b4"]))
	cfg.set_value("gamepad", "nope", PackedStringArray(["b1"]))
	cfg.set_value("gamepad", "brake", 3)
	cfg.save(TEST_PATH)
	var bad := GamepadBindings.new(defaults, TEST_PATH)
	_check(bad.codes(&"pause") == ["b4"] and bad.codes(&"brake") == ["a4+"] and not bad.has(&"nope"), "bad entries in the file are skipped")

	InputSetup.gamepad_bindings.reset()
	InputSetup.apply_gamepad_bindings()
	_check(InputSetup.gamepad_bindings.is_default() and InputMap.action_get_events(&"gear_up").size() == 2, "restore defaults")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PATH))
	print("RESULT: %s (%d failed)" % ["OK" if _fail == 0 else "FAILED", _fail])
	get_tree().quit(1 if _fail > 0 else 0)
