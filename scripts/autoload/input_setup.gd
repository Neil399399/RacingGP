extends Node
## 在啟動時以程式碼註冊所有 InputMap 動作（鍵盤 + 遊戲手把 / 方向盤），
## 不依賴 project.godot 裡手動設定的 input 區段，方便版本控管與執行期重設。

signal device_changed(kind: StringName)
signal settings_changed

const SETTINGS_PATH := "res://resources/input/input_settings.tres"

const KEYBOARD := &"keyboard"
const JOYPAD := &"joypad"

const STEER_ACTIONS := [&"steer_left", &"steer_right"]
const PEDAL_ACTIONS := [&"accelerate", &"brake"]

var settings: InputSettings
var last_device: StringName = KEYBOARD


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	settings = load(SETTINGS_PATH) as InputSettings
	if settings == null:
		settings = InputSettings.new()
	register_actions()


func register_actions() -> void:
	var s := settings.steer_deadzone
	var p := settings.pedal_deadzone
	# 駕駛（類比）
	_define(&"accelerate", p, [KEY_W, KEY_UP], [], [[JOY_AXIS_TRIGGER_RIGHT, 1.0]])
	_define(&"brake", p, [KEY_S, KEY_DOWN], [], [[JOY_AXIS_TRIGGER_LEFT, 1.0]])
	_define(&"steer_left", s, [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]])
	_define(&"steer_right", s, [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]])
	# 變速箱
	_define(&"gear_up", 0.5, [KEY_E], [JOY_BUTTON_RIGHT_SHOULDER], [])
	_define(&"gear_down", 0.5, [KEY_Q], [JOY_BUTTON_LEFT_SHOULDER], [])
	_define(&"toggle_gearbox", 0.5, [KEY_M], [JOY_BUTTON_LEFT_STICK], [])
	# 功能
	_define(&"toggle_drivetrain", 0.5, [KEY_X], [JOY_BUTTON_X], [])
	_define(&"toggle_camera", 0.5, [KEY_C], [JOY_BUTTON_Y], [])
	_define(&"reset_car", 0.5, [KEY_R], [JOY_BUTTON_BACK], [])
	_define(&"pause", 0.5, [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START], [])
	_define(&"back_to_menu", 0.5, [KEY_BACKSPACE], [JOY_BUTTON_B], [])
	_define(&"toggle_line", 0.5, [KEY_L], [], [])
	_define(&"toggle_hud", 0.5, [KEY_H], [], [])
	_define(&"toggle_language", 0.5, [KEY_F2], [], [])
	# 電子設定面板（TC / 煞車平衡 / 死區）
	_define(&"elec_next_tab", 0.5, [KEY_TAB], [JOY_BUTTON_RIGHT_STICK], [])
	_define(&"elec_decrease", 0.5, [KEY_BRACKETLEFT, KEY_MINUS], [JOY_BUTTON_DPAD_DOWN], [])
	_define(&"elec_increase", 0.5, [KEY_BRACKETRIGHT, KEY_EQUAL], [JOY_BUTTON_DPAD_UP], [])


## 執行期調整轉向死區（會同步更新 InputMap）。
func set_steer_deadzone(value: float) -> void:
	settings.steer_deadzone = clampf(value, 0.0, 0.5)
	for action in STEER_ACTIONS:
		InputMap.action_set_deadzone(action, settings.steer_deadzone)
	settings_changed.emit()


func set_pedal_deadzone(value: float) -> void:
	settings.pedal_deadzone = clampf(value, 0.0, 0.5)
	for action in PEDAL_ACTIONS:
		InputMap.action_set_deadzone(action, settings.pedal_deadzone)
	settings_changed.emit()


func is_using_joypad() -> bool:
	return last_device == JOYPAD


func _input(event: InputEvent) -> void:
	var kind := last_device
	if event is InputEventKey:
		kind = KEYBOARD
	elif event is InputEventJoypadButton:
		kind = JOYPAD
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.3:
		kind = JOYPAD
	if kind != last_device:
		last_device = kind
		device_changed.emit(kind)


func _define(action: StringName, deadzone: float, keys: Array, buttons: Array, axes: Array) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, deadzone)
	for key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key  # 用實體按鍵位置，非 QWERTY 鍵盤也能用 WASD
		InputMap.action_add_event(action, ev)
	for button in buttons:
		var jb := InputEventJoypadButton.new()
		jb.button_index = button
		jb.device = -1  # 所有裝置
		InputMap.action_add_event(action, jb)
	for axis_def in axes:
		var jm := InputEventJoypadMotion.new()
		jm.axis = axis_def[0]
		jm.axis_value = axis_def[1]
		jm.device = -1
		InputMap.action_add_event(action, jm)
