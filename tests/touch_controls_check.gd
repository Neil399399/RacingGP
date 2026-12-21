extends Node
## Checks the iPad touch controls (multi-touch steer + pedals, pause menu) without a device.
## Usage: godot --headless res://tests/touch_controls_check.tscn

var _actions: Array[StringName] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var tc := TouchControls.new()
	add_child(tc)
	await get_tree().process_frame
	var ok := true
	var pedals: Dictionary = tc._pedal_rects()
	var zone: Rect2 = tc._steer_zone()
	var steer_at := zone.get_center()

	# Finger 0 on the steer pad, finger 1 on throttle at the same time
	_touch(tc, 0, steer_at, true)
	_touch(tc, 1, (pedals[&"accelerate"] as Rect2).get_center(), true)
	ok = _check(ok, Input.get_action_strength(&"accelerate") == 1.0, "throttle held")
	ok = _check(ok, Input.get_axis(&"steer_left", &"steer_right") == 0.0, "steer centred on touch-down")
	_drag(tc, 0, steer_at + Vector2(TouchControls.STEER_RANGE * 0.5, 30))
	ok = _check(ok, is_equal_approx(Input.get_axis(&"steer_left", &"steer_right"), 0.5), "half right steer")
	_drag(tc, 0, steer_at - Vector2(TouchControls.STEER_RANGE * 3.0, 0))
	ok = _check(ok, is_equal_approx(Input.get_axis(&"steer_left", &"steer_right"), -1.0), "full left steer (clamped)")
	_touch(tc, 2, (pedals[&"brake"] as Rect2).get_center(), true)
	ok = _check(ok, Input.get_action_strength(&"brake") == 1.0, "brake with third finger")
	_touch(tc, 1, Vector2.ZERO, false)
	_touch(tc, 2, Vector2.ZERO, false)
	_touch(tc, 0, Vector2.ZERO, false)
	ok = _check(ok, Input.get_action_strength(&"accelerate") == 0.0 and Input.get_action_strength(&"brake") == 0.0, "pedals released")
	ok = _check(ok, Input.get_axis(&"steer_left", &"steer_right") == 0.0, "steer released")

	# Side button sends the pause action
	var btn: Array = tc._side_buttons()[0]
	ok = _check(ok, btn[0] == &"pause", "first side button is pause")
	var cam: Array = tc._side_buttons()[1]
	_touch(tc, 5, (cam[2] as Rect2).get_center(), true)
	_touch(tc, 5, Vector2.ZERO, false)
	await get_tree().process_frame
	ok = _check(ok, _actions.has(cam[0]), "side button tap sends %s" % cam[0])

	# While paused, the touch layer hides and ignores touches (the HUD's PauseMenu takes taps)
	get_tree().paused = true
	await get_tree().process_frame
	_actions.clear()
	_touch(tc, 3, (pedals[&"accelerate"] as Rect2).get_center(), true)
	ok = _check(ok, Input.get_action_strength(&"accelerate") == 0.0, "pedals ignored while paused")
	_touch(tc, 3, Vector2.ZERO, false)
	_touch(tc, 4, (btn[2] as Rect2).get_center(), true)
	_touch(tc, 4, Vector2.ZERO, false)
	await get_tree().process_frame
	ok = _check(ok, _actions.is_empty(), "side buttons ignored while paused")
	ok = _check(ok, not tc._root.visible, "touch layer hidden behind the pause menu")
	get_tree().paused = false
	await get_tree().process_frame
	ok = _check(ok, tc._root.visible, "touch layer back after resume")

	print("TOUCH CONTROLS CHECK: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


func _input(event: InputEvent) -> void:
	if event is InputEventAction and event.pressed:
		_actions.append(event.action)


func _touch(tc: TouchControls, index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = pos
	ev.pressed = pressed
	tc._input(ev)


func _drag(tc: TouchControls, index: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = pos
	tc._input(ev)


func _check(ok: bool, cond: bool, what: String) -> bool:
	print(("  ok   " if cond else "  FAIL ") + what)
	return ok and cond
