extends Control
## 比賽設定：對手數量、圈數、AI 難度、起跑位置、碰撞。選完車與輪胎後、載入賽道前出現。
## 鍵盤 / 手把：↑↓ 選項目，←→ 改數值，Enter / A 開始，Esc / B 回選車；滑鼠 / 觸控點箭頭。
## 設定會記住（RaceSettings），下次進來沿用。

const LOADING_SCENE := "res://scenes/loading.tscn"
const CAR_SELECT_SCENE := "res://scenes/menu/car_select.tscn"

var settings: RaceSettings
var rows: Array[StepperRow] = []
var title: Label
var sub_label: Label
var summary: Label
var note: Label
var grid_view: GridView
var back_button: Button
var start_button: Button
var hint: Label


func _ready() -> void:
	MenuMusic.play()
	theme = UiStyle.menu_theme()
	settings = RaceSettings.load_saved()
	_build_ui()
	_apply_language()
	I18n.changed.connect(func(_l): _apply_language())
	InputSetup.device_changed.connect(func(_k): _apply_language())
	rows[0].grab_focus()


func _change(id: StringName, step: int) -> void:
	match id:
		&"opponents":
			settings.opponents = clampi(settings.opponents + step, 0, RaceSettings.max_opponents())
		&"laps":
			var i := RaceSettings.LAP_CHOICES.find(settings.laps)
			settings.laps = RaceSettings.LAP_CHOICES[clampi(i + step, 0, RaceSettings.LAP_CHOICES.size() - 1)]
		&"level":
			settings.level = clampi(settings.level + step, 0, RaceSettings.LEVEL_NAMES.size() - 1)
		&"grid":
			settings.grid = wrapi(settings.grid + step, 0, RaceSettings.GRID_NAMES.size())
		&"contact":
			settings.contact = not settings.contact
	_refresh()


func _refresh() -> void:
	var alone := settings.opponents == 0
	for r in rows:
		match r.id:
			&"opponents":
				r.show_value(I18n.t("NONE") if alone else str(settings.opponents), settings.opponents > 0, settings.opponents < RaceSettings.max_opponents())
			&"laps":
				r.show_value(I18n.t("UNLIMITED") if settings.laps == 0 else str(settings.laps), settings.laps > 0, settings.laps != RaceSettings.LAP_CHOICES[-1])
			&"level":
				r.show_value(I18n.t(RaceSettings.LEVEL_NAMES[settings.level]), settings.level > 0, settings.level < RaceSettings.LEVEL_NAMES.size() - 1)
			&"grid":
				r.show_value(I18n.t(RaceSettings.GRID_NAMES[settings.grid]), true, true)
			&"contact":
				r.show_value(I18n.t("ON" if settings.contact else "OFF"), true, true)
		# 沒有對手時這幾項沒有作用
		if r.id in [&"level", &"grid", &"contact"]:
			r.modulate.a = 0.35 if alone else 1.0
	grid_view.settings = settings
	grid_view.queue_redraw()

	var t := GameState.get_selected_track()
	if not settings.is_race():
		summary.text = I18n.t("FREE PRACTICE")
		note.text = I18n.t("Drive alone for as long as you like. Lap times are recorded.")
	else:
		var km := t.official_length_m * settings.laps / 1000.0 if t else 0.0
		summary.text = I18n.f("%d CARS", settings.opponents + 1)
		summary.text += "  ·  " + (I18n.f("%d LAPS", settings.laps) + "  ·  %.1f KM" % km if settings.laps > 0 else I18n.t("UNLIMITED LAPS"))
		if settings.laps == 0:
			note.text = I18n.t("No finish line: race until you leave from the pause menu.")
		elif alone:
			note.text = I18n.t("No opponents: a timed run over the set number of laps.")
		else:
			note.text = I18n.t("The first car to complete the laps wins. Everyone else finishes the next time they cross the line.")


func _apply_language() -> void:
	title.text = I18n.t("RACE SETTINGS")
	var t := GameState.get_selected_track()
	var car := GameState.get_selected_car()
	var tyre := GameState.get_selected_tyre()
	sub_label.text = "%s · %s · %s" % [t.display_name.to_upper() if t else "", car.display_name if car else "", I18n.t(tyre.display_name) if tyre else ""]
	for r in rows:
		r.label.text = I18n.t(r.key)
	back_button.text = I18n.t("◀  BACK")
	start_button.text = I18n.t("START  ▶")
	hint.text = I18n.t("↑↓ SELECT · ←→ CHANGE · ENTER / A START · ESC / B BACK · F2 LANGUAGE")
	_refresh()


