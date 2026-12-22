class_name GamepadBindingsPanel
extends VBoxContainer
## 控制器設定裡的「手把按鍵」頁：列出每個動作對應的手把輸入，選一列再按手把上的鍵就能改。
## 按住手把任何鍵時，對應的那一列會亮起圓點，方便確認。
## 輸入事件由 ControllerSetup 轉交（handle_input），它在最上層、最先收到。

signal closed

const LISTEN_TIME := 8.0      ## 幾秒沒按就取消（只有手把的玩家沒有 ESC 可按）
const AXIS_PRESS := 0.6       ## 搖桿 / 扳機推超過多少才算
const AXIS_RELEASE := 0.3

var rows := {}                ## 動作 -> MenuItemButton
var reset_button: Button
var back_button: Button

var _title: Label
var _status: Label
var _sub: Label
var _hint: Label
var _listening := &""         ## 正在等輸入的動作
var _time_left := 0.0
var _armed := {}              ## Vector2i(device, axis) -> 開始等之後曾經放開過
var _swallow_device := -1     ## 剛指定的輸入放開前，不讓它操作選單
var _swallow_code := ""


func _init(make_button: Callable) -> void:
	add_theme_constant_override(&"separation", 16)
	_title = UiStyle.label("", UiStyle.display(), 52)
	add_child(_title)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 16)
	add_child(columns)
	var half := ceili(GamepadBindings.ACTIONS.size() / 2.0)
	for c in 2:
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 8)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		columns.add_child(col)
		for it in GamepadBindings.ACTIONS.slice(c * half, (c + 1) * half):
			var b := MenuItemButton.new()
			b.custom_minimum_size = Vector2(500, 50)
			b.add_theme_font_size_override(&"font_size", 19)
			b.key_label.offset_left = -290
			b.pressed.connect(listen.bind(it[0]))
			col.add_child(b)
			rows[it[0]] = b
	_status = UiStyle.label("", UiStyle.display(), 28, UiStyle.ACCENT)
	add_child(_status)
	_sub = UiStyle.label("", UiStyle.body(), 18, UiStyle.TEXT_DIM)
	add_child(_sub)
	var bar := HBoxContainer.new()
	add_child(bar)
	reset_button = make_button.call(bar, 20, true)
	reset_button.pressed.connect(_reset)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	back_button = make_button.call(bar, 24, true)
	back_button.pressed.connect(_close)
	_hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	add_child(_hint)


func _ready() -> void:
	_link_focus()


## 焦點只在這一頁裡移動，不會跑到後面的暫停選單。
func _link_focus() -> void:
	var list := rows.values()
	var half := ceili(list.size() / 2.0)
	for i in list.size():
		var b: Control = list[i]
		var bottom: Control = reset_button if i < half else back_button
		var first := i % half == 0
		var last := i % half == half - 1 or i == list.size() - 1
		b.focus_neighbor_top = b.get_path_to(bottom if first else list[i - 1])
		b.focus_neighbor_bottom = b.get_path_to(bottom if last else list[i + 1])
		var side: Control = list[mini(i + half, list.size() - 1) if i < half else i - half]
		b.focus_neighbor_left = b.get_path_to(side)
		b.focus_neighbor_right = b.get_path_to(side)
	for pair in [[reset_button, 0, half - 1, back_button], [back_button, half, list.size() - 1, reset_button]]:
		var b: Control = pair[0]
		b.focus_neighbor_bottom = b.get_path_to(list[pair[1]])
		b.focus_neighbor_top = b.get_path_to(list[pair[2]])
		b.focus_neighbor_left = b.get_path_to(pair[3])
		b.focus_neighbor_right = b.get_path_to(pair[3])


func open() -> void:
	visible = true
	refresh()
	(rows.values()[0] as Control).grab_focus()


func is_listening() -> bool:
	return _listening != &""


## 開始等玩家按手把上的鍵。
func listen(action: StringName) -> void:
	if InputSetup.gamepads().is_empty():
		_show_status(I18n.t("No gamepad connected"), I18n.t("Connect a gamepad, then choose the action again."))
		return
	_listening = action
	_time_left = LISTEN_TIME
	_armed.clear()
	for d: int in InputSetup.gamepads():
		for a in InputSetup.MAX_AXES:
			_armed[Vector2i(d, a)] = absf(Input.get_joy_axis(d, a)) < AXIS_RELEASE
	refresh()


func cancel() -> void:
	_listening = &""
	refresh()


