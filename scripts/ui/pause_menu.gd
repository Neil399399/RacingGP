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
signal straight_mode_requested  ## 直線模式改成自動 / 手動
signal main_menu_requested   ## 回首頁選單

## [訊號, 英文文字（I18n 鍵）, 鍵盤快捷鍵提示]
const ITEMS := [
	[&"resume_requested", "RESUME", "ESC"],
	[&"restart_requested", "RESTART RACE", "F5"],
	[&"reset_car_requested", "RESET CAR", "R"],
	[&"setup_requested", "CHANGE CAR / TYRES", ""],
	[&"controllers", "CONTROLLERS", "F3"],
	[&"straight_mode_requested", "STRAIGHT MODE: %s", ""],
	[&"volume", "VOLUME", ""],
	[&"graphics", "GRAPHICS: %s", ""],
	[&"language", "中文 / EN", "F2"],
	[&"main_menu_requested", "MAIN MENU", "BACKSPACE"],
]

## 手把上也有快捷鍵的項目 -> 動作。
const PAD_ACTIONS := {&"resume_requested": &"pause", &"reset_car_requested": &"reset_car"}

var title: Label
var info: Label
var hint: Label
var buttons: Array[Button] = []
## 「回賽前設定」那一項的文字；生涯賽事改成回生涯頁
var setup_text := "CHANGE CAR / TYRES"
## 連線比賽：比賽不會停，選單只是蓋在上面
var online := false
var auto_straight := false:
	set(v):
		auto_straight = v
		_update_text()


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
		var b := VolumeButton.new() if it[0] == &"volume" else MenuItemButton.new(it[0] == &"resume_requested")
		b.set_meta(&"id", it[0])
		b.pressed.connect(_on_pressed.bind(it[0]))
		box.add_child(b)
		buttons.append(b)
		if it[0] == &"graphics":
			b.visible = Graphics.supports_effects()  # iPad 只有一種畫質
	MenuItemButton.link_focus(buttons.filter(func(b: Button): return b.visible))

	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 6)
	box.add_child(gap2)
	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)

	_update_text()
	I18n.changed.connect(func(_l): _update_text())
	Graphics.changed.connect(func(_q): _update_text())
	InputSetup.device_changed.connect(func(_k): _update_text())
	InputSetup.settings_changed.connect(_update_text)


func _update_text() -> void:
	if title == null:
		return
	title.text = I18n.t("MENU" if online else "PAUSED")
	var joy := InputSetup.is_using_joypad()
	for i in buttons.size():
		var it: Array = ITEMS[i]
		var key: String = it[2]
		if joy:
			key = InputSetup.gamepad_label(PAD_ACTIONS[it[0]]) if PAD_ACTIONS.has(it[0]) else ""
		var text_key: String = setup_text if it[0] == &"setup_requested" else it[1]
		match it[0]:
			&"graphics":
				buttons[i].text = I18n.f(text_key, I18n.t(Graphics.quality_name()))
			&"straight_mode_requested":
				buttons[i].text = I18n.f(text_key, I18n.t("AUTOMATIC" if auto_straight else "BUTTON"))
			&"main_menu_requested" when online:
				buttons[i].text = I18n.t("LEAVE THE RACE")
			_:
				buttons[i].text = I18n.t(text_key)
		(buttons[i] as MenuItemButton).key_label.text = key
	if joy:
		hint.text = I18n.f("D-PAD SELECT · A CONFIRM · B / %s RESUME", InputSetup.gamepad_label(&"pause"))
	else:
		hint.text = I18n.t("↑↓ SELECT · ENTER CONFIRM · ESC RESUME · CLICK OR TAP")


## 連線比賽：不能重新開始；只有主機能結束大家的比賽。
func set_online(hosting: bool) -> void:
	online = true
	setup_text = "END RACE FOR EVERYONE"
	for b in buttons:
		match b.get_meta(&"id"):
			&"restart_requested":
				b.visible = false
			&"setup_requested":
				b.visible = hosting
	MenuItemButton.link_focus(buttons.filter(func(b: Button): return b.visible))
	_update_text()


## 觸控版面時藏起鍵盤 / 手把的快捷鍵提示。
func set_key_hints_visible(on: bool) -> void:
	hint.visible = on
	for b: MenuItemButton in buttons:
		b.key_label.visible = on


func show_info(track_name: String, lap_text: String) -> void:
	if online:
		lap_text = I18n.t("The race goes on while this menu is open.")
	info.text = track_name if lap_text.is_empty() else "%s   ·   %s" % [track_name, lap_text]


## 顯示時把焦點放在「繼續」，方便直接用鍵盤 / 手把操作。
func open() -> void:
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
		&"graphics":
			Graphics.cycle()
		&"volume":
			Volume.toggle_mute()
		_:
			emit_signal(id)


func _process(_delta: float) -> void:
	if visible and not InputSetup.is_controller_setup_open():
		ensure_focus()
