class_name StatBars
extends Control
## 三條能力值：極速、過彎（含輪胎抓地力）、加速。以清單中最小 / 最大值正規化。
## 單人選車頁與分割畫面的玩家入座頁共用。

var row_height := 42.0
var label_width := 220.0
var font_size := 15
var color := UiStyle.ACCENT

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
	for i in _rows.size():
		var y := 20.0 + i * row_height
		draw_string(wide, Vector2(0, y + 6), I18n.t(_rows[i][0]), HORIZONTAL_ALIGNMENT_LEFT, label_width, font_size, UiStyle.TEXT_DIM)
		var r := Rect2(label_width, y - 4, size.x - label_width, 10)
		UiStyle.draw_round_rect(self, r, Color(1, 1, 1, 0.08), 5)
		var fill: float = _rows[i][1]
		UiStyle.draw_round_rect(self, Rect2(r.position, Vector2(r.size.x * fill, r.size.y)), color, 5)
