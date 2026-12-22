class_name HudTyreCard
extends Control
## 左下輪胎卡：配方、四輪胎溫（藍 = 冷、白 = 工作範圍、紅 = 過熱）與磨耗。

var car: CarController

const W := 300.0
const H := 236.0
const COLD := Color("3d8bff")


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


## 依胎溫相對於工作範圍取顏色。
static func temp_color(tyre: TyreCompound, t: float) -> Color:
	var lo := tyre.optimal_temp_c - tyre.temp_window_c
	var hi := tyre.optimal_temp_c + tyre.temp_window_c
	if t < lo:
		return COLD.lerp(UiStyle.NORMAL, clampf(1.0 - (lo - t) / 30.0, 0.0, 1.0) * 0.5)
	if t > hi:
		return UiStyle.YELLOW.lerp(UiStyle.RED, clampf((t - hi) / 15.0, 0.0, 1.0))
	return UiStyle.NORMAL


func _draw() -> void:
	if car == null or car.tyre == null:
		return
	var tyre := car.tyre
	var wide := UiStyle.mono_wide()
	var mono := UiStyle.mono()
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.PANEL, 20, UiStyle.LINE)
	# 標題：配方
	var c := Vector2(30, 30)
	draw_circle(c, 13, Color(0, 0, 0, 0.45))
	draw_arc(c, 11, 0, TAU, 24, tyre.color, 3.0, true)
	draw_string(wide, c + Vector2(-13, 5), tyre.letter, HORIZONTAL_ALIGNMENT_CENTER, 26, 13, tyre.color)
	draw_string(wide, Vector2(52, 35), I18n.t(tyre.display_name), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiStyle.TEXT)
	draw_string(wide, Vector2(W - 16 - 140, 35), tyre.working_range_text(), HORIZONTAL_ALIGNMENT_RIGHT, 140, 12, UiStyle.TEXT_DIM)

	# 車身示意
	var body := Rect2(W * 0.5 - 14, 60, 28, 150)
	UiStyle.draw_round_rect(self, body, Color(1, 1, 1, 0.06), 10)
	var temps := car.tyre_temps()
	var wears := car.tyre_wears()
	var tw := 46.0
	var th := 70.0
	for i in 4:
		var left := i % 2 == 0
		var front := i < 2
		var x := W * 0.5 - 14 - 18 - tw if left else W * 0.5 + 14 + 18
		var y := 60.0 if front else 142.0
		var r := Rect2(x, y, tw, th)
		var col := temp_color(tyre, temps[i])
		UiStyle.draw_round_rect(self, r, Color(col, 0.85), 10)
		# 胎溫
		draw_string(mono, Vector2(r.position.x, r.position.y + 42), "%d°" % int(round(temps[i])), HORIZONTAL_ALIGNMENT_CENTER, tw, 17, UiStyle.BG)
		# 磨耗：外側文字 + 輪胎下方剩餘胎面條
		var life := 1.0 - wears[i]
		var tx := r.position.x - 64 if left else r.end.x + 8
		draw_string(mono, Vector2(tx, r.position.y + 42), "%d%%" % int(round(life * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT if left else HORIZONTAL_ALIGNMENT_LEFT, 56, 14, UiStyle.RED if wears[i] > 0.7 else UiStyle.TEXT_DIM)
		var bar := Rect2(r.position.x + 6, r.end.y - 10, tw - 12, 4)
		UiStyle.draw_round_rect(self, bar, Color(0, 0, 0, 0.35), 2)
		UiStyle.draw_round_rect(self, Rect2(bar.position, Vector2(bar.size.x * life, bar.size.y)), UiStyle.BG, 2)
