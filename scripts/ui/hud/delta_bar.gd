class_name HudDeltaBar
extends Control
## 上方中央的 Delta 條：與最佳圈比較，快 = 綠色往左，慢 = 紅色往右。

var timer: LapTimer
const W := 560.0
const H := 40.0
const RANGE := 1.0  ## 滿格代表 ±1 秒


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	var d := timer.delta_to_best if timer else NAN
	var cy := H * 0.5
	UiStyle.draw_round_rect(self, Rect2(0, cy - 5, W, 10), Color(0, 0, 0, 0.55), 5)
	if not is_nan(d):
		var frac := clampf(absf(d) / RANGE, 0.0, 1.0)
		var bar_len := (W * 0.5 - 70.0) * frac
		var c := UiStyle.GREEN if d < 0.0 else UiStyle.RED
		var x0 := W * 0.5 - 70.0 - bar_len if d < 0.0 else W * 0.5 + 70.0
		UiStyle.draw_round_rect(self, Rect2(x0, cy - 5, bar_len, 10), c, 5)
	UiStyle.draw_round_rect(self, Rect2(W * 0.5 - 70, 0, 140, H), UiStyle.PANEL_SOLID, 20, UiStyle.LINE)
	var col := UiStyle.TEXT_DIM
	if not is_nan(d):
		col = UiStyle.GREEN if d < 0.0 else UiStyle.RED
	draw_string(UiStyle.mono(), Vector2(W * 0.5 - 70, 27), UiStyle.fmt_delta(d), HORIZONTAL_ALIGNMENT_CENTER, 140, 18, col)
