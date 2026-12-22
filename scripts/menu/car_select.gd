extends Control
## 賽前設定：每場比賽開始前選車款、輪胎配方與驅動方式。
## 鍵盤 / 手把：↑↓ 選車，←→ 換輪胎，X 切換驅動，Enter / A 開始，Esc / B 回賽道選單。

const LOADING_SCENE := "res://scenes/loading.tscn"
const TRACK_SELECT_SCENE := "res://scenes/menu/track_select.tscn"

var _cars: Array[CarDefinition] = []
var _tyres: Array[TyreCompound] = []
var _tyre_index := 0

var title: Label
var track_label: Label
var car_list: ItemList
var preview: CarPreview
var preview_hint: Label
var name_label: Label
var tagline_label: Label
var stats: StatBars
var tyre_title: Label
var tyre_cards: Array[TyreCard] = []
var tyre_desc: Label
var record_label: Label
var drive_option: OptionButton
var back_button: Button
var start_button: Button
var hint: Label
var lang_button: Button


func _ready() -> void:
	theme = UiStyle.menu_theme()
	var garage := GameState.get_garage()
	if garage:
		_cars = garage.cars
		_tyres = garage.tyres
	_build_ui()
	for c in _cars:
		car_list.add_item(c.display_name, _livery_swatch(c.livery))
	var car_idx := maxi(0, _cars.find(GameState.get_selected_car()))
	_tyre_index = maxi(0, _tyres.find(GameState.get_selected_tyre()))
	drive_option.select(drive_option.get_item_index(GameState.drivetrain))
	if not _cars.is_empty():
		car_list.select(car_idx)
		car_list.ensure_current_is_visible()
	car_list.item_selected.connect(func(_i): _refresh())
	drive_option.item_selected.connect(func(_i): _refresh())
	car_list.item_activated.connect(func(_i): _start())
	_apply_language()
	I18n.changed.connect(func(_l): _apply_language())
	car_list.grab_focus()


func _selected_car() -> CarDefinition:
	var sel := car_list.get_selected_items()
	return _cars[sel[0]] if not sel.is_empty() else null


func _select_tyre(i: int) -> void:
	if _tyres.is_empty():
		return
	_tyre_index = wrapi(i, 0, _tyres.size())
	_refresh()


func _refresh() -> void:
	var car := _selected_car()
	for i in tyre_cards.size():
		tyre_cards[i].selected = i == _tyre_index
		tyre_cards[i].queue_redraw()
	if car == null:
		return
	var tyre := _tyres[_tyre_index] if not _tyres.is_empty() else null
	preview.show_tyre(tyre)
	preview.show_car(car)
	name_label.text = car.display_name
	tagline_label.text = I18n.t(car.tagline)
	stats.set_car(car, tyre, _cars, _tyres)
	_show_record(car, tyre)
	if tyre:
		var mu := car.setup.tyre_grip * tyre.grip_coef
		tyre_desc.text = "%s\n%s\n%s" % [I18n.t(tyre.description),
			I18n.f("TYRE GRIP  μ %.2f × %.3f = %.2f", [car.setup.tyre_grip, tyre.grip_coef, mu]),
			I18n.f("WORKING RANGE  %s  ·  WEAR ×%.2f", [tyre.working_range_text(), tyre.wear_rate])]


## 這組車款 / 輪胎 / 驅動方式在本賽道的最快圈，以及整條賽道紀錄。
func _show_record(car: CarDefinition, tyre: TyreCompound) -> void:
	var t := GameState.get_selected_track()
	track_label.text = "%s · %s" % [t.display_name.to_upper(), t.country_code] if t else ""
	record_label.text = ""
	if t == null:
		return
	var combo := LapRecords.combo_key(car.id, tyre.id if tyre else "", drive_option.get_selected_id())
	var rec: Dictionary = LapRecords.get_record(t.id, combo)
	var best := UiStyle.fmt_time(rec.time) if not rec.is_empty() else I18n.t("NO RECORD YET")
	record_label.text = I18n.f("YOUR BEST (THIS SETUP)  %s", best)
	var tr: Dictionary = LapRecords.get_track_record(t.id)
	if not tr.is_empty() and tr != rec:
		record_label.text += "\n" + I18n.f("TRACK RECORD  %s  (%s)", [UiStyle.fmt_time(tr.time), LapRecords.describe(tr)])


func _apply_language() -> void:
	title.text = I18n.t("PRE-RACE SETUP")
	tyre_title.text = I18n.t("TYRES")
	preview_hint.text = I18n.t("DRAG TO ROTATE")
	drive_option.set_item_text(0, I18n.t("RWD · rear-wheel drive (higher top speed, easier to spin)"))
	drive_option.set_item_text(1, I18n.t("AWD · all-wheel drive (stable on exit, more grip on grass)"))
	back_button.text = I18n.t("◀  BACK")
	start_button.text = I18n.t("START  ▶")
	hint.text = I18n.t("↑↓ CAR · ←→ TYRES · X DRIVETRAIN · ENTER / A START · ESC / B BACK · F2 LANGUAGE")
	lang_button.text = "EN  ·  中文"
	for c in tyre_cards:
		c.queue_redraw()
	stats.queue_redraw()
	_refresh()


