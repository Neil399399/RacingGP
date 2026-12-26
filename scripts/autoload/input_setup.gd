extends Node
## 在啟動時以程式碼註冊所有 InputMap 動作（鍵盤 + 遊戲手把 + 方向盤），
## 不依賴 project.godot 裡手動設定的 input 區段，方便版本控管與執行期重設。
##
## 裝置分兩類：
## - 手把（Xbox / PlayStation / Switch Pro…）：SDL 有標準對應，按鍵與軸用 JOY_BUTTON_* / JOY_AXIS_*。
## - 方向盤（Logitech G923 / G29 / G920、Thrustmaster、Fanatec…）：沒有標準對應，
##   軸與按鍵編號依驅動而定，所以轉向 / 踏板直接讀原始軸值，再用 WheelProfile（校正結果）換算。
## 手把的按鍵綁定「只綁到手把裝置」，避免方向盤的踏板軸（放開時常是 ±1）被誤認成扳機或搖桿。
## 手把按鍵可在 F3 → 手把按鍵 重新指定（GamepadBindings）；ACTIONS 裡的是預設值。
## F3 在任何畫面都能開啟控制器設定（校正方向盤、轉向角度、震動、手把按鍵）。
## last_device 只用來決定畫面上顯示哪種裝置的按鍵提示；開車時各裝置怎麼合併見 PlayerDriver。

signal device_changed(kind: StringName)
signal settings_changed
signal joypads_changed

const SETTINGS_PATH := "res://resources/input/input_settings.tres"
const SAVE_FILE := "settings.cfg"
## 停止調整幾秒後才寫檔：電控面板在比賽中一格一格調，不必每按一次就寫一次。
const SAVE_DELAY := 1.0
const CONTROLLER_SETUP_SCRIPT := "res://scripts/ui/controller_setup.gd"

const KEYBOARD := &"keyboard"
const JOYPAD := &"joypad"
const WHEEL := &"wheel"

const STEER_ACTIONS := [&"steer_left", &"steer_right"]
const PEDAL_ACTIONS := [&"accelerate", &"brake"]

## 名稱含這些字就當成方向盤（小寫比對）。
const WHEEL_NAME_HINTS := [
	"wheel", "g923", "g920", "g29", "g27", "g25", "driving force", "logitech racing",
	"thrustmaster", "t300", "t150", "tmx", "t248", "t-gt", "fanatec", "clubsport", "csl",
	"moza", "simucube", "simagic", "cammus", "asetek", "pxn",
]

const MAX_AXES := 10  # JOY_AXIS_MAX

## 扳機 / 搖桿當按鈕用時的按下 / 放開門檻（有落差，停在中間不會抖動連按）。
const AXIS_BUTTON_PRESS := 0.5
const AXIS_BUTTON_RELEASE := 0.35

