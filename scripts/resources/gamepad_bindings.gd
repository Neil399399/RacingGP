class_name GamepadBindings
extends RefCounted
## 手把按鍵對應：每個動作對應一組手把輸入，存在 user://gamepad_bindings.cfg（只存和預設不同的）。
## 輸入用短字串表示，方便存檔與比較："b9" = 按鍵 9、"a5+" = 軸 5 正向、"a0-" = 軸 0 負向。
## 所有手把共用同一份設定；方向盤的按鍵在 WheelProfile。

const SAVE_FILE := "gamepad_bindings.cfg"
const SECTION := "gamepad"

## 可以重新指定的動作 [動作, 顯示名稱（I18n 鍵）]，也是設定畫面的排列順序（先左欄、再右欄）。
## 選單導覽（十字鍵 / 搖桿 / A / B）固定不變，免得改錯後無法操作選單。
const ACTIONS := [
	[&"accelerate", "Throttle"],
	[&"brake", "Brake / reverse"],
	[&"steer_left", "Steer left"],
	[&"steer_right", "Steer right"],
	[&"gear_up", "Shift up"],
	[&"gear_down", "Shift down"],
	[&"straight_mode", "Straight mode"],
	[&"overtake", "Overtake mode (hold)"],
	[&"toggle_gearbox", "Auto / manual gearbox"],
	[&"pause", "Pause"],
	[&"toggle_camera", "Change camera"],
	[&"reset_car", "Reset car"],
	[&"toggle_drivetrain", "RWD / AWD"],
	[&"toggle_line", "Braking line"],
	[&"toggle_hud", "Show / hide HUD"],
	[&"elec_next_tab", "Electronics: next tab"],
	[&"elec_decrease", "Electronics: value −"],
	[&"elec_increase", "Electronics: value +"],
]

const _XBOX := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "BACK", JOY_BUTTON_GUIDE: "GUIDE", JOY_BUTTON_START: "START",
	JOY_BUTTON_LEFT_STICK: "LS PRESS", JOY_BUTTON_RIGHT_STICK: "RS PRESS",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-PAD ↑", JOY_BUTTON_DPAD_DOWN: "D-PAD ↓",
	JOY_BUTTON_DPAD_LEFT: "D-PAD ←", JOY_BUTTON_DPAD_RIGHT: "D-PAD →",
	JOY_BUTTON_MISC1: "SHARE", JOY_BUTTON_TOUCHPAD: "TOUCHPAD",
}
## PlayStation 手把名稱不同的按鍵。
const _PLAYSTATION := {
	JOY_BUTTON_A: "✕", JOY_BUTTON_B: "○", JOY_BUTTON_X: "□", JOY_BUTTON_Y: "△",
	JOY_BUTTON_BACK: "SHARE", JOY_BUTTON_GUIDE: "PS", JOY_BUTTON_START: "OPTIONS",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
	JOY_BUTTON_MISC1: "MIC",
}
const _AXES := {
	"a0-": "L STICK ←", "a0+": "L STICK →", "a1-": "L STICK ↑", "a1+": "L STICK ↓",
	"a2-": "R STICK ←", "a2+": "R STICK →", "a3-": "R STICK ↑", "a3+": "R STICK ↓",
	"a4+": "LT", "a5+": "RT",
}
const _PLAYSTATION_NAME_HINTS := ["playstation", "dualshock", "dualsense", "ps3", "ps4", "ps5", "sony"]

var _defaults := {}  ## 動作 -> Array[String]
var _map := {}       ## 動作 -> Array[String]


func _init(defaults: Dictionary) -> void:
	_defaults = defaults
	_map = _defaults.duplicate(true)
	load_saved()


static func button_code(button: int) -> String:
	return "b%d" % button


static func axis_code(axis: int, direction: float) -> String:
	return "a%d%s" % [axis, "+" if direction > 0.0 else "-"]


static func is_axis(code: String) -> bool:
	return code.begins_with("a")


