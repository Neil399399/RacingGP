class_name RaceResults
extends ColorRect
## 完賽成績表：玩家通過終點後出現；還在跑的車會陸續補上成績。
## 只負責顯示與送出訊號，實際動作由 Race 處理。

signal again_requested
signal settings_requested
signal career_requested
signal main_menu_requested

const ROW := 35.0
const TABLE_W := 1180.0
## 生涯賽事在右邊多一欄積分
const POINTS_W := 130.0
## 按鈕文字，順序同 buttons
const BUTTON_TEXTS: Array[String] = ["RACE AGAIN", "RACE SETTINGS", "CONTINUE", "MAIN MENU"]

var director: RaceDirector
var title: Label
var info: Label
var hint: Label
var table: Control
var buttons: Array[Button] = []
var _refresh := 0.0


func _init() -> void:
	color = Color(0.03, 0.035, 0.05, 0.82)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func _ready() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 10)
	center.add_child(box)
	title = UiStyle.label("", UiStyle.display(), 60)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	info = UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(info)
	table = Control.new()
	table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	table.draw.connect(_draw_table)
	box.add_child(table)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	box.add_child(gap)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 16)
	box.add_child(row)
	for it: Array in [[again_requested, true], [settings_requested, false], [career_requested, true], [main_menu_requested, false]]:
		var b := MenuItemButton.new(it[1])
		b.custom_minimum_size = Vector2(340, 60)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect((it[0] as Signal).emit)
		row.add_child(b)
		buttons.append(b)
	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	I18n.changed.connect(func(_l): _update_text())
	InputSetup.device_changed.connect(func(_k): _update_text())


func open(p_director: RaceDirector) -> void:
	director = p_director
	table.custom_minimum_size = Vector2(_table_width(), 44.0 + ROW * director.entries.size())
	# 生涯的一站只比一次，成績已經算進積分
	var in_career := director.settings.career != null
	var again := not in_career and not director.settings.is_online()
	buttons[0].visible = again
	buttons[1].visible = again
	buttons[2].visible = not again
	_link_focus()
	visible = true
	_update_text()
	_shown_buttons()[0].grab_focus.call_deferred()


func _shown_buttons() -> Array[Button]:
	return buttons.filter(func(b: Button) -> bool: return b.visible)


func _table_width() -> float:
	return TABLE_W + (POINTS_W if director.settings.career else 0.0)


func _link_focus() -> void:
	var shown := _shown_buttons()
	for i in shown.size():
		var b := shown[i]
		b.focus_neighbor_left = b.get_path_to(shown[wrapi(i - 1, 0, shown.size())])
		b.focus_neighbor_right = b.get_path_to(shown[wrapi(i + 1, 0, shown.size())])
		b.focus_neighbor_top = b.get_path_to(b)
		b.focus_neighbor_bottom = b.get_path_to(b)


func _update_text() -> void:
	if director == null:
		return
	_update_title()
	var online := director.settings.is_online()
	info.text = "%s   ·   %s   ·   %s" % [I18n.t(director.track.def.display_name).to_upper(), I18n.f("%d LAPS", director.settings.laps),
		I18n.t("ONLINE RACE" if online else RaceSettings.LEVEL_NAMES[director.settings.level])]
	for i in buttons.size():
		buttons[i].text = I18n.t(BUTTON_TEXTS[i])
	if online:
		buttons[2].text = I18n.t("BACK TO THE ROOM")
	hint.text = I18n.t("D-PAD SELECT · A CONFIRM" if InputSetup.is_using_joypad() else "←→ SELECT · ENTER CONFIRM · CLICK OR TAP")
	table.queue_redraw()


## 有罰時的時候，後面的車完賽後名次還會變。
func _update_title() -> void:
	title.text = I18n.f("YOU FINISHED P%d", director.player.position) if director.entries.size() > 1 else I18n.t("RACE FINISHED")


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.25
		_update_title()
		table.queue_redraw()
	if InputSetup.is_controller_setup_open():
		return
	var f := get_viewport().gui_get_focus_owner()
	if f == null or not is_ancestor_of(f):
		_shown_buttons()[0].grab_focus()


