extends CanvasLayer
## 控制器設定（F3，任何畫面都能開）：
## - 顯示目前連接的手把 / 方向盤與即時輸入（轉向、油門、煞車、離合器）
## - 方向盤校正精靈：自動偵測轉向軸、各踏板的軸與行程、撥片 / 按鍵
## - 手把按鍵對應頁（GamepadBindingsPanel）
## - 調整方向盤硬體角度、遊戲內轉向鎖定、手把震動強度
## 開啟時會暫停遊戲，關閉後恢復原本狀態。

const STABLE_TIME := 0.5     ## 數值穩定多久才算數（秒）
const STEER_MIN_DELTA := 0.12
const PEDAL_MIN_DELTA := 0.5

enum Step { IDLE, STEER_RIGHT, STEER_CENTER, PEDAL_PRESS, PEDAL_RELEASE, BUTTON, DONE }

## 校正踏板順序：[欄位前綴, 顯示名稱, 可略過]
const PEDALS := [["throttle", "THROTTLE", false], ["brake", "BRAKE", false], ["clutch", "CLUTCH", true]]
const BUTTON_NAMES := {
	&"gear_up": "Pull the RIGHT paddle (shift up)",
	&"gear_down": "Pull the LEFT paddle (shift down)",
	&"straight_mode": "Press the button for STRAIGHT MODE",
	&"overtake": "Press the button for OVERTAKE MODE",
	&"toggle_camera": "Press the button for CAMERA",
	&"reset_car": "Press the button for RESET CAR",
	&"pause": "Press the button for PAUSE",
}

var _was_paused := false
var _root: Control
var _title: Label
var _devices_label: Label
var _meters: Meters
var _wizard_title: Label
var _wizard_sub: Label
var _rows := {}
var _calibrate_button: Button
var _kind_button: Button
var _main_page: Control
var _bindings_button: Button
var _bindings_page: GamepadBindingsPanel
var _close_button: Button
var _hint: Label

# 校正精靈狀態
var _step := Step.IDLE
var _device := -1
var _draft: WheelProfile
var _used_axes := []
var _start_vals := PackedFloat32Array()
var _candidate := -1
var _candidate_val := 0.0
var _stable_t := 0.0
var _pedal_idx := 0
var _button_idx := 0
var _previous_focus: Control  ## 打開前有焦點的控制項


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_was_paused = get_tree().paused
	# 連線比賽不能讓別人等，照常進行
	get_tree().paused = Online.state != Online.State.RACE
	_build()
	_refresh_texts()
	I18n.changed.connect(_on_lang_changed)
	InputSetup.joypads_changed.connect(_refresh_texts)
	InputSetup.device_changed.connect(_on_device_changed)
	_previous_focus = get_viewport().gui_get_focus_owner()
	_calibrate_button.grab_focus()


func close() -> void:
	get_tree().paused = _was_paused
	# 還給原本的畫面，不然關掉後沒有東西有焦點，手把和方向鍵都選不動
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	queue_free()


func _on_lang_changed(_l: String) -> void:
	_refresh_texts()


func _on_device_changed(_k: StringName) -> void:
	_refresh_texts()