## 動作表：[動作, 死區種類(steer/pedal/button), 鍵盤, 手把按鍵, 手把軸 [[axis, 方向]]]
const ACTIONS := [
	# 駕駛（類比）
	[&"accelerate", &"pedal", [KEY_W, KEY_UP], [], [[JOY_AXIS_TRIGGER_RIGHT, 1.0]]],
	[&"brake", &"pedal", [KEY_S, KEY_DOWN], [], [[JOY_AXIS_TRIGGER_LEFT, 1.0]]],
	[&"steer_left", &"steer", [KEY_A, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT], [[JOY_AXIS_LEFT_X, -1.0]]],
	[&"steer_right", &"steer", [KEY_D, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT], [[JOY_AXIS_LEFT_X, 1.0]]],
	# 變速箱
	[&"gear_up", &"button", [KEY_E], [JOY_BUTTON_RIGHT_SHOULDER], []],
	[&"gear_down", &"button", [KEY_Q], [JOY_BUTTON_LEFT_SHOULDER], []],
	[&"toggle_gearbox", &"button", [KEY_M], [JOY_BUTTON_LEFT_STICK], []],
	[&"straight_mode", &"button", [KEY_SPACE], [JOY_BUTTON_A], []],
	[&"overtake", &"button", [KEY_F], [JOY_BUTTON_B], []],
	# 功能
	[&"toggle_drivetrain", &"button", [KEY_X], [JOY_BUTTON_X], []],
	[&"toggle_camera", &"button", [KEY_C], [JOY_BUTTON_Y], []],
	[&"reset_car", &"button", [KEY_R], [JOY_BUTTON_BACK], []],
	[&"pause", &"button", [KEY_ESCAPE, KEY_P], [JOY_BUTTON_START], []],
	[&"back_to_menu", &"button", [KEY_BACKSPACE], [JOY_BUTTON_B], []],
	[&"restart_race", &"button", [KEY_F5], [], []],
	[&"toggle_line", &"button", [KEY_L], [], []],
	[&"toggle_hud", &"button", [KEY_H], [], []],
	[&"toggle_language", &"button", [KEY_F2], [], []],
	[&"controller_setup", &"button", [KEY_F3], [], []],
	# 電子設定面板（TC / 煞車平衡 / 死區）
	[&"elec_next_tab", &"button", [KEY_TAB], [JOY_BUTTON_RIGHT_STICK], []],
	[&"elec_decrease", &"button", [KEY_BRACKETLEFT, KEY_MINUS], [JOY_BUTTON_DPAD_DOWN], []],
	[&"elec_increase", &"button", [KEY_BRACKETRIGHT, KEY_EQUAL], [JOY_BUTTON_DPAD_UP], []],
]

## 方向盤上可以綁定的動作（校正精靈依序詢問）。
const WHEEL_BUTTON_ACTIONS := [&"gear_up", &"gear_down", &"straight_mode", &"overtake", &"toggle_camera", &"reset_car", &"pause"]

var settings: InputSettings
var wheel_profile: WheelProfile
var gamepad_bindings: GamepadBindings
var last_device: StringName = KEYBOARD
var last_joy_device := -1
## 目前使用的方向盤裝置編號，-1 = 沒有。
var wheel_device := -1

var _kinds := {}            ## device id -> JOYPAD / WHEEL
var _axis_cache := {}       ## Vector2i(device, axis) -> float
var _ui_joy_templates := {} ## ui_* 動作原本綁在「所有裝置」的手把按鍵
var _ui_sticks := []         ## [ui_* 動作, 軸, 方向]：操作選單的搖桿，見 _navigate_with_stick
var _ui_stick_down := {}     ## [動作, 裝置] -> true，目前推著的
var _overlay: Node
var _save_timer := Timer.new()  ## 還在跑 = 有改過的設定還沒寫檔
var _axis_buttons := []      ## [動作, 裝置, 輸入]：綁在扳機 / 搖桿上的開關類動作
var _axis_down := {}         ## [動作, 裝置] -> true，目前按著的


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_save_timer.one_shot = true
	_save_timer.ignore_time_scale = true
	_save_timer.timeout.connect(_save_settings)
	add_child(_save_timer)
	_capture_ui_templates()
	load_saved()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)


## 離開遊戲（或 iPad 切到背景，之後可能直接被系統關掉）時，把還沒寫的設定寫進去。
func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_APPLICATION_PAUSED:
		if not _save_timer.is_stopped():
			_save_settings()


## 讀玩家的震動強度、轉向死區、方向盤校正與手把按鍵，並套用。
func load_saved() -> void:
	_load_settings()  # 要在 register_actions() 之前，轉向動作的死區在那裡設定
	wheel_profile = WheelProfile.load_saved()
	gamepad_bindings = GamepadBindings.new(_default_gamepad_bindings())
	_scan_joypads()
	register_actions()


