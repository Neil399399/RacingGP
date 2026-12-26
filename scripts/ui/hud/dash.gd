class_name HudDash
extends Control
## 底部中央儀表：轉速燈條、TC 指示、驅動 / 輪胎、時速、油門 / 煞車條、檔位方塊、煞車平衡、Delta。
## 直線模式燈在輪胎配方上方；有對手時加高一排放超車模式的電量。兩個燈都由 Hud 放上去。

var car: CarController
var timer: LapTimer

const W := 940.0
const H := 156.0
## 有超車模式那一排時的高度，和那一排的範圍
const H_OVERTAKE := 204.0
const OVERTAKE := Rect2(24, 152, W - 48.0, HudOvertakeLight.H)
## 直線模式燈的左上角
const STRAIGHT := Vector2(160, 46)
const SEGMENTS := 24


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


## 轉速燈條亮幾格。
static func rev_lit(p_car: CarController, segments: int) -> int:
	var s := p_car.setup
	return int(round(clampf(inverse_lerp(s.idle_rpm, s.redline_rpm, p_car.rpm), 0.0, 1.0) * segments))


## 該升檔時整條閃爍；回傳目前是否為閃亮的那一刻。
static func shift_flash(p_car: CarController) -> bool:
	return p_car.rpm > p_car.setup.upshift_rpm and int(Time.get_ticks_msec() / 70) % 2 == 0


static func rev_color(i: int, lit: int, segments: int, flash: bool) -> Color:
	if flash:
		return UiStyle.INFO
	if i >= lit:
		return Color(1, 1, 1, 0.08)
	var f := float(i) / segments
	return UiStyle.NORMAL if f < 0.55 else (UiStyle.YELLOW if f < 0.8 else UiStyle.RED)


static func gear_text(gear: int) -> String:
	return "R" if gear < 0 else ("N" if gear == 0 else str(gear))


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	if car == null:
		return
	var disp := UiStyle.display()
	var mono := UiStyle.mono()
	var wide := UiStyle.mono_wide()
	UiStyle.draw_round_rect(self, Rect2(Vector2.ZERO, size), UiStyle.PANEL, 24, UiStyle.LINE)

	# 轉速燈條
	var lit := rev_lit(car, SEGMENTS)
	var limiter := shift_flash(car)
	var sx := 26.0
	var sw := (W - 52.0 - (SEGMENTS - 1) * 4.0) / SEGMENTS
	for i in SEGMENTS:
		var c := rev_color(i, lit, SEGMENTS, limiter)
		UiStyle.draw_round_rect(self, Rect2(sx + i * (sw + 4.0), 14, sw, 6), c, 3)

	# TC 圖示
	var tc_on := car.tc_level > 0
	var cutting := car.tc_cut > 0.03
	var icon_c := Vector2(62, 92)
	draw_circle(icon_c, 26, Color(0, 0, 0, 0.35))
	draw_arc(icon_c, 26, 0, TAU, 32, UiStyle.ACCENT if cutting else (UiStyle.TEXT if tc_on else UiStyle.TEXT_FAINT), 3.0, true)
	draw_string(wide, icon_c + Vector2(-26, 6), "TC", HORIZONTAL_ALIGNMENT_CENTER, 52, 15, UiStyle.ACCENT if cutting else (UiStyle.TEXT if tc_on else UiStyle.TEXT_FAINT))
	draw_string(mono, Vector2(110, 84), str(car.tc_level) if tc_on else I18n.t("OFF"), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiStyle.TEXT if tc_on else UiStyle.TEXT_DIM)
	draw_string(wide, Vector2(110, 110), car.setup.drivetrain_name(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiStyle.TEXT_DIM)
	# 輪胎配方（彩色胎圈 + 字母）
	if car.tyre:
		var tc := Vector2(STRAIGHT.x + HudStraightLight.W * 0.5, 105)
		draw_circle(tc, 12, Color(0, 0, 0, 0.45))
		draw_arc(tc, 10, 0, TAU, 24, car.tyre.color, 3.0, true)
		draw_string(wide, tc + Vector2(-12, 4.5), car.tyre.letter, HORIZONTAL_ALIGNMENT_CENTER, 24, 12, car.tyre.color)
	draw_line(Vector2(244, 44), Vector2(244, 136), UiStyle.LINE, 1.0)

	# 時速
	draw_string(mono, Vector2(210, 110), str(int(round(car.speed_kmh))), HORIZONTAL_ALIGNMENT_RIGHT, 200, 64, UiStyle.TEXT)
	draw_string(wide, Vector2(210, 134), "KM/H", HORIZONTAL_ALIGNMENT_RIGHT, 200, 13, UiStyle.TEXT_DIM)

	# 油門 / 煞車條
	var bar_h := 76.0
	var by := 50.0
	for k in 2:
		var v := car.command.throttle if k == 0 else car.command.brake
		var c := UiStyle.GOOD if k == 0 else UiStyle.RED
		var r := Rect2(426 + k * 18, by, 10, bar_h)
		UiStyle.draw_round_rect(self, r, Color(1, 1, 1, 0.08), 5)
		if v > 0.01:
			UiStyle.draw_round_rect(self, Rect2(r.position.x, r.end.y - bar_h * v, 10, bar_h * v), c, 5)

	# 檔位
	var g := Rect2(476, 34, 112, 108)
	UiStyle.draw_round_rect(self, g, UiStyle.ACCENT, 20)
	draw_string(disp, Vector2(g.position.x, g.position.y + 86), gear_text(car.gear), HORIZONTAL_ALIGNMENT_CENTER, g.size.x, 82, UiStyle.ON_ACCENT)

	# 煞車平衡 + 變速箱
	var bias := car.setup.brake_bias_front
	draw_string(wide, Vector2(612, 62), I18n.t("BIAS"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiStyle.TEXT_DIM)
	draw_string(mono, Vector2(752 - (80), 62), "%d%%" % int(round(bias * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, 80, 16, UiStyle.TEXT)
	var br := Rect2(612, 74, 140, 6)
	UiStyle.draw_round_rect(self, br, Color(1, 1, 1, 0.1), 3)
	UiStyle.draw_round_rect(self, Rect2(br.position, Vector2(br.size.x * inverse_lerp(0.45, 0.7, bias), br.size.y)), UiStyle.INFO, 3)
	var pill := Rect2(612, 96, 140, 30)
	UiStyle.draw_round_rect(self, pill, Color(1, 1, 1, 0.06), 15, UiStyle.LINE)
	draw_string(wide, Vector2(pill.position.x, pill.position.y + 20), I18n.t("AUTO" if car.auto_gearbox else "MANUAL"), HORIZONTAL_ALIGNMENT_CENTER, pill.size.x, 13, UiStyle.TEXT)

	# Delta
	var dr := Rect2(776, 34, 140, 108)
	UiStyle.draw_round_rect(self, dr, UiStyle.PANEL_INNER, 16)
	draw_string(wide, dr.position + Vector2(16, 30), I18n.t("DELTA"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiStyle.TEXT_DIM)
	var d := timer.delta_to_best if timer else NAN
	var dc := UiStyle.TEXT_DIM if is_nan(d) else (UiStyle.GOOD if d < 0.0 else UiStyle.RED)
	draw_string(mono, dr.position + Vector2(0, 78), UiStyle.fmt_delta(d), HORIZONTAL_ALIGNMENT_CENTER, dr.size.x, 26, dc)