# --- UI ---------------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiStyle.menu_theme()
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.035, 0.86)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var card := PanelContainer.new()
	var sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	for side in ["left", "right", "top", "bottom"]:
		sb.set("content_margin_" + side, 36)
	card.add_theme_stylebox_override(&"panel", sb)
	card.custom_minimum_size = Vector2(1040, 0)
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 16)
	card.add_child(box)
	_main_page = box
	_bindings_page = GamepadBindingsPanel.new(_button)
	_bindings_page.visible = false
	_bindings_page.closed.connect(_close_bindings)
	card.add_child(_bindings_page)

	_title = UiStyle.label("", UiStyle.display(), 52)
	box.add_child(_title)
	_devices_label = UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
	box.add_child(_devices_label)

	_meters = Meters.new()
	box.add_child(_meters)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override(&"h_separation", 14)
	grid.add_theme_constant_override(&"v_separation", 10)
	box.add_child(grid)
	_add_row(grid, &"rotation", func(d): _adjust_rotation(d))
	_add_row(grid, &"lock", func(d): _adjust_lock(d))
	_add_row(grid, &"invert", func(_d): _toggle_invert())
	_add_row(grid, &"rumble", func(d): _adjust_rumble(d))

	var sep := HSeparator.new()
	sep.add_theme_stylebox_override(&"separator", UiStyle.panel(0, UiStyle.LINE, false))
	box.add_child(sep)
	_wizard_title = UiStyle.label("", UiStyle.display(), 30, UiStyle.ACCENT)
	box.add_child(_wizard_title)
	_wizard_sub = UiStyle.label("", UiStyle.body(), 18, UiStyle.TEXT_DIM)
	_wizard_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_wizard_sub)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", 14)
	box.add_child(buttons)
	_calibrate_button = _button(buttons, 24)
	_calibrate_button.pressed.connect(_start_wizard)
	_bindings_button = _button(buttons, 20, true)
	_bindings_button.pressed.connect(_open_bindings)
	_kind_button = _button(buttons, 20, true)
	_kind_button.pressed.connect(_toggle_kind)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)
	_close_button = _button(buttons, 24, true)
	_close_button.pressed.connect(close)

	_hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	box.add_child(_hint)


func _button(parent: Node, font_size: int, secondary := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 52)
	b.add_theme_font_size_override(&"font_size", font_size)
	if secondary:
		var sb := UiStyle.panel(14, Color(1, 1, 1, 0.07))
		sb.content_margin_left = 22
		sb.content_margin_right = 22
		var hover := sb.duplicate() as StyleBoxFlat
		hover.bg_color = Color(1, 1, 1, 0.14)
		b.add_theme_stylebox_override(&"normal", sb)
		b.add_theme_stylebox_override(&"disabled", sb)
		b.add_theme_stylebox_override(&"hover", hover)
		b.add_theme_stylebox_override(&"pressed", hover)
		for c in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
			b.add_theme_color_override(c, UiStyle.TEXT)
	# 有焦點時加外框，方便用手把 / 鍵盤操作
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.set_border_width_all(3)
	focus.border_color = UiStyle.INFO
	focus.set_corner_radius_all(14)
	b.add_theme_stylebox_override(&"focus", focus)
	parent.add_child(b)
	return b


