extends Check
## Headless 測試：選車畫面的輪胎和比賽設定的 StepperRow，←→ 每次該動幾格。
## 搖桿推一次會送出一連串事件，只能動一格，回中後再推才動下一格；十字鍵按一次一格；鍵盤按住會連續跳。
## 用法：godot --headless res://tests/menu_step_check.tscn

const PAD := 0
const PUSH: Array[float] = [0.3, 0.6, 0.8, 1.0, 0.9, 1.0]  ## 一次推桿依序送出的數值

var _value: Callable  ## 目前畫面上的值
var _seen := []       ## 值每變一次就記一筆；只看最後的值會漏掉「轉一圈又回到原位」


func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	await frames(2)
	var now: Variant = _value.call()
	if now != _seen[-1]:
		_seen.append(now)


func _stick(value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = PAD
	ev.axis = JOY_AXIS_LEFT_X
	ev.axis_value = value
	await _send(ev)


func _push(direction: float) -> void:
	for v in PUSH:
		await _stick(v * direction)


func _dpad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = PAD
		ev.button_index = button
		ev.pressed = pressed
		await _send(ev)


func _key(key: Key, pressed: bool, echo := false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = pressed
	ev.echo = echo
	await _send(ev)


## right / left：從 start 往右、往左一格的值。
func _check_steps(what: String, value: Callable, start: Variant, right: Variant, left: Variant) -> void:
	_value = value
	_seen = [value.call()]
	expect(_seen == [start], "%s starts at %s" % [what, start])
	await _push(1.0)
	expect(_seen == [start, right], "%s: one push of the stick moves one step %s" % [what, _seen])
	await _stick(0.0)
	await _push(-1.0)
	expect(_seen == [start, right, start], "%s: pushing back after centring moves one step back %s" % [what, _seen])
	await _stick(0.0)
	await _push(-1.0)
	expect(_seen == [start, right, start, left], "%s: pushing the same way again moves one more %s" % [what, _seen])
	await _stick(0.0)

	_seen = [value.call()]
	await _dpad(JOY_BUTTON_DPAD_RIGHT)
	await _dpad(JOY_BUTTON_DPAD_RIGHT)
	await _dpad(JOY_BUTTON_DPAD_LEFT)
	expect(_seen == [left, start, right, start], "%s: each D-pad press moves one step %s" % [what, _seen])

	_seen = [value.call()]
	await _key(KEY_RIGHT, true)
	await _key(KEY_RIGHT, true, true)
	await _key(KEY_RIGHT, true, true)
	await _key(KEY_RIGHT, false)
	expect(_seen.size() == 4, "%s: holding the arrow key keeps stepping %s" % [what, _seen])


func _run() -> void:
	InputSetup.set_device_kind(PAD, InputSetup.JOYPAD)
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")

	var cars: Control = load("res://scenes/menu/car_select.tscn").instantiate()
	add_child(cars)
	await frames(2)
	cars._select_tyre(1)
	await _check_steps("tyre", func() -> int: return cars._tyre_index, 1, 2, 0)
	cars.queue_free()
	await frames(2)

	var setup: Control = load("res://scenes/menu/race_setup.tscn").instantiate()
	add_child(setup)
	await frames(2)
	setup.settings.opponents = 5
	setup.settings.contact = true
	setup._refresh()
	await _check_steps("opponents", func() -> int: return setup.settings.opponents, 5, 6, 4)
	for r: StepperRow in setup.rows:
		if r.id == &"contact":
			r.grab_focus()
	setup.settings.contact = true
	await _check_steps("contact", func() -> bool: return setup.settings.contact, true, false, false)
	setup.queue_free()
	await frames(2)