func _start() -> void:
	var car := _selected_car()
	if car == null:
		return
	GameState.selected_car = car
	GameState.selected_tyre = _tyres[_tyre_index] if not _tyres.is_empty() else null
	GameState.drivetrain = drive_option.get_selected_id() as CarSetup.Drivetrain
	get_tree().change_scene_to_file(LOADING_SCENE)


func _back() -> void:
	# 保留目前的選擇，下次進來時還在
	GameState.selected_car = _selected_car()
	GameState.selected_tyre = _tyres[_tyre_index] if not _tyres.is_empty() else null
	GameState.drivetrain = drive_option.get_selected_id() as CarSetup.Drivetrain
	get_tree().change_scene_to_file(TRACK_SELECT_SCENE)


func _input(event: InputEvent) -> void:
	# ←→ 換輪胎：在 _input 攔截，避免被清單的焦點導覽吃掉
	if event.is_action_pressed(&"ui_left", true):
		_select_tyre(_tyre_index - 1)
		accept_event()
	elif event.is_action_pressed(&"ui_right", true):
		_select_tyre(_tyre_index + 1)
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_drivetrain"):
		drive_option.select(1 - drive_option.selected)
		_refresh()
	elif event.is_action_pressed(&"ui_cancel"):
		_back()
	elif event.is_action_pressed(&"ui_accept") and not start_button.has_focus() and not back_button.has_focus():
		_start()


# ---------------------------------------------------------------- UI

