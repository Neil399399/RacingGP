class_name HudStartLights
extends Control
## 起跑燈：五組紅燈依序亮起，全部熄滅即起跑。

var lit := 0
const W := 520.0
const H := 150.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H + 70)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func set_lit(n: int) -> void:
	lit = n
	queue_redraw()


func _draw() -> void:
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), Color(0.06, 0.065, 0.08, 0.95), 75, UiStyle.LINE)
	for i in 5:
		var cx := 72.0 + i * 94.0
		for row in 2:
			var c := Vector2(cx, 44 + row * 62)
			var on := i < lit
			if on:
				draw_circle(c, 34, Color(1, 0.1, 0.15, 0.18))
			draw_circle(c, 26, UiStyle.RED if on else Color(0.25, 0.05, 0.07))
	var cap := Rect2(-40, H + 16, W + 80, 50)
	UiStyle.draw_round_rect(self, cap, UiStyle.PANEL, 25, UiStyle.LINE)
	draw_string(UiStyle.display(), Vector2(cap.position.x, cap.position.y + 34), I18n.t("HOLD THE THROTTLE · GO WHEN THE LIGHTS GO OUT"), HORIZONTAL_ALIGNMENT_CENTER, cap.size.x, 22, UiStyle.TEXT)
