class_name InputScript
extends RefCounted
## 固定的一串原始輸入（真的按鍵、手把、方向盤、觸控事件），給 player_driver_check 重播。
## tests/data/driver_input_trace.json 是 #38 改動前的 DriverInput 收到同一串輸入時的指令。

const TICK := 1.0 / 120.0
const TICKS := 360
## 每幾個物理步記一次
const SAMPLE := 6
const PAD := 0
const WHEEL := 7
const STEER_AXIS := 0
const THROTTLE_AXIS := 2
const BRAKE_AXIS := 5

## 情境名 -> [[第幾步, 種類, 參數…]]
const SCENARIOS := {
	"keyboard": [
		[0, &"key", KEY_W, true], [40, &"key", KEY_A, true], [70, &"key", KEY_A, false], [90, &"key", KEY_RIGHT, true],
		[110, &"key", KEY_A, true], [130, &"key", KEY_RIGHT, false], [170, &"key", KEY_W, false], [172, &"key", KEY_S, true],
		[200, &"key", KEY_A, false], [230, &"key", KEY_S, false], [235, &"key", KEY_UP, true], [245, &"key", KEY_UP, false],
		[250, &"key", KEY_UP, true], [300, &"key", KEY_D, true], [340, &"key", KEY_D, false],
	],
	"gamepad": [
		[0, &"axis", PAD, JOY_AXIS_TRIGGER_RIGHT, 0.8], [20, &"axis", PAD, JOY_AXIS_LEFT_X, -0.5], [60, &"axis", PAD, JOY_AXIS_LEFT_X, -1.0],
		[90, &"axis", PAD, JOY_AXIS_LEFT_X, 0.25], [120, &"axis", PAD, JOY_AXIS_LEFT_X, 0.05], [150, &"axis", PAD, JOY_AXIS_TRIGGER_RIGHT, 0.02],
		[155, &"axis", PAD, JOY_AXIS_TRIGGER_LEFT, 0.6], [180, &"axis", PAD, JOY_AXIS_LEFT_X, 0.9], [220, &"axis", PAD, JOY_AXIS_TRIGGER_LEFT, 0.0],
		[230, &"axis", PAD, JOY_AXIS_LEFT_X, 0.0], [240, &"button", PAD, JOY_BUTTON_DPAD_LEFT, true], [280, &"button", PAD, JOY_BUTTON_DPAD_LEFT, false],
		[290, &"axis", PAD, JOY_AXIS_TRIGGER_RIGHT, 1.0], [320, &"axis", PAD, JOY_AXIS_TRIGGER_RIGHT, 0.4],
	],
	"gamepad_button_throttle": [
		[0, &"button", PAD, JOY_BUTTON_A, true], [60, &"axis", PAD, JOY_AXIS_LEFT_X, 0.7], [100, &"button", PAD, JOY_BUTTON_A, false],
		[140, &"button", PAD, JOY_BUTTON_A, true], [150, &"button", PAD, JOY_BUTTON_A, false], [200, &"axis", PAD, JOY_AXIS_LEFT_X, 0.0],
	],
	"wheel": [
		[0, &"axis", WHEEL, STEER_AXIS, 0.1], [20, &"axis", WHEEL, THROTTLE_AXIS, -0.2], [60, &"axis", WHEEL, THROTTLE_AXIS, -1.0],
		[80, &"axis", WHEEL, STEER_AXIS, -0.3], [140, &"axis", WHEEL, STEER_AXIS, 0.02], [170, &"axis", WHEEL, THROTTLE_AXIS, 1.0],
		[180, &"axis", WHEEL, BRAKE_AXIS, -0.6], [220, &"axis", WHEEL, STEER_AXIS, 0.5], [260, &"axis", WHEEL, BRAKE_AXIS, 1.0],
		[270, &"axis", WHEEL, STEER_AXIS, 0.0],
	],
	"touch": [
		[0, &"touch", &"accelerate", true], [30, &"touch", &"steer", true], [35, &"drag", 0.4], [60, &"drag", 1.0], [100, &"drag", 0.5],
		[130, &"drag", -0.7], [170, &"touch", &"steer", false], [200, &"touch", &"accelerate", false], [205, &"touch", &"brake", true],
		[260, &"touch", &"brake", false], [270, &"touch", &"accelerate", true],
	],
}

var touch: TouchControls
var _steer_at := Vector2.ZERO


## 第 tick 步的車速：每個情境都從 0 加到 300 km/h 再降回來。
static func speed_kmh(tick: int) -> float:
	return 300.0 * sin(PI * tick / TICKS)


## 接上假的手把和方向盤，套用固定的校正。
static func plug_in(scenario: String) -> void:
	InputSetup.gamepad_bindings = GamepadBindings.new(InputSetup._default_gamepad_bindings(), "user://input_script_bindings.cfg")
	if scenario == "gamepad_button_throttle":
		InputSetup.gamepad_bindings.assign(&"accelerate", "b0")
	var p := WheelProfile.new()
	p.calibrated = true
	p.throttle_axis = THROTTLE_AXIS
	p.throttle_rest = 1.0
	p.throttle_full = -1.0
	p.brake_axis = BRAKE_AXIS
	p.brake_rest = 1.0
	p.brake_full = -1.0
	InputSetup.wheel_profile = p
	InputSetup.set_device_kind(PAD, InputSetup.JOYPAD)
	if scenario == "wheel":
		InputSetup.set_device_kind(WHEEL, InputSetup.WHEEL)
	else:
		InputSetup._kinds.erase(WHEEL)
		InputSetup.wheel_device = -1
		InputSetup.register_actions()
	for it in [[STEER_AXIS, 0.0], [THROTTLE_AXIS, 1.0], [BRAKE_AXIS, 1.0]]:
		send_axis(WHEEL, it[0], it[1])


## 送出排在這一步的事件。
func play(scenario: String, tick: int) -> void:
	for e: Array in SCENARIOS[scenario]:
		if e[0] != tick:
			continue
		match e[1]:
			&"key":
				send_key(e[2], e[3])
			&"axis":
				send_axis(e[2], e[3], e[4])
			&"button":
				send_button(e[2], e[3], e[4])
			&"touch":
				_send_touch(e[2], e[3])
			&"drag":
				var ev := InputEventScreenDrag.new()
				ev.index = 0
				ev.position = _steer_at + Vector2(TouchControls.STEER_RANGE * e[2], 0.0)
				touch._input(ev)


static func send_key(key: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.keycode = key
	ev.pressed = pressed
	_send(ev)


static func send_axis(device: int, axis: int, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis as JoyAxis
	ev.axis_value = value
	_send(ev)


static func send_button(device: int, button: int, pressed: bool) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = device
	ev.button_index = button as JoyButton
	ev.pressed = pressed
	ev.pressure = 1.0 if pressed else 0.0
	_send(ev)


static func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _send_touch(what: StringName, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = {&"steer": 0, &"accelerate": 1, &"brake": 2}[what]
	ev.pressed = pressed
	if what == &"steer":
		_steer_at = touch._steer_zone().get_center()
		ev.position = _steer_at
	else:
		ev.position = (touch._pedal_rects()[what] as Rect2).get_center()
	touch._input(ev)