## 清單左側的塗裝色塊。
static func _livery_swatch(color: Color) -> Texture2D:
	var img := Image.create(10, 34, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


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
	track_label = UiStyle.label("", UiStyle.mono_wide(), 16, UiStyle.TEXT_DIM)
	track_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(track_label)

	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override(&"separation", 28)
	vbox.add_child(hbox)

	# 左欄：車款清單 + 3D 展示台
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(620, 0)
	left.add_theme_constant_override(&"separation", 16)
	hbox.add_child(left)
	car_list = ItemList.new()
	car_list.auto_height = true
	car_list.add_theme_font_override(&"font", UiStyle.display())
	car_list.add_theme_font_size_override(&"font_size", 26)
	left.add_child(car_list)
	var stage := PanelContainer.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var stage_sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	stage_sb.content_margin_right = 18
	stage_sb.content_margin_bottom = 14
	stage.add_theme_stylebox_override(&"panel", stage_sb)
	left.add_child(stage)
	preview = CarPreview.new()
	stage.add_child(preview)
	preview_hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	preview_hint.size_flags_vertical = Control.SIZE_SHRINK_END
	preview_hint.size_flags_horizontal = Control.SIZE_SHRINK_END
	preview_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(preview_hint)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	sb.content_margin_left = 32
	sb.content_margin_right = 32
	sb.content_margin_top = 28
	sb.content_margin_bottom = 28
	card.add_theme_stylebox_override(&"panel", sb)
	hbox.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override(&"separation", 14)
	card.add_child(cv)

	name_label = UiStyle.label("", UiStyle.display(), 44)
	cv.add_child(name_label)
	tagline_label = UiStyle.label("", UiStyle.body(), 20, UiStyle.TEXT_DIM)
	cv.add_child(tagline_label)
	stats = StatBars.new()
	cv.add_child(stats)

	tyre_title = UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
	cv.add_child(tyre_title)
	var tyre_row := HBoxContainer.new()
	tyre_row.add_theme_constant_override(&"separation", 16)
	cv.add_child(tyre_row)
	for i in _tyres.size():
		var tc := TyreCard.new()
		tc.compound = _tyres[i]
		tc.clicked.connect(_select_tyre.bind(i))
		tyre_row.add_child(tc)
		tyre_cards.append(tc)
	tyre_desc = UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
	cv.add_child(tyre_desc)
	var record_gap := Control.new()
	record_gap.custom_minimum_size = Vector2(0, 12)
	cv.add_child(record_gap)
	record_label = UiStyle.label("", UiStyle.mono_wide(), 17, UiStyle.TEXT)
	cv.add_child(record_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_child(spacer)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 16)
	cv.add_child(bottom)
	drive_option = OptionButton.new()
	drive_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drive_option.add_item("", CarSetup.Drivetrain.RWD)
	drive_option.add_item("", CarSetup.Drivetrain.AWD)
	bottom.add_child(drive_option)
	back_button = Button.new()
	back_button.custom_minimum_size = Vector2(160, 56)
	back_button.add_theme_font_size_override(&"font_size", 22)
	var back_sb := UiStyle.panel(14, Color(1, 1, 1, 0.06))
	back_sb.content_margin_left = 20
	back_sb.content_margin_right = 20
	for st in [&"normal", &"hover", &"pressed", &"focus"]:
		back_button.add_theme_stylebox_override(st, back_sb)
	for c in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		back_button.add_theme_color_override(c, UiStyle.TEXT)
	back_button.pressed.connect(_back)
	bottom.add_child(back_button)
	start_button = Button.new()
	start_button.custom_minimum_size = Vector2(220, 56)
	start_button.add_theme_font_size_override(&"font_size", 28)
	start_button.pressed.connect(_start)
	bottom.add_child(start_button)

	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	vbox.add_child(hint)

	lang_button = Button.new()
	lang_button.focus_mode = Control.FOCUS_NONE
	lang_button.add_theme_font_override(&"font", UiStyle.body())
	lang_button.add_theme_font_size_override(&"font_size", 20)
	var lsb := UiStyle.panel(20, UiStyle.PANEL_SOLID)
	lsb.content_margin_left = 20
	lsb.content_margin_right = 20
	lsb.content_margin_top = 8
	lsb.content_margin_bottom = 8
	for st in [&"normal", &"hover", &"pressed", &"focus"]:
		lang_button.add_theme_stylebox_override(st, lsb)
	lang_button.add_theme_color_override(&"font_color", UiStyle.TEXT)
	lang_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	lang_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	lang_button.position += Vector2(-64, 56)
	lang_button.tooltip_text = "F2"
	lang_button.pressed.connect(I18n.toggle)
	add_child(lang_button)


## 三條能力值：極速、過彎（含輪胎抓地力）、加速。以清單中最小 / 最大值正規化。
class StatBars extends Control:
	var _rows: Array = []  # [label key, fill 0..1]

	func _init() -> void:
		custom_minimum_size = Vector2(0, 132)
		mouse_filter = MOUSE_FILTER_IGNORE

	func set_car(car: CarDefinition, tyre: TyreCompound, cars: Array[CarDefinition], tyres: Array[TyreCompound]) -> void:
		var coef := tyre.grip_coef if tyre else 1.0
		var coefs: Array = tyres.map(func(t): return t.grip_coef)
		if coefs.is_empty():
			coefs = [1.0]
		var corner_all: Array = []
		for c in cars:
			corner_all.append(c.cornering_score() * coefs.min())
			corner_all.append(c.cornering_score() * coefs.max())
		_rows = [
			["TOP SPEED", _norm(car.top_speed_score(), cars.map(func(c): return c.top_speed_score()))],
			["CORNERING", _norm(car.cornering_score() * coef, corner_all)],
			["ACCELERATION", _norm(car.acceleration_score(), cars.map(func(c): return c.acceleration_score()))],
		]
		queue_redraw()

	static func _norm(v: float, all: Array) -> float:
		var lo: float = all.min()
		var hi: float = all.max()
		if hi - lo < 0.0001:
			return 0.7
		return lerpf(0.3, 1.0, inverse_lerp(lo, hi, v))

	func _draw() -> void:
		var wide := UiStyle.mono_wide()
		var label_w := 220.0
		for i in _rows.size():
			var y := 20.0 + i * 42.0
			draw_string(wide, Vector2(0, y + 6), I18n.t(_rows[i][0]), HORIZONTAL_ALIGNMENT_LEFT, label_w, 15, UiStyle.TEXT_DIM)
			var r := Rect2(label_w, y - 4, size.x - label_w, 10)
			UiStyle.draw_round_rect(self, r, Color(1, 1, 1, 0.08), 5)
			var fill: float = _rows[i][1]
			UiStyle.draw_round_rect(self, Rect2(r.position, Vector2(r.size.x * fill, r.size.y)), UiStyle.LIME, 5)


## 一張輪胎卡：彩色胎圈 + 字母 + 名稱 + 抓地力係數。
class TyreCard extends Control:
	signal clicked
	var compound: TyreCompound
	var selected := false

	func _init() -> void:
		custom_minimum_size = Vector2(190, 200)
		mouse_default_cursor_shape = CURSOR_POINTING_HAND

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			clicked.emit()
			accept_event()

	func _draw() -> void:
		if compound == null:
			return
		var r := Rect2(Vector2.ZERO, size)
		UiStyle.draw_round_rect(self, r, Color(1, 1, 1, 0.1) if selected else UiStyle.PANEL_INNER, 18, UiStyle.LIME if selected else UiStyle.LINE)
		var c := Vector2(size.x * 0.5, 74)
		draw_circle(c, 48, Color(0.07, 0.07, 0.08))
		draw_arc(c, 42, 0, TAU, 48, compound.color, 7.0, true)
		draw_circle(c, 26, Color(0.16, 0.16, 0.18))
		draw_string(UiStyle.display(), c + Vector2(-48, 12), compound.letter, HORIZONTAL_ALIGNMENT_CENTER, 96, 30, compound.color)
		var text_c := UiStyle.TEXT if selected else UiStyle.TEXT_DIM
		draw_string(UiStyle.display(), Vector2(0, 156), I18n.t(compound.display_name), HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, text_c)
		draw_string(UiStyle.mono(), Vector2(0, 184), "×%.3f" % compound.grip_coef, HORIZONTAL_ALIGNMENT_CENTER, size.x, 17, UiStyle.LIME if selected else UiStyle.TEXT_FAINT)