## 預設值來自 input_settings.tres，玩家調過的值蓋上去。
func _load_settings() -> void:
	_save_timer.stop()
	var defaults := load(SETTINGS_PATH) as InputSettings
	settings = defaults.duplicate() if defaults else InputSettings.new()
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	settings.steer_deadzone = _saved_number(cfg, "steer_deadzone", settings.steer_deadzone, 0.5)
	settings.rumble_strength = _saved_number(cfg, "rumble_strength", settings.rumble_strength, 1.0)


func _saved_number(cfg: ConfigFile, key: String, default: float, highest: float) -> float:
	var v: Variant = cfg.get_value("input", key, default)
	return clampf(v, 0.0, highest) if v is float or v is int else default


func _save_settings() -> void:
	_save_timer.stop()
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	cfg.set_value("input", "steer_deadzone", settings.steer_deadzone)
	cfg.set_value("input", "rumble_strength", settings.rumble_strength)
	cfg.save(SaveFolder.file(SAVE_FILE))


func register_actions() -> void:
	_axis_buttons.clear()
	_axis_down.clear()
	_ui_stick_down.clear()
	for a in ACTIONS:
		var action: StringName = a[0]
		var dz := 0.5
		match a[1]:
			&"steer":
				dz = settings.steer_deadzone
			&"pedal":
				dz = settings.pedal_deadzone
		var codes := gamepad_bindings.codes(action) if gamepad_bindings.has(action) else _codes_from_def(a)
		_define(action, dz, a[2], codes, a[1] == &"button")
	_rebind_ui_actions()


# --- 裝置 -------------------------------------------------------------------

func joypad_kind(device: int) -> StringName:
	return _kinds.get(device, JOYPAD)


func is_wheel_name(joy_name: String) -> bool:
	var n := joy_name.to_lower()
	if wheel_profile and wheel_profile.device_name != "" and n == wheel_profile.device_name.to_lower():
		return true
	for hint in WHEEL_NAME_HINTS:
		if n.contains(hint):
			return true
	return false


## 手動把某個裝置當成方向盤（名稱判斷不到的時候由控制器設定畫面呼叫）。
func set_device_kind(device: int, kind: StringName) -> void:
	_kinds[device] = kind
	if kind == WHEEL:
		wheel_device = device
	elif wheel_device == device:
		wheel_device = -1
		_pick_wheel()
	register_actions()
	joypads_changed.emit()


func has_wheel() -> bool:
	return wheel_device >= 0


func is_using_joypad() -> bool:
	return last_device == JOYPAD


func is_using_wheel() -> bool:
	return last_device == WHEEL and has_wheel()


func device_label(kind: StringName = last_device) -> String:
	match kind:
		WHEEL:
			return "WHEEL"
		JOYPAD:
			return "GAMEPAD"
	return "KEYBOARD"


func _scan_joypads() -> void:
	_kinds.clear()
	wheel_device = -1
	for d in Input.get_connected_joypads():
		_kinds[d] = WHEEL if is_wheel_name(Input.get_joy_name(d)) else JOYPAD
	_pick_wheel()


func _pick_wheel() -> void:
	# 優先選校正過的那支
	for d in _kinds:
		if _kinds[d] == WHEEL and Input.get_joy_name(d) == wheel_profile.device_name:
			wheel_device = d
			return
	for d in _kinds:
		if _kinds[d] == WHEEL:
			wheel_device = d
			return


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		_kinds[device] = WHEEL if is_wheel_name(Input.get_joy_name(device)) else JOYPAD
		if _kinds[device] == WHEEL and wheel_device < 0:
			wheel_device = device
	else:
		_kinds.erase(device)
		if wheel_device == device:
			wheel_device = -1
			_pick_wheel()
		if last_joy_device == device and last_device != KEYBOARD:
			last_device = KEYBOARD
			device_changed.emit(KEYBOARD)
	register_actions()
	joypads_changed.emit()


# --- 方向盤讀值 ---------------------------------------------------------------