func _start() -> void:
	settings.save()
	GameState.race_settings = settings
	get_tree().change_scene_to_file(LOADING_SCENE)


func _back() -> void:
	settings.save()
	get_tree().change_scene_to_file(CAR_SELECT_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_back()
	elif event.is_action_pressed(&"ui_accept") and not start_button.has_focus() and not back_button.has_focus():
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

	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 24)
	vbox.add_child(head)
	title = UiStyle.label("", UiStyle.display(), 48)
	head.add_child(title)
	sub_label = UiStyle.label("", UiStyle.mono_wide(), 16, UiStyle.TEXT_DIM)
	sub_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(sub_label)

	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override(&"separation", 28)
	vbox.add_child(hbox)

	# 左欄：設定項目
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override(&"separation", 14)
	hbox.add_child(left)
	for it: Array in [[&"opponents", "OPPONENTS"], [&"laps", "LAPS"], [&"level", "AI LEVEL"], [&"grid", "STARTING POSITION"], [&"contact", "CAR CONTACT"]]:
		var r := StepperRow.new(it[0], it[1])
		r.changed.connect(func(step: int): _change(r.id, step))
		left.add_child(r)
		rows.append(r)
	summary = UiStyle.label("", UiStyle.display(), 34, UiStyle.ACCENT)
	left.add_child(summary)
	note = UiStyle.label("", UiStyle.body(), 18, UiStyle.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(note)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 16)
	left.add_child(bottom)
	back_button = Button.new()
	back_button.custom_minimum_size = Vector2(200, 64)
	back_button.add_theme_font_size_override(&"font_size", 22)
	UiStyle.make_secondary(back_button)
	back_button.pressed.connect(_back)
	bottom.add_child(back_button)
	start_button = Button.new()
	start_button.custom_minimum_size = Vector2(0, 64)
	start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_button.add_theme_font_size_override(&"font_size", 28)
	start_button.pressed.connect(_start)
	bottom.add_child(start_button)

	# 右欄：發車格示意
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(620, 0)
	card.add_theme_stylebox_override(&"panel", UiStyle.panel(22, UiStyle.PANEL_SOLID))
	hbox.add_child(card)
	grid_view = GridView.new()
	card.add_child(grid_view)

	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	vbox.add_child(hint)

	for i in rows.size():
		var r := rows[i]
		r.focus_neighbor_top = r.get_path_to(rows[i - 1] if i > 0 else start_button)
		r.focus_neighbor_bottom = r.get_path_to(rows[i + 1] if i < rows.size() - 1 else start_button)
	for b: Button in [start_button, back_button]:
		b.focus_neighbor_top = b.get_path_to(rows[-1])
		b.focus_neighbor_bottom = b.get_path_to(rows[0])


