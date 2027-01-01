class_name LeaderboardTable
extends Control
## 線上排行榜的表格：前幾名，自己不在裡面就另外接在最下面。資料格式見 Leaderboard.fetch()。

const HEAD := 40.0
const MAX_ROW := 44.0
const GAP := 14.0

var board := {}


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true


func show_board(p_board: Dictionary) -> void:
	board = p_board
	queue_redraw()


func _draw() -> void:
	var top: Array = board.get("top", [])
	if top.is_empty():
		return
	var w := size.x
	var cols := [[8.0, 50.0, "POS", HORIZONTAL_ALIGNMENT_RIGHT], [86.0, 250.0, "DRIVER", HORIZONTAL_ALIGNMENT_LEFT],
		[346.0, 220.0, "CAR", HORIZONTAL_ALIGNMENT_LEFT], [576.0, 60.0, "TYRE", HORIZONTAL_ALIGNMENT_CENTER],
		[656.0, 70.0, "DRIVE", HORIZONTAL_ALIGNMENT_CENTER], [w - 300.0, 140.0, "LAP TIME", HORIZONTAL_ALIGNMENT_RIGHT],
		[w - 136.0, 116.0, "GAP", HORIZONTAL_ALIGNMENT_RIGHT]]
	for c: Array in cols:
		draw_string(UiStyle.mono_wide(), Vector2(c[0], 24), I18n.t(c[2]), c[3], c[1], 13, UiStyle.TEXT_DIM)
	var rows := top.duplicate()
	var me: Variant = board.get("me")
	var below: bool = me != null and int(me.rank) > top.size()
	if below:
		rows.append(me)
	var h := minf(MAX_ROW, (size.y - HEAD - (GAP if below else 0.0)) / rows.size())
	for i in rows.size():
		var row: Dictionary = rows[i]
		var y := HEAD + i * h + (GAP if below and i == rows.size() - 1 else 0.0)
		var mine: bool = row.get("me") == true
		UiStyle.draw_round_rect(self, Rect2(0, y + 1, w, h - 3), UiStyle.ACCENT if mine else Color(1, 1, 1, 0.07 if i % 2 == 0 else 0.03), 8)
		var col := UiStyle.ON_ACCENT if mine else UiStyle.TEXT
		var dim := col if mine else UiStyle.TEXT_DIM
		var names := LapRecords.part_names(row.car, row.tyre)
		var gap: float = row.time - top[0].time
		var values := [str(int(row.rank)), PlayerName.clean(row.name), names[0], names[1], row.drive.to_upper(),
			UiStyle.fmt_time(row.time), "" if int(row.rank) == 1 else "+%.3f" % gap]
		for k in cols.size():
			draw_string(UiStyle.body(), Vector2(cols[k][0], y + h * 0.5 + 6.0), values[k], cols[k][3], cols[k][1],
				17 if k in [0, 1, 5] else 15, col if k in [0, 1, 5] else dim)