func raw_axis(device: int, axis: int) -> float:
	var key := Vector2i(device, axis)
	if _axis_cache.has(key):
		return _axis_cache[key]
	return Input.get_joy_axis(device, axis)


func wheel_steer() -> float:
	if wheel_device < 0:
		return 0.0
	return wheel_profile.steer_from_raw(raw_axis(wheel_device, wheel_profile.steer_axis))


func wheel_throttle() -> float:
	if wheel_device < 0 or not wheel_profile.calibrated or wheel_profile.throttle_axis < 0:
		return 0.0
	var p := wheel_profile
	return p.pedal_from_raw(raw_axis(wheel_device, p.throttle_axis), p.throttle_rest, p.throttle_full)


func wheel_brake() -> float:
	if wheel_device < 0 or not wheel_profile.calibrated or wheel_profile.brake_axis < 0:
		return 0.0
	var p := wheel_profile
	return p.pedal_from_raw(raw_axis(wheel_device, p.brake_axis), p.brake_rest, p.brake_full)


func wheel_clutch() -> float:
	if wheel_device < 0 or not wheel_profile.calibrated or wheel_profile.clutch_axis < 0:
		return 0.0
	var p := wheel_profile
	return p.pedal_from_raw(raw_axis(wheel_device, p.clutch_axis), p.clutch_rest, p.clutch_full)


## 校正完成後套用新的方向盤設定並存檔。
func apply_wheel_profile(profile: WheelProfile, device: int) -> void:
	wheel_profile = profile
	if device >= 0:
		profile.device_name = Input.get_joy_name(device)
		_kinds[device] = WHEEL
		wheel_device = device
	profile.save()
	register_actions()
	settings_changed.emit()
	joypads_changed.emit()


func save_wheel_profile() -> void:
	wheel_profile.save()
	settings_changed.emit()


# --- 震動 -------------------------------------------------------------------

## 調整震動強度並記住。
func set_rumble_strength(value: float) -> void:
	settings.rumble_strength = clampf(snappedf(value, 0.01), 0.0, 1.0)
	_save_timer.start(SAVE_DELAY)
	settings_changed.emit()


## 對一支手把送出震動（weak = 高頻小馬達、strong = 低頻大馬達，0..1）。
## 方向盤不支援 Godot 的 rumble（力回饋需要 SDK），送了也不會有作用。
func rumble(device: int, weak: float, strong: float, duration: float) -> void:
	if settings.rumble_strength <= 0.0 or device < 0:
		return
	var k := settings.rumble_strength
	Input.start_joy_vibration(device, clampf(weak * k, 0.0, 1.0), clampf(strong * k, 0.0, 1.0), duration)


func stop_rumble() -> void:
	for d in Input.get_connected_joypads():
		Input.stop_joy_vibration(d)


# --- 手把按鍵對應 -------------------------------------------------------------

func _codes_from_def(a: Array) -> Array:
	var codes := []
	for axis_def in a[4]:
		codes.append(GamepadBindings.axis_code(axis_def[0], axis_def[1]))
	for button in a[3]:
		codes.append(GamepadBindings.button_code(button))
	return codes


func _default_gamepad_bindings() -> Dictionary:
	var remappable := GamepadBindings.ACTIONS.map(func(it): return it[0])
	var out := {}
	for a in ACTIONS:
		if a[0] in remappable:
			out[a[0]] = _codes_from_def(a)
	return out


## 改過 gamepad_bindings 後呼叫：存檔並更新 InputMap。
func apply_gamepad_bindings() -> void:
	gamepad_bindings.save()
	register_actions()
	settings_changed.emit()


## 手把上某個動作的按鍵名稱（提示文字用），依最近使用的手把顯示 Xbox / PlayStation 名稱。
func gamepad_label(action: StringName) -> String:
	return gamepad_bindings.label(action, last_joy_device)


