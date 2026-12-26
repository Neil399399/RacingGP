extends Control
## 開新的生涯賽季：賽季長度、車款、每站圈數、AI 難度、碰撞。開始後整季固定。
## 鍵盤 / 手把：↑↓ 選項目，←→ 改數值，Enter / A 開始賽季，Esc / B 返回；滑鼠 / 觸控點箭頭。

const HOME_SCENE := "res://scenes/menu/main_menu.tscn"

var length: int = Career.Length.SHORT
var laps := 3
var level: int = RaceSettings.Level.MEDIUM
var contact := true
var car_index := 0

var rows: Array[StepperRow] = []
var name_row: PlayerNameRow
var title: Label
var note: Label
var calendar: CareerCalendar
var preview: CarPreview
var car_name: Label
var car_tagline: Label
var back_button: MenuItemButton
var start_button: MenuItemButton
var hint: Label

var _cars: Array[CarDefinition] = []
## 目前進行中的賽季（開始新賽季會蓋掉它）；沒有就是 null
var _current: Career


func _ready() -> void:
	MenuMusic.play()
	theme = UiStyle.menu_theme()
	_cars = GameState.get_garage().cars
	car_index = maxi(0, _cars.find(GameState.get_selected_car()))
	# 沿用上次一般比賽的習慣設定
	var last := RaceSettings.load_saved()
	laps = last.laps if last.laps > 0 else laps
	level = last.level
	contact = last.contact
	_current = Career.load_saved()
	_build_ui()
	_apply_language()
	I18n.changed.connect(func(_l): _apply_language())
	rows[0].grab_focus()


func _change(id: StringName, step: int) -> void:
	match id:
		&"length":
			length = clampi(length + step, 0, Career.CALENDARS.size() - 1)
		&"car":
			car_index = wrapi(car_index + step, 0, _cars.size())
		&"laps":
			# 第 0 個選項是不限圈數，生涯不能用
			var i := RaceSettings.LAP_CHOICES.find(laps)
			laps = RaceSettings.LAP_CHOICES[clampi(i + step, 1, RaceSettings.LAP_CHOICES.size() - 1)]
		&"level":
			level = clampi(level + step, 0, RaceSettings.LEVEL_NAMES.size() - 1)
		&"contact":
			contact = not contact
	_refresh()


func _refresh() -> void:
	var races: int = Career.CALENDARS[length].size()
	for r in rows:
		match r.id:
			&"length":
				r.show_value("%s · %s" % [I18n.t(Career.LENGTH_NAMES[length]), I18n.f("%d RACES", races)], length > 0, length < Career.CALENDARS.size() - 1)
			&"car":
				r.show_value(_cars[car_index].display_name, true, true)
			&"laps":
				r.show_value(str(laps), laps > RaceSettings.LAP_CHOICES[1], laps < RaceSettings.LAP_CHOICES[-1])
			&"level":
				r.show_value(I18n.t(RaceSettings.LEVEL_NAMES[level]), level > 0, level < RaceSettings.LEVEL_NAMES.size() - 1)
			&"contact":
				r.show_value(I18n.t("ON" if contact else "OFF"), true, true)
	calendar.show_calendar(Career.CALENDARS[length])
	preview.show_car(_cars[car_index])
	car_name.text = _cars[car_index].display_name
	car_tagline.text = I18n.t(_cars[car_index].tagline)
	if _current and not _current.is_finished():
		note.text = I18n.f("Starting replaces your current season (%d of %d races done).", [_current.round_index(), _current.calendar.size()])
		note.add_theme_color_override(&"font_color", UiStyle.YELLOW)
	else:
		note.text = I18n.f("Race the same %d rivals all season. The top ten score points. These choices stay fixed until the season ends.", RaceSettings.max_opponents())


func _apply_language() -> void:
	title.text = I18n.t("NEW SEASON")
	for r in rows:
		r.label.text = I18n.t(r.key)
	name_row.update_text()
	back_button.text = I18n.t("◀  BACK")
	start_button.text = I18n.t("START SEASON  ▶")
	hint.text = I18n.t("↑↓ SELECT · ←→ CHANGE · ENTER / A START · ESC / B BACK · F2 LANGUAGE")
	_refresh()


func _start() -> void:
	Career.create(length, _cars[car_index].id, laps, level, contact).save()
	get_tree().change_scene_to_file(Career.HUB_SCENE)


func _back() -> void:
	get_tree().change_scene_to_file(Career.HUB_SCENE if _current else HOME_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_back()
	elif event.is_action_pressed(&"ui_accept"):
		_start()


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var bg := Panel.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override(&"panel", UiStyle.panel(0, UiStyle.BG, false))
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, 48)
	for side in [&"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 36)
	add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 20)
	margin.add_child(vbox)
	title = UiStyle.label("", UiStyle.display(), 48)
	vbox.add_child(title)
	calendar = CareerCalendar.new()
	vbox.add_child(calendar)

	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override(&"separation", 28)
	vbox.add_child(hbox)

	# 左欄：設定項目
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override(&"separation", 14)
	hbox.add_child(left)
	for it: Array in [[&"length", "SEASON"], [&"car", "CAR"], [&"laps", "LAPS PER RACE"], [&"level", "AI LEVEL"], [&"contact", "CAR CONTACT"]]:
		var r := StepperRow.new(it[0], it[1])
		r.changed.connect(func(step: int): _change(r.id, step))
		left.add_child(r)
		rows.append(r)
	name_row = PlayerNameRow.new()
	left.add_child(name_row)
	note = UiStyle.label("", UiStyle.body(), 18, UiStyle.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(note)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 16)
	left.add_child(bottom)
	back_button = MenuItemButton.new()
	back_button.custom_minimum_size = Vector2(200, 64)
	back_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	back_button.pressed.connect(_back)
	bottom.add_child(back_button)
	start_button = MenuItemButton.new(true)
	start_button.custom_minimum_size = Vector2(0, 64)
	start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_button.pressed.connect(_start)
	bottom.add_child(start_button)

	# 右欄：車款展示台
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(760, 0)
	card.add_theme_stylebox_override(&"panel", UiStyle.panel(22, UiStyle.PANEL_SOLID))
	hbox.add_child(card)
	preview = CarPreview.new()
	card.add_child(preview)
	var text := MarginContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	for side in [&"margin_left", &"margin_right", &"margin_top"]:
		text.add_theme_constant_override(side, 28)
	card.add_child(text)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.add_child(lines)
	car_name = UiStyle.label("", UiStyle.display(), 40)
	lines.add_child(car_name)
	car_tagline = UiStyle.label("", UiStyle.body(), 18, UiStyle.TEXT_DIM)
	lines.add_child(car_tagline)

	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	vbox.add_child(hint)

	for i in rows.size():
		var r := rows[i]
		r.focus_neighbor_top = r.get_path_to(rows[i - 1] if i > 0 else start_button)
		r.focus_neighbor_bottom = r.get_path_to(rows[i + 1] if i < rows.size() - 1 else name_row.edit)
	name_row.edit.focus_neighbor_top = name_row.edit.get_path_to(rows[-1])
	name_row.edit.focus_neighbor_bottom = name_row.edit.get_path_to(start_button)
	for b: Button in [start_button, back_button]:
		b.focus_neighbor_top = b.get_path_to(name_row.edit)
		b.focus_neighbor_bottom = b.get_path_to(rows[0])
