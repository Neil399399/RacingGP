class_name SplitResults
extends ColorRect
## 分割畫面的結算成績：四台車的名次、總時間與最快圈，和「再來一場」等按鈕。
## 只負責顯示與送出訊號，實際動作由 SplitRace 處理。

signal again_requested
signal players_requested
signal main_menu_requested

const ROW := 84.0
const TABLE_W := 1240.0
const BUTTON_TEXTS: Array[String] = ["RACE AGAIN", "CHANGE CARS", "MAIN MENU"]
## 出現後先擋一秒按鍵，免得還在按的人直接跳過成績
const LOCK_TIME := 1.0

var buttons: Array[Button] = []

var _director: RaceDirector
var _seats: Array[SplitSeat] = []
var _title := UiStyle.label("", UiStyle.display(), 72)
var _info := UiStyle.label("", UiStyle.body(), 22, UiStyle.TEXT_DIM)
var _table := Control.new()
var _lock := 0.0


func _init() -> void:
	color = Color(UiStyle.BG, 0.94)
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	visible = false


func _ready() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(PRESET_FULL_RECT)
	center.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 16)
	center.add_child(box)
	for l: Label in [_title, _info]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	_table.custom_minimum_size = Vector2(TABLE_W, 50.0 + ROW * SplitRace.CARS)
	_table.mouse_filter = MOUSE_FILTER_IGNORE
	_table.draw.connect(_draw_table)
	box.add_child(_table)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 16)
	box.add_child(row)
	for it: Array in [[again_requested, true], [players_requested, false], [main_menu_requested, false]]:
		var b := MenuItemButton.new(it[1])
		b.custom_minimum_size = Vector2(340, 64)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.disabled = true
		b.focus_mode = FOCUS_NONE
		b.pressed.connect((it[0] as Signal).emit)
		row.add_child(b)
		buttons.append(b)
	I18n.changed.connect(func(_l): _update_text())


func open(director: RaceDirector, seats: Array[SplitSeat]) -> void:
	_director = director
	_seats = seats
	visible = true
	_lock = LOCK_TIME
	_update_text()


func _process(delta: float) -> void:
	if not visible:
		return
	_table.queue_redraw()  # 還在跑的 AI 會陸續完賽
	_update_title()  # 有罰時的話冠軍可能換人
	if _lock > 0.0:
		_lock -= delta
		if _lock <= 0.0:
			for b in buttons:
				b.disabled = false
				b.focus_mode = FOCUS_ALL
			for i in buttons.size():
				buttons[i].focus_neighbor_left = buttons[i].get_path_to(buttons[i - 1])
				buttons[i].focus_neighbor_right = buttons[i].get_path_to(buttons[(i + 1) % buttons.size()])
		return
	if get_viewport().gui_get_focus_owner() == null and not InputSetup.is_controller_setup_open():
		buttons[0].grab_focus()


func _update_text() -> void:
	if _director == null:
		return
	_update_title()
	_info.text = "%s   ·   %s" % [I18n.t(_director.track.def.display_name), I18n.f("%d LAPS", _director.settings.laps)]
	for i in buttons.size():
		buttons[i].text = I18n.t(BUTTON_TEXTS[i])


func _update_title() -> void:
	_title.text = I18n.f("P%d WINS", _seat_of(_director.order[0]).number)


func _seat_of(e: RaceEntry) -> SplitSeat:
	return _seats[_director.entries.find(e)]


func _draw_table() -> void:
	if _director == null or _director.order.is_empty():
		return
	var t := _table
	var wide := UiStyle.mono_wide()
	var mono := UiStyle.mono()
	for c: Array in [[24, 60, "POS", HORIZONTAL_ALIGNMENT_CENTER], [120, 200, "DRIVER", HORIZONTAL_ALIGNMENT_LEFT], [330, 330, "CAR", HORIZONTAL_ALIGNMENT_LEFT],
			[660, 90, "TYRES", HORIZONTAL_ALIGNMENT_CENTER], [770, 220, "TIME", HORIZONTAL_ALIGNMENT_RIGHT], [1010, 206, "BEST LAP", HORIZONTAL_ALIGNMENT_RIGHT]]:
		t.draw_string(wide, Vector2(c[0], 34), I18n.t(c[2]), c[3], c[1], 16, UiStyle.TEXT_DIM)
	var fastest := INF
	for e in _director.entries:
		fastest = minf(fastest, e.best_lap)
	for i in _director.order.size():
		var e := _director.order[i]
		var seat := _seat_of(e)
		var c: Color = SplitPlayer.COLORS[seat.number - 1]
		var y := 50.0 + i * ROW
		var by := y + 50.0
		UiStyle.draw_round_rect(t, Rect2(0, y, TABLE_W, ROW - 8), Color(c, 0.22) if seat.last_pad >= 0 else Color(1, 1, 1, 0.05), 14, c if i == 0 else Color(0, 0, 0, 0))
		t.draw_string(UiStyle.display(), Vector2(24, by + 4), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 60, 44, UiStyle.TEXT)
		t.draw_string(UiStyle.display(), Vector2(120, by), seat.player_name(), HORIZONTAL_ALIGNMENT_LEFT, 200, 32, c)
		t.draw_string(UiStyle.body(), Vector2(330, by - 3), e.car_def.display_name, HORIZONTAL_ALIGNMENT_LEFT, 330, 23, UiStyle.TEXT)
		t.draw_circle(Vector2(705, y + 38), 19, Color(0.07, 0.07, 0.08))
		t.draw_string(UiStyle.display(), Vector2(675, by - 3), e.tyre.letter, HORIZONTAL_ALIGNMENT_CENTER, 60, 25, e.tyre.color)
		t.draw_string(mono, Vector2(770, by - 1), RaceResults.result_text(_director, i), HORIZONTAL_ALIGNMENT_RIGHT, 220, 26, UiStyle.TEXT if e.finished else UiStyle.TEXT_DIM)
		if e.penalty > 0.0:
			t.draw_string(mono, Vector2(765, by - 3), I18n.f("+%d s", int(e.penalty)), HORIZONTAL_ALIGNMENT_LEFT, 70, 17, UiStyle.RED)
		t.draw_string(mono, Vector2(1010, by - 1), UiStyle.fmt_time(e.best_lap), HORIZONTAL_ALIGNMENT_RIGHT, 206, 26, UiStyle.PURPLE if e.best_lap == fastest and fastest < INF else UiStyle.TEXT)