func refresh() -> void:
	var dev := _label_device()
	_title.text = I18n.t("GAMEPAD BUTTONS")
	for it in GamepadBindings.ACTIONS:
		(rows[it[0]] as Button).text = I18n.t(it[1])
	_update_keys(dev)
	reset_button.text = I18n.t("RESTORE DEFAULTS")
	reset_button.disabled = InputSetup.gamepad_bindings.is_default()
	back_button.text = I18n.t("DONE")
	_hint.text = I18n.t("MENUS ALWAYS USE D-PAD / STICK, A AND B   ·   ESC / B  BACK")
	if is_listening():
		_show_listening()
	elif InputSetup.gamepads().is_empty():
		_show_status(I18n.t("No gamepad connected"), I18n.t("These are the current buttons. Connect a gamepad to change them."))
	else:
		_show_status(I18n.t("Choose an action to change its button"), I18n.t("Hold any button to see which action it controls."))


func _show_listening() -> void:
	_show_status(I18n.f("Press the new button for: %s", rows[_listening].text),
		I18n.f("Buttons, triggers and sticks all work. ESC cancels, DELETE clears (%d s)", ceili(_time_left)))


func _show_status(title: String, sub: String) -> void:
	_status.text = title
	_sub.text = sub


func _label_device() -> int:
	var pads := InputSetup.gamepads()
	if InputSetup.last_joy_device in pads:
		return InputSetup.last_joy_device
	return pads[0] if not pads.is_empty() else -1


func _update_keys(dev: int) -> void:
	var binds := InputSetup.gamepad_bindings
	for action: StringName in rows:
		var text := "…" if action == _listening else binds.label(action, dev)
		var down := not is_listening() and dev >= 0 \
			and binds.codes(action).any(func(c: String): return GamepadBindings.strength(dev, c) > 0.5)
		(rows[action] as MenuItemButton).key_label.text = "● " + text if down else text


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_update_keys(_label_device())
	if _swallow_code != "" and GamepadBindings.strength(_swallow_device, _swallow_code) < AXIS_RELEASE:
		_swallow_code = ""
	if is_listening():
		_time_left -= delta
		if _time_left <= 0.0:
			cancel()
		else:
			_show_listening()


## 回傳 true = 事件已處理，不要再往下傳。
func handle_input(event: InputEvent) -> bool:
	var joy := event is InputEventJoypadButton or event is InputEventJoypadMotion
	if is_listening():
		if event is InputEventKey:
			if event.pressed and not event.echo:
				match (event as InputEventKey).physical_keycode:
					KEY_ESCAPE, KEY_F3:
						cancel()
					KEY_DELETE, KEY_BACKSPACE:
						InputSetup.gamepad_bindings.clear(_listening)
						_commit()
			return true
		if joy:
			_try_bind(event)
			return true
		if event is InputEventMouseButton and event.pressed:
			cancel()
			return true
		return false
	if joy and _swallow_code != "" and event.device == _swallow_device:
		return true
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode in [KEY_ESCAPE, KEY_F3]:
		_close()
		return true
	if joy and event.is_action_pressed(&"ui_cancel"):
		_close()
		return true
	return false


func _try_bind(event: InputEvent) -> void:
	if not event.device in InputSetup.gamepads():
		return  # 方向盤的按鍵在校正精靈裡設定
	var code := ""
	if event is InputEventJoypadButton:
		if event.pressed:
			code = GamepadBindings.button_code(event.button_index)
	else:
		var m := event as InputEventJoypadMotion
		var key := Vector2i(m.device, m.axis)
		if absf(m.axis_value) < AXIS_RELEASE:
			_armed[key] = true
		elif absf(m.axis_value) > AXIS_PRESS and _armed.get(key, false):
			code = GamepadBindings.axis_code(m.axis, m.axis_value)
	if code == "":
		return
	var action := _listening
	_swallow_device = event.device
	_swallow_code = code
	var swapped := InputSetup.gamepad_bindings.assign(action, code)
	_commit()
	var saved := "%s  →  %s" % [rows[action].text, GamepadBindings.code_label(code, event.device)]
	if swapped == &"":
		_show_status(saved, I18n.t("Saved."))
	else:
		_show_status(saved, I18n.f("Saved. %s used it before and is now: %s",
			[rows[swapped].text, InputSetup.gamepad_bindings.label(swapped, event.device)]))


func _commit() -> void:
	_listening = &""
	InputSetup.apply_gamepad_bindings()
	refresh()


func _reset() -> void:
	InputSetup.gamepad_bindings.reset()
	_commit()
	(rows.values()[0] as Control).grab_focus()  # 按鈕變成停用，焦點移回清單


func _close() -> void:
	_listening = &""
	closed.emit()
