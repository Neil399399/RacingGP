class_name CareerStandings
extends Control
## 生涯積分榜：名次、車手、車款、分站冠軍數、積分。列高依車手人數縮放，全部放得下。

const HEAD := 40.0
const MAX_ROW := 42.0

var career: Career


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func show_career(p_career: Career) -> void:
	career = p_career
	queue_redraw()


func _draw() -> void:
	if career == null:
		return
	var w := size.x
	var cols := [[8.0, 50.0, "POS", HORIZONTAL_ALIGNMENT_RIGHT], [86.0, 230.0, "DRIVER", HORIZONTAL_ALIGNMENT_LEFT],
		[320.0, 230.0, "CAR", HORIZONTAL_ALIGNMENT_LEFT], [w - 210.0, 90.0, "WINS", HORIZONTAL_ALIGNMENT_RIGHT],
		[w - 116.0, 96.0, "PTS", HORIZONTAL_ALIGNMENT_RIGHT]]
	for c: Array in cols:
		draw_string(UiStyle.mono_wide(), Vector2(c[0], 24), I18n.t(c[2]), c[3], c[1], 13, UiStyle.TEXT_DIM)
	var order := career.standings()
	var row := minf(MAX_ROW, (size.y - HEAD) / order.size())
	for i in order.size():
		var d := order[i]
		var me := d == Career.PLAYER
		var y := HEAD + i * row
		UiStyle.draw_round_rect(self, Rect2(0, y + 1, w, row - 3), UiStyle.ACCENT if me else Color(1, 1, 1, 0.07 if i % 2 == 0 else 0.03), 8)
		var col := UiStyle.ON_ACCENT if me else UiStyle.TEXT
		var dim := col if me else UiStyle.TEXT_DIM
		var values := [str(i + 1), PlayerName.display() if me else career.drivers[d].name, Career.find_car(career.drivers[d].car).display_name,
			str(career.wins(d)), str(career.points(d))]
		for k in cols.size():
			var number := k in [0, 3, 4]
			draw_string(UiStyle.mono() if number else UiStyle.body(), Vector2(cols[k][0], y + row * 0.5 + 6.0), values[k],
				cols[k][3], cols[k][1], 17 if k != 2 else 15, dim if k in [2, 3] else col)
