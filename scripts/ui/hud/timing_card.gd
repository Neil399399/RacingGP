class_name HudTimingCard
extends Control
## 左上計時卡：模式 / 圈數、單圈計時、S1-S3 方塊（含目前分段進度條）、BEST / LAST、
## 存檔紀錄（本車款組合 PB / 賽道紀錄）。

var timer: LapTimer
var car: CarController
var mode_text := "PRACTICE"
## 有名次的比賽；練習時為 null
var director: RaceDirector:
	set(v):
		director = v
		mode_text = "RACE"

const W := 500.0
const H := 296.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	if timer == null:
		return
	var disp := UiStyle.display()
	var mono := UiStyle.mono()
	var wide := UiStyle.mono_wide()
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.PANEL, 20, UiStyle.LINE)
	# 白色標題列
	UiStyle.draw_round_rect(self, Rect2(4, 4, W - 8, 58), UiStyle.TEXT, 16)
	var running := timer.state == LapTimer.State.RUNNING
	var head := I18n.t(mode_text)
	draw_string(disp, Vector2(26, 44), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, UiStyle.BG)
	var hw := disp.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
	var lap_txt := I18n.f(" · LAP %d", timer.lap) if running else I18n.t(" · OUT LAP")
	if director:
		var me := director.player
		var laps := director.settings.laps
		lap_txt = I18n.f(" · LAP %d/%d", [mini(me.current_lap(), laps), laps]) if laps > 0 else I18n.f(" · LAP %d", me.current_lap())
	draw_string(disp, Vector2(26 + hw, 44), lap_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(UiStyle.BG, 0.45))
	if director and director.entries.size() > 1:
		draw_string(disp, Vector2(W - 26 - 160, 44), "P%d/%d" % [director.player.position, director.entries.size()], HORIZONTAL_ALIGNMENT_RIGHT, 160, 30, UiStyle.BG)
	else:
		draw_string(wide, Vector2(W - 26 - (120), 40), car.setup.drivetrain_name() if car else "", HORIZONTAL_ALIGNMENT_RIGHT, 120, 14, Color(UiStyle.BG, 0.6))

	# 單圈時間
	var t := UiStyle.fmt_time(timer.lap_time) if running else "0:00.000"
	var col := UiStyle.TEXT if timer.lap_valid or not running else UiStyle.RED
	draw_string(mono, Vector2(26, 132), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 58, col)
	if running and not timer.lap_valid:
		draw_string(wide, Vector2(W - 26 - (200), 128), I18n.t("INVALID"), HORIZONTAL_ALIGNMENT_RIGHT, 200, 14, UiStyle.RED)
	elif not running and director == null:
		draw_string(wide, Vector2(W - 26 - (260), 128), I18n.t("CROSS THE LINE"), HORIZONTAL_ALIGNMENT_RIGHT, 260, 13, UiStyle.TEXT_DIM)

	# 分段方塊
	var gap := 10.0
	var tw := (W - 52.0 - gap * 2.0) / 3.0
	var L := timer.track.length if timer.track else 1.0
	for i in 3:
		var r := Rect2(26 + i * (tw + gap), 152, tw, 58)
		UiStyle.draw_round_rect(self, r, UiStyle.PANEL_INNER, 10)
		var bar := Rect2(r.position + Vector2(10, 8), Vector2(r.size.x - 20, 4))
		draw_rect(bar, Color(1, 1, 1, 0.08))
		var label_col := UiStyle.TEXT_DIM
		var done := running and i < timer.current_sector
		if done:
			var c := _sector_color(i)
			draw_rect(bar, c)
			label_col = c
			draw_string(mono, r.position + Vector2(r.size.x - 10 - (r.size.x - 40), 44), "%.3f" % timer.sector_times[i], HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 40, 17, c)
		elif running and i == timer.current_sector:
			var frac := clampf((timer.progress - L * i / 3.0) / (L / 3.0), 0.0, 1.0)
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), UiStyle.TEXT)
			label_col = UiStyle.TEXT
			draw_string(mono, r.position + Vector2(r.size.x - 10 - (r.size.x - 40), 44), "%.1f" % timer.current_sector_time(), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 40, 17, UiStyle.TEXT_DIM)
		elif timer.last_sectors[i] > 0.0:
			draw_string(mono, r.position + Vector2(r.size.x - 10 - (r.size.x - 40), 44), "%.3f" % timer.last_sectors[i], HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 40, 17, UiStyle.TEXT_FAINT)
		draw_string(wide, r.position + Vector2(10, 44), "S%d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, label_col)

	# BEST / LAST
	draw_string(wide, Vector2(26, 244), I18n.t("BEST"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiStyle.TEXT_DIM)
	draw_string(mono, Vector2(80, 244), UiStyle.fmt_time(timer.best_lap), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiStyle.PURPLE if timer.best_lap < INF else UiStyle.TEXT_DIM)
	draw_string(wide, Vector2(W - 150 - (60), 244), I18n.t("LAST"), HORIZONTAL_ALIGNMENT_RIGHT, 60, 13, UiStyle.TEXT_DIM)
	draw_string(mono, Vector2(W - 26 - (140), 244), UiStyle.fmt_time(timer.last_lap), HORIZONTAL_ALIGNMENT_RIGHT, 140, 16, UiStyle.TEXT)

	# 存檔紀錄：本組合個人紀錄（PB）/ 整條賽道紀錄
	draw_line(Vector2(26, 258), Vector2(W - 26, 258), Color(1, 1, 1, 0.08), 1.0)
	var pb := timer.record_lap
	draw_string(wide, Vector2(26, 282), I18n.t("PB"), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiStyle.TEXT_DIM)
	draw_string(mono, Vector2(80, 282), UiStyle.fmt_time(pb), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, UiStyle.TEXT if pb < INF else UiStyle.TEXT_FAINT)
	var tr: Dictionary = timer.track_record
	draw_string(wide, Vector2(W - 150 - (90), 282), I18n.t("RECORD"), HORIZONTAL_ALIGNMENT_RIGHT, 90, 13, UiStyle.TEXT_DIM)
	draw_string(mono, Vector2(W - 26 - (140), 282), UiStyle.fmt_time(tr.get("time", INF)), HORIZONTAL_ALIGNMENT_RIGHT, 140, 16, UiStyle.PURPLE if not tr.is_empty() else UiStyle.TEXT_FAINT)


## 已完成分段的顏色：紫 = 最佳，藍 = 比上圈快，黃 = 較慢。
func _sector_color(i: int) -> Color:
	var t: float = timer.sector_times[i]
	if t <= timer.best_sectors[i] + 0.0005:
		return UiStyle.PURPLE
	if timer.last_sectors[i] > 0.0 and t < timer.last_sectors[i]:
		return UiStyle.GOOD
	return UiStyle.YELLOW