func _draw_table() -> void:
	if director == null:
		return
	var wide := UiStyle.mono_wide()
	var mono := UiStyle.mono()
	var body := UiStyle.body()
	var cols := [[20, 50, "POS", HORIZONTAL_ALIGNMENT_RIGHT], [110, 260, "DRIVER", HORIZONTAL_ALIGNMENT_LEFT], [390, 260, "CAR", HORIZONTAL_ALIGNMENT_LEFT],
		[660, 80, "TYRES", HORIZONTAL_ALIGNMENT_CENTER], [760, 200, "TIME", HORIZONTAL_ALIGNMENT_RIGHT], [980, 180, "BEST LAP", HORIZONTAL_ALIGNMENT_RIGHT]]
	var in_career := director.settings.career != null
	if in_career:
		cols.append([TABLE_W, POINTS_W - 20.0, "PTS", HORIZONTAL_ALIGNMENT_RIGHT])
	for c: Array in cols:
		table.draw_string(wide, Vector2(c[0], 28), I18n.t(c[2]), c[3], c[1], 13, UiStyle.TEXT_DIM)
	var fastest := INF
	for e in director.entries:
		fastest = minf(fastest, e.best_lap)
	var y := 44.0
	for i in director.order.size():
		var e := director.order[i]
		var me := e.is_player
		UiStyle.draw_round_rect(table, Rect2(0, y + 1, _table_width(), ROW - 3), UiStyle.ACCENT if me else Color(1, 1, 1, 0.07 if i % 2 == 0 else 0.03), 8)
		var col := UiStyle.ON_ACCENT if me else UiStyle.TEXT
		var dim := col if me else UiStyle.TEXT_DIM
		var by := y + 24.0
		table.draw_string(mono, Vector2(20, by), str(i + 1), HORIZONTAL_ALIGNMENT_RIGHT, 50, 18, col)
		table.draw_string(body, Vector2(110, by), PlayerName.display() if me else e.driver_name, HORIZONTAL_ALIGNMENT_LEFT, 260, 18, col)
		table.draw_string(body, Vector2(390, by), e.car_def.display_name, HORIZONTAL_ALIGNMENT_LEFT, 260, 16, dim)
		table.draw_circle(Vector2(700, y + ROW * 0.5 - 1.0), 11.0, Color(0.07, 0.07, 0.08))
		table.draw_string(UiStyle.display(), Vector2(680, by), e.tyre.letter, HORIZONTAL_ALIGNMENT_CENTER, 40, 16, e.tyre.color)
		table.draw_string(mono, Vector2(760, by), result_text(director, i), HORIZONTAL_ALIGNMENT_RIGHT, 200, 17, col if e.finished else dim)
		if e.penalty > 0.0:
			table.draw_string(mono, Vector2(760, by), I18n.f("+%d s", int(e.penalty)), HORIZONTAL_ALIGNMENT_LEFT, 80, 14, col if me else UiStyle.RED)
		var best_col := UiStyle.PURPLE if e.best_lap == fastest and not me else col
		table.draw_string(mono, Vector2(980, by), UiStyle.fmt_time(e.best_lap), HORIZONTAL_ALIGNMENT_RIGHT, 180, 17, best_col)
		var points := Career.points_for(i)
		if in_career and points > 0:
			table.draw_string(mono, Vector2(TABLE_W, by), "+%d" % points, HORIZONTAL_ALIGNMENT_RIGHT, POINTS_W - 20.0, 17, col)
		y += ROW


## 第 i 名的成績（含罰時）：冠軍是總時間，其他人是差距。分割畫面的成績表也用。
static func result_text(director: RaceDirector, i: int) -> String:
	var e := director.order[i]
	if e.retired:
		return I18n.t("LEFT")
	if not e.finished:
		return I18n.t("ON TRACK")
	var first := director.order[0]
	# 前面的車還沒過線（估計會因為罰時排在它後面）時也先顯示總時間
	if i == 0 or not first.finished:
		return UiStyle.fmt_time(e.total_time())
	if e.laps_done < first.laps_done:
		return I18n.f("+%d LAP", first.laps_done - e.laps_done)
	return "+%.3f" % (e.total_time() - first.total_time())
