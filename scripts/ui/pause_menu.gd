class_name PauseMenu
extends ColorRect
## 比賽中的暫停選單（ESC / P / 手把 START / 方向盤的暫停鍵）。
## 大按鈕可用滑鼠、觸控（觸控會被模擬成滑鼠點擊）、鍵盤 ↑↓ + ENTER、手把十字鍵 / 搖桿 + A 操作；
## 手把 B 或再按一次 ESC / START 回到比賽。
## 只負責顯示與送出訊號，實際動作由 Race 處理。

signal resume_requested
signal restart_requested
signal reset_car_requested
signal setup_requested       ## 回賽前設定（換車 / 輪胎）
signal main_menu_requested   ## 回賽道選擇（主選單）

## [訊號, 英文文字（I18n 鍵）, 鍵盤快捷鍵提示]
const ITEMS := [
	[&"resume_requested", "RESUME", "ESC"],
	[&"restart_requested", "RESTART RACE", "F5"],
	[&"reset_car_requested", "RESET CAR", "R"],
	[&"setup_requested", "CHANGE CAR / TYRES", ""],
	[&"controllers", "CONTROLLERS", "F3"],
	[&"language", "中文 / EN", "F2"],
	[&"main_menu_requested", "MAIN MENU", "BACKSPACE"],
]

const BUTTON_W := 520.0
const BUTTON_H := 64.0

var title: Label
var info: Label
var hint: Label
var buttons: Array[Button] = []


func _init() -> void:
	color = Color(0.03, 0.035, 0.05, 0.78)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # 擋住後面的 HUD / 觸控
	visible = false


func _ready() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override(&"separation", 12)
	center.add_child(box)

	title = UiStyle.label("", UiStyle.display(), 80)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	info = UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(info)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	box.add_child(gap)

	for it in ITEMS:
		var b := _make_button(it[0] == &"resume_requested")
		b.set_meta(&"id", it[0])
		# 右側的快捷鍵提示
		var key := UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
		key.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		key.offset_left = -220
		key.offset_right = -26
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(key)
		b.set_meta(&"key_label", key)
		b.pressed.connect(_on_pressed.bind(it[0]))
		box.add_child(b)
		buttons.append(b)
	# 上下循環移動焦點
	for i in buttons.size():
		var prev := buttons[(i - 1 + buttons.size()) % buttons.size()]
		var next := buttons[(i + 1) % buttons.size()]
		buttons[i].focus_neighbor_top = buttons[i].get_path_to(prev)
		buttons[i].focus_neighbor_bottom = buttons[i].get_path_to(next)
		buttons[i].focus_previous = buttons[i].get_path_to(prev)
		buttons[i].focus_next = buttons[i].get_path_to(next)

	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 6)
	box.add_child(gap2)
	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)

	_update_text()
	I18n.changed.connect(func(_l): _update_text())
	InputSetup.device_changed.connect(func(_k): _update_text())


func _make_button(primary: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(BUTTON_W, BUTTON_H)
	b.focus_mode = Control.FOCUS_ALL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_override(&"font", UiStyle.body())
	b.add_theme_font_size_override(&"font_size", 24)
	b.add_theme_color_override(&"font_focus_color", UiStyle.BG)
	b.add_theme_color_override(&"font_hover_pressed_color", UiStyle.BG)
	b.add_theme_color_override(&"font_pressed_color", UiStyle.BG)
	var normal := _box(Color(1, 1, 1, 0.1) if primary else UiStyle.PANEL, UiStyle.LIME if primary else UiStyle.LINE)
	var hover := _box(Color(1, 1, 1, 0.16), UiStyle.LIME)
	var active := _box(UiStyle.LIME, UiStyle.LIME)
	b.set_meta(&"styles", [normal, hover, active])
	b.add_theme_stylebox_override(&"pressed", active)
	b.add_theme_stylebox_override(&"hover_pressed", active)
	b.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
	_set_look(b, false)
	# 鍵盤 / 手把選到的按鈕整顆變萊姆綠（focus 樣式只是疊一層外框，不夠明顯）
	b.focus_entered.connect(_set_look.bind(b, true))
	b.focus_exited.connect(_set_look.bind(b, false))
	b.mouse_entered.connect(func(): if visible: b.grab_focus())
	return b


func _set_look(b: Button, focused: bool) -> void:
	var st: Array = b.get_meta(&"styles")
	b.add_theme_stylebox_override(&"normal", st[2] if focused else st[0])
	b.add_theme_stylebox_override(&"hover", st[2] if focused else st[1])
	var fc := UiStyle.BG if focused else UiStyle.TEXT
	b.add_theme_color_override(&"font_color", fc)
	b.add_theme_color_override(&"font_hover_color", fc)
	if b.has_meta(&"key_label"):
		(b.get_meta(&"key_label") as Label).add_theme_color_override(&"font_color", Color(UiStyle.BG, 0.7) if focused else UiStyle.TEXT_DIM)


func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := UiStyle.panel(16, bg)
	sb.border_color = border
	sb.shadow_size = 0
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	return sb


func _update_text() -> void:
	if title == null:
		return
	title.text = I18n.t("PAUSED")
	var joy := InputSetup.is_using_joypad()
	for i in buttons.size():
		var it: Array = ITEMS[i]
		var key: String = it[2]
		if joy:
			key = {&"resume_requested": "START"}.get(it[0], "")
		buttons[i].text = I18n.t(it[1])
		(buttons[i].get_meta(&"key_label") as Label).text = key
	if joy:
		hint.text = I18n.t("D-PAD SELECT · A CONFIRM · B / START RESUME")
	else:
		hint.text = I18n.t("↑↓ SELECT · ENTER CONFIRM · ESC RESUME · CLICK OR TAP")


## 觸控版面時藏起鍵盤 / 手把的快捷鍵提示。
func set_key_hints_visible(on: bool) -> void:
	hint.visible = on
	for b in buttons:
		(b.get_meta(&"key_label") as Label).visible = on


## 顯示時把焦點放在「繼續」，方便直接用鍵盤 / 手把操作。
func open(track_name: String, lap_text: String) -> void:
	info.text = track_name if lap_text.is_empty() else "%s   ·   %s" % [track_name, lap_text]
	visible = true
	_update_text()
	buttons[0].grab_focus.call_deferred()


func close() -> void:
	visible = false
	var f := get_viewport().gui_get_focus_owner()
	if f and is_ancestor_of(f):
		f.release_focus()


## 控制器設定關掉後焦點會不見，重新抓回來。
func ensure_focus() -> void:
	if not visible:
		return
	var f := get_viewport().gui_get_focus_owner()
	if f == null or not is_ancestor_of(f):
		buttons[0].grab_focus()


func _on_pressed(id: StringName) -> void:
	match id:
		&"controllers":
			InputSetup.open_controller_setup()
		&"language":
			I18n.toggle()
		_:
			emit_signal(id)


func _process(_delta: float) -> void:
	if visible and not InputSetup.is_controller_setup_open():
		ensure_focus()