## "b9" → 9、"a5+" → 5
static func index_of(code: String) -> int:
	return code.substr(1).trim_suffix("+").trim_suffix("-").to_int()


static func direction_of(code: String) -> float:
	return -1.0 if code.ends_with("-") else 1.0


static func _is_valid(code: String) -> bool:
	if code.length() < 2:
		return false
	var i := index_of(code)
	if is_axis(code):
		return (code.ends_with("+") or code.ends_with("-")) and code == axis_code(i, direction_of(code)) and i < JOY_AXIS_MAX
	return code == button_code(i) and i < JOY_BUTTON_MAX


## 這個輸入目前的力道 0..1（按鍵只有 0 / 1）。
static func strength(device: int, code: String) -> float:
	if is_axis(code):
		return clampf(Input.get_joy_axis(device, index_of(code)) * direction_of(code), 0.0, 1.0)
	return 1.0 if Input.is_joy_button_pressed(device, index_of(code)) else 0.0


func has(action: StringName) -> bool:
	return _map.has(action)


func codes(action: StringName) -> Array:
	return _map.get(action, [])


## 把 code 指定給 action（取代原本的輸入）。
## 已經被別的動作使用時互換，讓兩個動作都還有按鍵；回傳被換掉的動作，沒有就是空字串。
func assign(action: StringName, code: String) -> StringName:
	var old: Array = codes(action).duplicate()
	var swapped := &""
	for other: StringName in _map:
		if other == action or not code in _map[other]:
			continue
		_map[other].erase(code)
		if _map[other].is_empty():
			_map[other] = old
		swapped = other
		break
	_map[action] = [code]
	return swapped


func clear(action: StringName) -> void:
	_map[action] = []


func reset() -> void:
	_map = _defaults.duplicate(true)


func is_default() -> bool:
	return _map == _defaults


func save() -> void:
	var cfg := ConfigFile.new()
	for action: StringName in _map:
		if _map[action] != _defaults[action]:
			cfg.set_value(SECTION, action, PackedStringArray(_map[action]))
	var err := cfg.save(SaveFolder.file(SAVE_FILE))
	if err != OK:
		push_warning("Could not save gamepad bindings: %s" % error_string(err))


func load_saved() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SaveFolder.file(SAVE_FILE)) != OK or not cfg.has_section(SECTION):
		return
	for key in cfg.get_section_keys(SECTION):
		var action := StringName(key)
		var saved: Variant = cfg.get_value(SECTION, key)
		if _defaults.has(action) and saved is PackedStringArray:
			_map[action] = Array(saved).filter(_is_valid)
	# 改過的按鍵可能是後來新增動作的預設鍵：那個鍵聽玩家的，新動作先空著
	for action: StringName in _map:
		if cfg.has_section_key(SECTION, action):
			continue
		for other: StringName in _map:
			if cfg.has_section_key(SECTION, other):
				_map[action] = _map[action].filter(func(code: String) -> bool: return not code in _map[other])


## 顯示用名稱，例如 "L STICK ← / D-PAD ←"；沒有指定時是 "—"。
func label(action: StringName, device := -1) -> String:
	var names := PackedStringArray()
	for code: String in codes(action):
		names.append(code_label(code, device))
	return "—" if names.is_empty() else " / ".join(names)


static func code_label(code: String, device := -1) -> String:
	var ps := is_playstation(device)
	if is_axis(code):
		if ps and index_of(code) in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
			return "L2" if index_of(code) == JOY_AXIS_TRIGGER_LEFT else "R2"
		return I18n.t(_AXES.get(code, "AXIS " + code.substr(1)))
	var i := index_of(code)
	if ps and _PLAYSTATION.has(i):
		return _PLAYSTATION[i]
	return I18n.t(_XBOX.get(i, "BUTTON %d" % i))


static func is_playstation(device: int) -> bool:
	if device < 0:
		return false
	var n := Input.get_joy_name(device).to_lower()
	return _PLAYSTATION_NAME_HINTS.any(func(h: String): return n.contains(h))