## 油門綁在按鍵上（只有 0 / 1），要像鍵盤一樣漸進踩下。
func is_gamepad_throttle_digital() -> bool:
	return not gamepad_bindings.codes(&"accelerate").any(GamepadBindings.is_axis)


## 類比軸每次數值變動都會送出事件，直接綁在開關類動作上會連續觸發（扣一次扳機升好幾檔），
## 所以這些動作不進 InputMap，改在這裡偵測「扣下的瞬間」再送出一次動作事件。
func _process(_delta: float) -> void:
	for it in _axis_buttons:
		var key := [it[0], it[1]]
		var v := GamepadBindings.strength(it[1], it[2])
		if _axis_down.has(key):
			if v < AXIS_BUTTON_RELEASE:
				_axis_down.erase(key)
				_send_action(it[0], false)
		elif v > AXIS_BUTTON_PRESS:
			_axis_down[key] = true
			if not is_controller_setup_open():
				_send_action(it[0], true)


func _send_action(action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	Input.parse_input_event(ev)


# --- 死區 -------------------------------------------------------------------

## 執行期調整轉向死區並記住（會同步更新 InputMap）。
func set_steer_deadzone(value: float) -> void:
	settings.steer_deadzone = clampf(snappedf(value, 0.01), 0.0, 0.5)
	for action in STEER_ACTIONS:
		InputMap.action_set_deadzone(action, settings.steer_deadzone)
	_save_timer.start(SAVE_DELAY)
	settings_changed.emit()


func set_pedal_deadzone(value: float) -> void:
	settings.pedal_deadzone = clampf(value, 0.0, 0.5)
	for action in PEDAL_ACTIONS:
		InputMap.action_set_deadzone(action, settings.pedal_deadzone)
	settings_changed.emit()


# --- 控制器設定畫面 -----------------------------------------------------------

func open_controller_setup() -> void:
	if is_instance_valid(_overlay):
		return
	var script := load(CONTROLLER_SETUP_SCRIPT) as GDScript
	_overlay = script.new()
	get_tree().root.add_child(_overlay)


func is_controller_setup_open() -> bool:
	return is_instance_valid(_overlay)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"controller_setup"):
		open_controller_setup()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	var kind := last_device
	var device := last_joy_device
	if event is InputEventKey or event is InputEventMouseButton:
		kind = KEYBOARD
	elif event is InputEventJoypadButton:
		device = event.device
		kind = joypad_kind(device)
	elif event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		var key := Vector2i(m.device, m.axis)
		var prev: float = _axis_cache.get(key, m.axis_value)
		_axis_cache[key] = m.axis_value
		if joypad_kind(m.device) == WHEEL:
			# 方向盤：只有明顯轉動方向盤或踩下踏板才切換（踏板放開時的雜訊不算）
			if m.device == wheel_device and _is_wheel_activity(m, prev):
				kind = WHEEL
				device = m.device
		else:
			if absf(m.axis_value) > 0.3:
				kind = JOYPAD
				device = m.device
			_navigate_with_stick(m)
	if kind != last_device or device != last_joy_device:
		var changed_kind := kind != last_device
		last_device = kind
		last_joy_device = device
		if changed_kind:
			device_changed.emit(kind)


## 選單的搖桿：每支手把各自偵測「推過去的瞬間」，送出按一下（按下 + 放開）。
## 不能放進 InputMap：Godot 把所有裝置合成一個按住狀態，只要有一支裝置的軸停在底（踏板、飄移的搖桿、
## 沒認出來的方向盤），那個方向就一直算按著，其他手把的十字鍵再按都不算「剛按下」，選單選不動。
func _navigate_with_stick(m: InputEventJoypadMotion) -> void:
	for it in _ui_sticks:
		if it[1] != m.axis:
			continue
		var key := [it[0], m.device]
		var v: float = m.axis_value * it[2]
		if v < AXIS_BUTTON_RELEASE:
			_ui_stick_down.erase(key)
		elif v > AXIS_BUTTON_PRESS and not _ui_stick_down.has(key):
			_ui_stick_down[key] = true
			_send_action(it[0], true)
			_send_action(it[0], false)


