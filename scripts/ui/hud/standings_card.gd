class_name HudStandingsCard
extends Control
## 比賽名次表：名次、車手、和前一台車的時間差。車太多時顯示前三名與玩家前後幾名。

const W := 300.0
const ROW := 34.0
const PAD := 10.0

var director: RaceDirector
## 最多顯示幾列（觸控版面較少）
var max_rows := 11:
	set(v):
		max_rows = v
		_resize()

var _refresh := 0.0


func _init() -> void:
	custom_minimum_size = Vector2(W, 0)
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false


func setup(p_director: RaceDirector) -> void:
	director = p_director
	visible = true
	_resize()


func _resize() -> void:
	if director:
		size = Vector2(W, PAD * 2.0 + ROW * mini(max_rows, director.entries.size()))


func _process(delta: float) -> void:
	_refresh -= delta
	if director and _refresh <= 0.0:
		_refresh = 0.2
		queue_redraw()


## 要顯示的名次（0 起算）。
static func rows_for(total: int, player_pos: int, rows: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if total <= rows:
		for i in total:
			out.append(i)
		return out
	var top := 3 if rows >= 8 else 1
	var window := rows - top
	var from := clampi(player_pos - window / 2, top, total - window)
	for i in top:
		out.append(i)
	for i in window:
		out.append(from + i)
	return out


func _draw() -> void:
	if director == null or director.order.is_empty():
		return
	UiStyle.draw_round_rect(self, Rect2(Vector2.ZERO, size), UiStyle.PANEL, 16, UiStyle.LINE)
	var mono := UiStyle.mono()
	var body := UiStyle.body()
	var y := PAD
	var prev := -1
	for i in rows_for(director.order.size(), director.player.position - 1, max_rows):
		var e := director.order[i]
		var me := e.is_player
		if prev >= 0 and i != prev + 1:
			draw_line(Vector2(16, y), Vector2(W - 16, y), Color(1, 1, 1, 0.25), 1.0)
		if me:
			UiStyle.draw_round_rect(self, Rect2(6, y + 1, W - 12, ROW - 2), UiStyle.ACCENT, 8)
		var col := UiStyle.ON_ACCENT if me else UiStyle.TEXT
		var dim := Color(UiStyle.ON_ACCENT, 0.75) if me else UiStyle.TEXT_DIM
		draw_string(mono, Vector2(10, y + 24), str(i + 1), HORIZONTAL_ALIGNMENT_RIGHT, 28, 16, col)
		draw_rect(Rect2(48, y + 9, 4, ROW - 18), e.car_def.livery.lightened(0.15) if not me else UiStyle.ON_ACCENT)
		draw_string(body, Vector2(62, y + 24), e.driver_name if not me else PlayerName.display(), HORIZONTAL_ALIGNMENT_LEFT, 140, 17, col)
		draw_string(mono, Vector2(W - 16 - 90, y + 24), _gap_text(i), HORIZONTAL_ALIGNMENT_RIGHT, 90, 15, dim)
		prev = i
		y += ROW


func _gap_text(i: int) -> String:
	var e := director.order[i]
	if e.finished and i > 0:
		return I18n.t("FIN")
	if i == 0:
		return I18n.t("FIN") if e.finished else I18n.t("LEADER")
	var ahead := director.order[i - 1]
	var laps := int((ahead.distance - e.distance) / director.track.geometry.length)
	if laps > 0:
		return I18n.f("+%d LAP", laps)
	var g := e.gap_to(ahead)
	return "+%.1f" % maxf(g, 0.0) if not is_nan(g) else ""
