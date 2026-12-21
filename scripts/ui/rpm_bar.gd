class_name RpmBar
extends Control
## F1 風格的換檔燈 + 轉速條（自行繪製，不產生額外節點）。

@export var leds := 15
@export var min_rpm := 4000.0
@export var max_rpm := 15000.0
## 從這個轉速開始亮燈
@export var lights_start_rpm := 10500.0

var rpm := 4000.0:
	set(v):
		if absf(v - rpm) > 20.0:
			rpm = v
			queue_redraw()

const GREEN := Color(0.1, 0.9, 0.2)
const RED := Color(1.0, 0.1, 0.1)
const BLUE := Color(0.3, 0.45, 1.0)
const OFF := Color(1, 1, 1, 0.08)


func _draw() -> void:
	var w := size.x
	var bar_h := size.y * 0.35
	# 連續轉速條
	draw_rect(Rect2(0, size.y - bar_h, w, bar_h), Color(0, 0, 0, 0.45))
	var t := clampf(inverse_lerp(min_rpm, max_rpm, rpm), 0.0, 1.0)
	var col := GREEN.lerp(RED, clampf((t - 0.6) / 0.35, 0.0, 1.0))
	draw_rect(Rect2(0, size.y - bar_h, w * t, bar_h), col)
	# 換檔燈
	var led_h := size.y - bar_h - 6.0
	var gap := 4.0
	var led_w := (w - gap * (leds - 1)) / leds
	var lit := int(round(clampf(inverse_lerp(lights_start_rpm, max_rpm - 500.0, rpm), 0.0, 1.0) * leds))
	var flash := rpm >= max_rpm - 500.0 and int(Time.get_ticks_msec() / 80) % 2 == 0
	for i in leds:
		var c := OFF
		if flash:
			c = BLUE
		elif i < lit:
			c = GREEN if i < 5 else (RED if i < 10 else BLUE)
		draw_rect(Rect2(i * (led_w + gap), 0, led_w, led_h), c)