## 一列設定：左邊名稱，右邊「◀ 數值 ▶」。取得焦點時整列亮起。
class StepperRow extends PanelContainer:
	signal changed(step: int)

	var id: StringName
	var key := ""
	var label: Label
	var value: Label
	var _prev: Button
	var _next: Button

	func _init(p_id: StringName, p_key: String) -> void:
		id = p_id
		key = p_key
		focus_mode = Control.FOCUS_ALL
		custom_minimum_size = Vector2(0, 84)
		var box := HBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(box)
		label = UiStyle.label("", UiStyle.body(), 24)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.size_flags_vertical = Control.SIZE_FILL
		box.add_child(label)
		_prev = _arrow("◀", -1)
		box.add_child(_prev)
		value = UiStyle.label("", UiStyle.display(), 30)
		value.custom_minimum_size = Vector2(330, 0)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		value.size_flags_vertical = Control.SIZE_FILL
		box.add_child(value)
		_next = _arrow("▶", 1)
		box.add_child(_next)
		focus_entered.connect(_set_look.bind(true))
		focus_exited.connect(_set_look.bind(false))
		_set_look(false)

	func _arrow(text: String, step: int) -> Button:
		var b := Button.new()
		b.text = text
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(72, 60)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UiStyle.make_secondary(b)
		b.pressed.connect(func():
			grab_focus()
			changed.emit(step))
		return b

	func show_value(text: String, can_prev: bool, can_next: bool) -> void:
		value.text = text
		_prev.modulate.a = 1.0 if can_prev else 0.25
		_next.modulate.a = 1.0 if can_next else 0.25

	func _set_look(focused: bool) -> void:
		var sb := UiStyle.panel(18, Color(1, 1, 1, 0.1) if focused else UiStyle.PANEL_SOLID)
		sb.shadow_size = 0
		sb.border_color = UiStyle.ACCENT if focused else UiStyle.LINE
		sb.set_border_width_all(2 if focused else 1)
		sb.content_margin_left = 28
		sb.content_margin_right = 14
		add_theme_stylebox_override(&"panel", sb)
		value.add_theme_color_override(&"font_color", UiStyle.ACCENT if focused else UiStyle.TEXT)

	func _gui_input(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_left", true):
			changed.emit(-1)
			accept_event()
		elif event.is_action_pressed(&"ui_right", true):
			changed.emit(1)
			accept_event()
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			grab_focus()
			accept_event()


## 發車格俯視圖：依對手數量畫出車子，玩家的位置用主色標出來。
class GridView extends Control:
	var settings: RaceSettings

	func _draw() -> void:
		if settings == null:
			return
		var total := settings.opponents + 1
		var top := 70.0
		var pitch := minf(78.0, (size.y - top - 40.0) / maxf(total, 1.0))
		var car := Vector2(clampf(pitch * 0.62, 22.0, 34.0), clampf(pitch * 1.5, 44.0, 92.0))
		var cx := size.x * 0.5
		var road := 190.0
		draw_rect(Rect2(cx - road, 0, road * 2.0, size.y), Color(1, 1, 1, 0.03))
		for x: float in [-road, road]:
			draw_line(Vector2(cx + x, 0), Vector2(cx + x, size.y), Color(1, 1, 1, 0.25), 2.0)
		# 起終點線
		for i in 24:
			for r in 2:
				if (i + r) % 2 == 0:
					draw_rect(Rect2(cx - road + i * road / 12.0, 30.0 + r * 8.0, road / 12.0, 8.0), Color(1, 1, 1, 0.7))
		var mine := -1 if settings.grid == RaceSettings.Grid.RANDOM and settings.opponents > 0 else settings.player_slot()
		for i in total:
			var c := Vector2(cx + (-88.0 if i % 2 == 0 else 88.0), top + i * pitch + car.y * 0.5)
			var me := i == mine
			_draw_car(c, car, UiStyle.ACCENT if me else (Color(0.52, 0.51, 0.5) if mine >= 0 else UiStyle.ACCENT.darkened(0.45)))
			var side := -1.0 if i % 2 == 0 else 1.0
			draw_string(UiStyle.mono(), c + Vector2(side * 52.0 - 30.0, 6.0), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 60, 16, UiStyle.ACCENT if me else UiStyle.TEXT_DIM)
			if me:
				draw_string(UiStyle.body(), Vector2(cx + side * (road + 60.0) - 50.0, c.y + 7.0), I18n.t("YOU"), HORIZONTAL_ALIGNMENT_CENTER, 100, 20, UiStyle.ACCENT)
		if mine < 0:
			draw_string(UiStyle.body(), Vector2(cx - road - 100.0, size.y * 0.5), "?", HORIZONTAL_ALIGNMENT_CENTER, 80, 44, UiStyle.ACCENT)

	func _draw_car(c: Vector2, s: Vector2, col: Color) -> void:
		draw_rect(Rect2(c - Vector2(s.x * 0.16, s.y * 0.42), Vector2(s.x * 0.32, s.y * 0.84)), col)
		draw_rect(Rect2(c - Vector2(s.x * 0.3, s.y * 0.05), Vector2(s.x * 0.6, s.y * 0.35)), col)
		draw_rect(Rect2(c + Vector2(-s.x * 0.5, -s.y * 0.5), Vector2(s.x, s.y * 0.08)), col)
		draw_rect(Rect2(c + Vector2(-s.x * 0.4, s.y * 0.44), Vector2(s.x * 0.8, s.y * 0.08)), col)
		for y: float in [-0.32, 0.26]:
			for x: float in [-0.5, 0.3]:
				draw_rect(Rect2(c + Vector2(s.x * x, s.y * y), Vector2(s.x * 0.2, s.y * 0.17)), col.darkened(0.35))
