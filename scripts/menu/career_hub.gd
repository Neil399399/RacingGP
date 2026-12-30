extends Control
## 生涯主頁：賽程、下一站（選輪胎與驅動方式後出賽）、積分榜。賽季跑完時公布總冠軍。
## 鍵盤 / 手把：↑↓ 選項目，←→ 改數值，Enter / A 出賽，Esc / B 回首頁；滑鼠 / 觸控點箭頭。

const HOME_SCENE := "res://scenes/menu/main_menu.tscn"
const LOADING_SCENE := "res://scenes/loading.tscn"

var career: Career
var rows: Array[StepperRow] = []
var title: Label
var sub_label: Label
var calendar: CareerCalendar
var track_view: TrackModelView
var headline: Label
var detail: Label
var standings: CareerStandings
var back_button: MenuItemButton
var new_button: MenuItemButton
var race_button: MenuItemButton
var hint: Label


func _ready() -> void:
	MenuMusic.play()
	theme = UiStyle.menu_theme()
	career = Career.load_saved()
	if career == null:
		get_tree().change_scene_to_file.call_deferred(Career.NEW_SEASON_SCENE)
		return
	_build_ui()
	_apply_language()
	I18n.changed.connect(func(_l): _apply_language())
	if career.is_finished():
		race_button.grab_focus()
	else:
		rows[0].grab_focus()


func _change(id: StringName, step: int) -> void:
	match id:
		&"tyres":
			var tyres := GameState.get_garage().tyres
			GameState.selected_tyre = tyres[clampi(tyres.find(GameState.get_selected_tyre()) + step, 0, tyres.size() - 1)]
		&"drivetrain":
			GameState.drivetrain = CarSetup.Drivetrain.AWD if GameState.drivetrain == CarSetup.Drivetrain.RWD else CarSetup.Drivetrain.RWD
	_refresh()


func _refresh() -> void:
	var tyres := GameState.get_garage().tyres
	for r in rows:
		match r.id:
			&"tyres":
				var i := tyres.find(GameState.get_selected_tyre())
				r.show_value(I18n.t(tyres[i].display_name), i > 0, i < tyres.size() - 1)
			&"drivetrain":
				r.show_value("AWD" if GameState.drivetrain == CarSetup.Drivetrain.AWD else "RWD", true, true)


func _apply_language() -> void:
	title.text = I18n.t("CAREER")
	var races := career.calendar.size()
	var place := career.standings().find(Career.PLAYER) + 1
	if career.is_finished():
		sub_label.text = I18n.t("SEASON COMPLETE")
		var champion := career.standings()[0]
		headline.text = I18n.t("YOU ARE THE CHAMPION!") if champion == Career.PLAYER else I18n.f("CHAMPION: %s", career.drivers[champion].name)
		detail.text = I18n.f("You finished the season P%d with %d points and %d wins.", [place, career.points(Career.PLAYER), career.wins(Career.PLAYER)])
	else:
		var t := career.current_track()
		var km := t.official_length_m * career.laps / 1000.0
		sub_label.text = I18n.f("ROUND %d OF %d", [career.round_index() + 1, races])
		headline.text = I18n.t(t.display_name)
		detail.text = "%s  ·  %.1f KM  ·  %s" % [I18n.f("%d LAPS", career.laps), km, I18n.f("YOU START P%d", career.grid().find(Career.PLAYER) + 1)]
	sub_label.text += "  ·  " + I18n.t(RaceSettings.LEVEL_NAMES[career.level])
	for r in rows:
		r.label.text = I18n.t(r.key)
	back_button.text = I18n.t("◀  BACK")
	new_button.text = I18n.t("NEW SEASON")
	race_button.text = I18n.t("NEW SEASON" if career.is_finished() else "RACE  ▶")
	hint.text = I18n.t("↑↓ SELECT · ←→ CHANGE · ENTER / A START · ESC / B BACK · F2 LANGUAGE")
	calendar.queue_redraw()
	standings.queue_redraw()
	_refresh()


func _start() -> void:
	if career.is_finished():
		_new_season()
		return
	career.prepare_race()
	get_tree().change_scene_to_file(LOADING_SCENE)


func _new_season() -> void:
	get_tree().change_scene_to_file(Career.NEW_SEASON_SCENE)


func _back() -> void:
	get_tree().change_scene_to_file(HOME_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if career == null:
		return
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

	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 24)
	vbox.add_child(head)
	title = UiStyle.label("", UiStyle.display(), 48)
	head.add_child(title)
	sub_label = UiStyle.label("", UiStyle.mono_wide(), 16, UiStyle.TEXT_DIM)
	sub_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(sub_label)
	calendar = CareerCalendar.new()
	calendar.show_calendar(career.calendar, career)
	vbox.add_child(calendar)

	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override(&"separation", 28)
	vbox.add_child(hbox)

	# 左欄：下一站
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override(&"separation", 14)
	hbox.add_child(left)
	var card := PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	sb.set_content_margin_all(1)
	card.add_theme_stylebox_override(&"panel", sb)
	left.add_child(card)
	track_view = TrackModelView.new()
	track_view.corner_radius = 21.0
	card.add_child(track_view)
	track_view.set_track(career.current_track())
	headline = UiStyle.label("", UiStyle.display(), 40, UiStyle.ACCENT if career.is_finished() else UiStyle.TEXT)
	headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(headline)
	detail = UiStyle.label("", UiStyle.body(), 20, UiStyle.TEXT_DIM)
	left.add_child(detail)
	if not career.is_finished():
		for it: Array in [[&"tyres", "TYRES"], [&"drivetrain", "DRIVETRAIN"]]:
			var r := StepperRow.new(it[0], it[1])
			r.custom_minimum_size.y = 72
			r.changed.connect(func(step: int): _change(r.id, step))
			left.add_child(r)
			rows.append(r)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 16)
	left.add_child(bottom)
	back_button = _button(bottom, _back, 200)
	new_button = _button(bottom, _new_season, 240)
	new_button.visible = not career.is_finished()
	race_button = _button(bottom, _start, 0, true)
	race_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# 右欄：積分榜
	var table := PanelContainer.new()
	table.custom_minimum_size = Vector2(840, 0)
	var table_sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	table_sb.set_content_margin_all(18)
	table.add_theme_stylebox_override(&"panel", table_sb)
	hbox.add_child(table)
	standings = CareerStandings.new()
	standings.show_career(career)
	table.add_child(standings)

	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	vbox.add_child(hint)

	for i in rows.size():
		rows[i].focus_neighbor_top = rows[i].get_path_to(rows[i - 1] if i > 0 else race_button)
		rows[i].focus_neighbor_bottom = rows[i].get_path_to(rows[i + 1] if i < rows.size() - 1 else race_button)
	if not rows.is_empty():
		for b: Button in [back_button, new_button, race_button]:
			b.focus_neighbor_top = b.get_path_to(rows[-1])
			b.focus_neighbor_bottom = b.get_path_to(rows[0])


func _button(parent: Control, action: Callable, width: float, primary := false) -> MenuItemButton:
	var b := MenuItemButton.new(primary)
	b.custom_minimum_size = Vector2(width, 64)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(action)
	parent.add_child(b)
	return b