func _is_wheel_activity(m: InputEventJoypadMotion, prev: float) -> bool:
	var p := wheel_profile
	if m.axis == p.steer_axis:
		return absf(m.axis_value - prev) > 0.004 and absf(p.steer_from_raw(m.axis_value)) > 0.05
	if p.calibrated and m.axis == p.throttle_axis:
		return p.pedal_from_raw(m.axis_value, p.throttle_rest, p.throttle_full) > 0.2
	if p.calibrated and m.axis == p.brake_axis:
		return p.pedal_from_raw(m.axis_value, p.brake_rest, p.brake_full) > 0.2
	return false


# --- InputMap ---------------------------------------------------------------

## 目前連接的手把（不含方向盤）裝置編號。
func gamepads() -> Array:
	var out := []
	for d in _kinds:
		if _kinds[d] == JOYPAD:
			out.append(d)
	return out


func _define(action: StringName, deadzone: float, keys: Array, joy_codes: Array, is_button: bool) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, deadzone)
	for key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key  # 用實體按鍵位置，非 QWERTY 鍵盤也能用 WASD
		InputMap.action_add_event(action, ev)
	# 手把：每支手把各綁一份（不綁 -1 = 所有裝置，避免方向盤誤觸）
	for device in gamepads():
		for code: String in joy_codes:
			if not GamepadBindings.is_axis(code):
				var jb := InputEventJoypadButton.new()
				jb.button_index = GamepadBindings.index_of(code) as JoyButton
				jb.device = device
				InputMap.action_add_event(action, jb)
			elif is_button:
				_axis_buttons.append([action, device, code])  # 見 _process
			else:
				var jm := InputEventJoypadMotion.new()
				jm.axis = GamepadBindings.index_of(code) as JoyAxis
				jm.axis_value = GamepadBindings.direction_of(code)
				jm.device = device
				InputMap.action_add_event(action, jm)
	# 方向盤：校正時綁的按鍵
	if wheel_device >= 0 and wheel_profile.buttons.has(action):
		var wb := InputEventJoypadButton.new()
		wb.button_index = int(wheel_profile.buttons[action])
		wb.device = wheel_device
		InputMap.action_add_event(action, wb)


func _capture_ui_templates() -> void:
	for action in InputMap.get_actions():
		if not String(action).begins_with("ui_"):
			continue
		var joy := []
		for ev in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton and ev.device == -1:
				joy.append(ev)
			elif ev is InputEventJoypadMotion and ev.device == -1:
				_ui_sticks.append([action, ev.axis, signf(ev.axis_value)])
				InputMap.action_erase_event(action, ev)
		if not joy.is_empty():
			_ui_joy_templates[action] = joy
	# Godot 預設沒有把手把按鍵綁到確定 / 取消，補上 A / B，選單才能只用手把操作
	for pair in [[&"ui_accept", JOY_BUTTON_A], [&"ui_cancel", JOY_BUTTON_B]]:
		if not _ui_joy_templates.has(pair[0]):
			var jb := InputEventJoypadButton.new()
			jb.button_index = pair[1]
			_ui_joy_templates[pair[0]] = [jb]


## 內建 ui_* 動作（選單導覽）的按鍵預設綁在所有裝置；改成只綁手把，方向盤的按鍵才不會操作選單。
func _rebind_ui_actions() -> void:
	for action in _ui_joy_templates:
		for ev in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton:
				InputMap.action_erase_event(action, ev)
		for device in gamepads():
			for tmpl in _ui_joy_templates[action]:
				var copy: InputEvent = tmpl.duplicate()
				copy.device = device
				InputMap.action_add_event(action, copy)