func _add_row(grid: GridContainer, id: StringName, on_adjust: Callable) -> void:
	var name_label := UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
	name_label.custom_minimum_size = Vector2(380, 0)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.add_child(name_label)
	var minus := _button(grid, 20, true)
	minus.text = "−"
	minus.custom_minimum_size = Vector2(56, 44)
	minus.pressed.connect(func(): on_adjust.call(-1))
	var value := UiStyle.label("", UiStyle.mono(), 20)
	value.custom_minimum_size = Vector2(150, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.add_child(value)
	var plus := _button(grid, 20, true)
	plus.text = "+"
	plus.custom_minimum_size = Vector2(56, 44)
	plus.pressed.connect(func(): on_adjust.call(1))
	_rows[id] = [name_label, value]


func _refresh_texts() -> void:
	if _title == null:
		return
	_title.text = I18n.t("CONTROLLERS")
	var lines := PackedStringArray()
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		lines.append(I18n.t("No gamepad or wheel connected (keyboard only)"))
	for d in pads:
		var kind := InputSetup.joypad_kind(d)
		var tag := I18n.t(InputSetup.device_label(kind))
		var active := " ◀" if d == _target_device() else ""
		lines.append("#%d  %s  ·  %s%s" % [d, tag, Input.get_joy_name(d), active])
	lines.append(I18n.f("ACTIVE INPUT  %s", I18n.t(InputSetup.device_label())))
	_devices_label.text = "\n".join(lines)

	var p := InputSetup.wheel_profile
	_set_row(&"rotation", "WHEEL ROTATION (G HUB / HARDWARE)", "%d°" % int(p.hardware_rotation_deg))
	_set_row(&"lock", "STEERING LOCK (IN GAME)", "%d°" % int(p.steering_lock_deg))
	_set_row(&"invert", "INVERT STEERING", I18n.t("ON") if p.steer_invert else I18n.t("OFF"))
	var r := InputSetup.settings.rumble_strength
	_set_row(&"rumble", "GAMEPAD RUMBLE", I18n.t("OFF") if r <= 0.0 else "%d%%" % int(round(r * 100.0)))

	_calibrate_button.text = I18n.t("CALIBRATE WHEEL")
	_bindings_button.text = I18n.t("GAMEPAD BUTTONS")
	var dev := _target_device()
	_kind_button.visible = dev >= 0
	if dev >= 0:
		_kind_button.text = I18n.t("SET #%d AS GAMEPAD" if InputSetup.joypad_kind(dev) == InputSetup.WHEEL else "SET #%d AS WHEEL") % dev
	_close_button.text = I18n.t("CLOSE")
	_hint.text = I18n.t("ESC / F3  CLOSE   ·   ENTER  SKIP OPTIONAL STEP   ·   F2  中文 / EN")
	_update_wizard_text()
	if _bindings_page.visible:
		_bindings_page.refresh()


func _set_row(id: StringName, label: String, value: String) -> void:
	var row: Array = _rows[id]
	(row[0] as Label).text = I18n.t(label)
	(row[1] as Label).text = value


## 校正 / 切換類型的目標裝置：已認定的方向盤，否則最近使用的手把，否則第一個。
func _target_device() -> int:
	if InputSetup.wheel_device >= 0:
		return InputSetup.wheel_device
	var pads := Input.get_connected_joypads()
	if InputSetup.last_joy_device in pads:
		return InputSetup.last_joy_device
	return pads[0] if not pads.is_empty() else -1


func _adjust_rotation(dir: int) -> void:
	var p := InputSetup.wheel_profile
	p.hardware_rotation_deg = clampf(p.hardware_rotation_deg + dir * 30.0, 180.0, 1080.0)
	p.steering_lock_deg = minf(p.steering_lock_deg, p.hardware_rotation_deg)
	InputSetup.save_wheel_profile()
	_refresh_texts()


func _adjust_lock(dir: int) -> void:
	var p := InputSetup.wheel_profile
	p.steering_lock_deg = clampf(p.steering_lock_deg + dir * 30.0, 90.0, p.hardware_rotation_deg)
	InputSetup.save_wheel_profile()
	_refresh_texts()


func _toggle_invert() -> void:
	var p := InputSetup.wheel_profile
	p.steer_invert = not p.steer_invert
	InputSetup.save_wheel_profile()
	_refresh_texts()


func _adjust_rumble(dir: int) -> void:
	var s := InputSetup.settings
	InputSetup.set_rumble_strength(s.rumble_strength + dir * 0.2)
	if s.rumble_strength > 0.0 and InputSetup.last_device == InputSetup.JOYPAD:
		Input.start_joy_vibration(InputSetup.last_joy_device, 0.4 * s.rumble_strength, 0.6 * s.rumble_strength, 0.25)
	_refresh_texts()


func _toggle_kind() -> void:
	var dev := _target_device()
	if dev < 0:
		return
	var to_wheel := InputSetup.joypad_kind(dev) != InputSetup.WHEEL
	InputSetup.set_device_kind(dev, InputSetup.WHEEL if to_wheel else InputSetup.JOYPAD)
	_refresh_texts()


func _open_bindings() -> void:
	if _step != Step.IDLE and _step != Step.DONE:
		return  # 校正中
	_main_page.visible = false
	_bindings_page.open()


func _close_bindings() -> void:
	_bindings_page.visible = false
	_main_page.visible = true
	_bindings_button.grab_focus()


# --- 校正精靈 -----------------------------------------------------------------

func _start_wizard() -> void:
	_device = _target_device()
	if _device < 0:
		_wizard_title.text = I18n.t("No wheel found")
		_wizard_sub.text = I18n.t("Connect the wheel (USB), wait a second, then try again.")
		return
	if InputSetup.joypad_kind(_device) != InputSetup.WHEEL:
		InputSetup.set_device_kind(_device, InputSetup.WHEEL)
	_draft = InputSetup.wheel_profile.duplicate(true) as WheelProfile
	_draft.buttons = {}
	_draft.throttle_axis = -1
	_draft.brake_axis = -1
	_draft.clutch_axis = -1
	_used_axes = []
	_pedal_idx = 0
	_button_idx = 0
	_begin(Step.STEER_RIGHT)
	_calibrate_button.release_focus()


func _begin(step: Step) -> void:
	_step = step
	_candidate = -1
	_stable_t = 0.0
	_start_vals = _snapshot()
	_update_wizard_text()


func _snapshot() -> PackedFloat32Array:
	var vals := PackedFloat32Array()
	vals.resize(InputSetup.MAX_AXES)
	for a in InputSetup.MAX_AXES:
		vals[a] = InputSetup.raw_axis(_device, a)
	return vals


func _process(delta: float) -> void:
	_meters.update_values(_device if _step != Step.IDLE else -1, _draft if _step != Step.IDLE else null)
	match _step:
		Step.STEER_RIGHT:
			# 找變化最大的軸，轉到右邊並停住
			if _track_axis(delta, STEER_MIN_DELTA, []):
				_draft.steer_axis = _candidate
				_draft.steer_invert = _candidate_val - _start_vals[_candidate] < 0.0
				_used_axes = [_candidate]
				_begin(Step.STEER_CENTER)
		Step.STEER_CENTER:
			var v := InputSetup.raw_axis(_device, _draft.steer_axis)
			var right_side := (v - _start_vals[_draft.steer_axis]) * (-1.0 if _draft.steer_invert else 1.0)
			if right_side < -STEER_MIN_DELTA * 0.6 and _hold(delta, v):
				_draft.steer_center = v
				_begin(Step.PEDAL_PRESS)
		Step.PEDAL_PRESS:
			if _track_axis(delta, PEDAL_MIN_DELTA, _used_axes):
				_set_pedal("axis", _candidate)
				_set_pedal("full", _candidate_val)
				_used_axes.append(_candidate)
				_begin(Step.PEDAL_RELEASE)
		Step.PEDAL_RELEASE:
			var axis: int = _draft.get(PEDALS[_pedal_idx][0] + "_axis")
			var full: float = _draft.get(PEDALS[_pedal_idx][0] + "_full")
			var v := InputSetup.raw_axis(_device, axis)
			if absf(v - full) > PEDAL_MIN_DELTA and _hold(delta, v):
				_set_pedal("rest", v)
				_next_pedal()


## 找出（不在 exclude 裡）偏離起始值最多、超過 min_delta 且穩定停住的軸。
func _track_axis(delta: float, min_delta: float, exclude: Array) -> bool:
	var best := -1
	var best_d := min_delta
	for a in InputSetup.MAX_AXES:
		if a in exclude:
			continue
		var d := absf(InputSetup.raw_axis(_device, a) - _start_vals[a])
		if d > best_d:
			best_d = d
			best = a
	if best < 0:
		_candidate = -1
		_stable_t = 0.0
		return false
	var v := InputSetup.raw_axis(_device, best)
	if best != _candidate:
		_candidate = best
		_candidate_val = v
		_stable_t = 0.0
		return false
	return _hold(delta, v)


## 數值維持穩定 STABLE_TIME 秒就回傳 true。
func _hold(delta: float, v: float) -> bool:
	if absf(v - _candidate_val) > 0.02:
		_candidate_val = v
		_stable_t = 0.0
		return false
	_stable_t += delta
	return _stable_t >= STABLE_TIME


func _set_pedal(field: String, value: Variant) -> void:
	_draft.set(PEDALS[_pedal_idx][0] + "_" + field, value)


func _next_pedal() -> void:
	_pedal_idx += 1
	if _pedal_idx < PEDALS.size():
		_begin(Step.PEDAL_PRESS)
	else:
		_draft.calibrated = true
		_begin(Step.BUTTON)


func _skip_step() -> void:
	match _step:
		Step.PEDAL_PRESS, Step.PEDAL_RELEASE:
			if PEDALS[_pedal_idx][2]:
				_set_pedal("axis", -1)
				_next_pedal()
		Step.BUTTON:
			_next_button()


func _next_button() -> void:
	_button_idx += 1
	if _button_idx >= InputSetup.WHEEL_BUTTON_ACTIONS.size():
		_step = Step.DONE
		InputSetup.apply_wheel_profile(_draft, _device)
		_begin(Step.DONE)
		_refresh_texts()
		_calibrate_button.grab_focus()
	else:
		_begin(Step.BUTTON)


func _cancel_wizard() -> void:
	_step = Step.IDLE
	_update_wizard_text()
	_calibrate_button.grab_focus()


func _update_wizard_text() -> void:
	if _wizard_title == null:
		return
	var title := ""
	var sub := ""
	match _step:
		Step.IDLE:
			if InputSetup.has_wheel():
				var p := InputSetup.wheel_profile
				title = I18n.t("Wheel ready") if p.calibrated else I18n.t("Wheel detected · pedals not calibrated")
				sub = I18n.t("Steering works right away. Calibrate once so the game learns your pedals and paddles; it is saved for next time.")
			else:
				title = I18n.t("Gamepad & keyboard")
				sub = I18n.t("Gamepads work without setup. For a wheel (e.g. Logitech G923), plug it in and press CALIBRATE WHEEL.")
		Step.STEER_RIGHT:
			title = I18n.t("1 · Turn the wheel to the RIGHT (about 90°) and hold")
			sub = I18n.t("Keep your feet off the pedals.")
		Step.STEER_CENTER:
			title = I18n.t("2 · Return the wheel to CENTER and let go")
		Step.PEDAL_PRESS:
			title = I18n.f("3 · Press the %s pedal all the way down and hold", I18n.t(PEDALS[_pedal_idx][1]))
			if PEDALS[_pedal_idx][2]:
				sub = I18n.t("No clutch pedal? Press ENTER to skip.")
		Step.PEDAL_RELEASE:
			title = I18n.f("3 · Release the %s pedal", I18n.t(PEDALS[_pedal_idx][1]))
		Step.BUTTON:
			var action: StringName = InputSetup.WHEEL_BUTTON_ACTIONS[_button_idx]
			title = I18n.f("4 · %s", I18n.t(BUTTON_NAMES[action]))
			sub = I18n.t("Press ENTER to skip.")
		Step.DONE:
			title = I18n.t("Calibration saved ✓")
			sub = I18n.t("Tip: G923 hardware rotation is 900° by default. Set STEERING LOCK to taste (an F1 car is about 360°).")
	_wizard_title.text = title
	_wizard_sub.text = sub
	_wizard_sub.visible = sub != ""


func _input(event: InputEvent) -> void:
	if _bindings_page.visible:
		if _bindings_page.handle_input(event):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadMotion:
		return  # 讓 InputSetup 照常記錄軸值
	var wizard := _step != Step.IDLE and _step != Step.DONE
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_ESCAPE or k == KEY_F3:
			if wizard:
				_cancel_wizard()
			else:
				close()
			get_viewport().set_input_as_handled()
			return
		if wizard and (k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE):
			_skip_step()
			get_viewport().set_input_as_handled()
			return
	if wizard and event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if _step == Step.BUTTON and jb.pressed and jb.device == _device:
			var action: StringName = InputSetup.WHEEL_BUTTON_ACTIONS[_button_idx]
			if not jb.button_index in _draft.buttons.values():
				_draft.buttons[action] = jb.button_index
				_next_button()
		get_viewport().set_input_as_handled()
		return
	if wizard and event is InputEventKey:
		get_viewport().set_input_as_handled()
	# 校正中滑鼠只能按 CLOSE；其餘情況交給 GUI


## 即時輸入條：轉向（置中）、油門、煞車、離合器。
class Meters extends Control:
	var steer := 0.0
	var throttle := 0.0
	var brake := 0.0
	var clutch := 0.0
	var show_clutch := false
	var _driver := PlayerDriver.new()
	var _input := DriveCommand.new()

	func _init() -> void:
		custom_minimum_size = Vector2(960, 108)
		mouse_filter = MOUSE_FILTER_IGNORE

	func update_values(device: int, draft: WheelProfile) -> void:
		show_clutch = false
		if draft != null and device >= 0:
			# 校正中：用草稿設定顯示原始軸，方便確認方向
			steer = draft.steer_from_raw(InputSetup.raw_axis(device, draft.steer_axis))
			throttle = _pedal(device, draft, "throttle")
			brake = _pedal(device, draft, "brake")
			clutch = _pedal(device, draft, "clutch")
			show_clutch = draft.clutch_axis >= 0
		else:
			_driver.read_raw(_input)
			steer = _input.steer
			throttle = _input.throttle
			brake = _input.brake
			clutch = InputSetup.wheel_clutch()
			show_clutch = InputSetup.has_wheel() and InputSetup.wheel_profile.clutch_axis >= 0
		queue_redraw()

	func _pedal(device: int, p: WheelProfile, prefix: String) -> float:
		var axis: int = p.get(prefix + "_axis")
		if axis < 0:
			return 0.0
		return p.pedal_from_raw(InputSetup.raw_axis(device, axis), p.get(prefix + "_rest"), p.get(prefix + "_full"))

	func _draw() -> void:
		var wide := UiStyle.mono_wide()
		var mono := UiStyle.mono()
		var w := size.x
		# 轉向
		draw_string(wide, Vector2(0, 16), I18n.t("STEER"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiStyle.TEXT_DIM)
		draw_string(mono, Vector2(w - 120, 16), "%+.2f" % steer, HORIZONTAL_ALIGNMENT_RIGHT, 120, 15, UiStyle.TEXT)
		var bar := Rect2(0, 26, w, 14)
		UiStyle.draw_round_rect(self, bar, Color(1, 1, 1, 0.08), 7)
		var cx := w * 0.5
		var x2 := cx + steer * w * 0.5
		UiStyle.draw_round_rect(self, Rect2(minf(cx, x2), 26, absf(x2 - cx), 14), UiStyle.INFO, 7)
		draw_line(Vector2(cx, 22), Vector2(cx, 44), UiStyle.TEXT_FAINT, 2.0)
		# 踏板
		var pedals := [["THROTTLE", throttle, UiStyle.GOOD], ["BRAKE", brake, UiStyle.RED]]
		if show_clutch:
			pedals.append(["CLUTCH", clutch, UiStyle.YELLOW])
		var gap := 24.0
		var pw := (w - gap * (pedals.size() - 1)) / pedals.size()
		for i in pedals.size():
			var x := i * (pw + gap)
			draw_string(wide, Vector2(x, 76), I18n.t(pedals[i][0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiStyle.TEXT_DIM)
			draw_string(mono, Vector2(x + pw - 80, 76), "%d%%" % int(round(pedals[i][1] * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, 80, 15, UiStyle.TEXT)
			UiStyle.draw_round_rect(self, Rect2(x, 86, pw, 14), Color(1, 1, 1, 0.08), 7)
			if pedals[i][1] > 0.005:
				UiStyle.draw_round_rect(self, Rect2(x, 86, pw * pedals[i][1], 14), pedals[i][2], 7)
