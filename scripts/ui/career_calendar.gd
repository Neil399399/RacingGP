class_name CareerCalendar
extends Control
## 生涯賽程條：一站一格，寫國家、地點與你的名次；下一站用主色標出來。

const GAP := 8.0

var calendar: Array = []   ## 賽道 id
## 進行中的賽季；還沒開始（選賽季長度時）是 null
var career: Career


func _init() -> void:
	custom_minimum_size = Vector2(0, 92)
	mouse_filter = MOUSE_FILTER_IGNORE


func show_calendar(p_calendar: Array, p_career: Career = null) -> void:
	calendar = p_calendar
	career = p_career
	queue_redraw()


func _draw() -> void:
	if calendar.is_empty():
		return
	var w := (size.x - GAP * (calendar.size() - 1)) / calendar.size()
	for i in calendar.size():
		var t := Career.find_track(calendar[i])
		var x := i * (w + GAP)
		var done := career != null and i < career.round_index()
		var next := career != null and i == career.round_index()
		UiStyle.draw_round_rect(self, Rect2(x, 0, w, size.y), Color(1, 1, 1, 0.1) if done else UiStyle.PANEL_SOLID, 12, UiStyle.ACCENT if next else UiStyle.LINE)
		var col := UiStyle.ACCENT if next else (UiStyle.TEXT if done else UiStyle.TEXT_DIM)
		draw_string(UiStyle.display(), Vector2(x, 32), t.country_code, HORIZONTAL_ALIGNMENT_CENTER, w, 22, col)
		_draw_place(I18n.t(t.location), Rect2(x + 4, 53, w - 8, 0))
		var place := career.position_in(i, Career.PLAYER) if done else 0
		var text := "P%d" % place if done else str(i + 1)
		var text_col := col if not done else (UiStyle.YELLOW if place <= 3 else UiStyle.TEXT)
		draw_string(UiStyle.mono(), Vector2(x, 78), text, HORIZONTAL_ALIGNMENT_CENTER, w, 17 if done else 14, text_col if done else UiStyle.TEXT_FAINT)


## 地名：格子窄時先縮小字，還是放不下就只寫第一個字（Spa Francorchamps → Spa）。
func _draw_place(place: String, r: Rect2) -> void:
	var font := UiStyle.body()
	var font_size := 12
	while font_size > 10 and font.get_string_size(place, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > r.size.x:
		font_size -= 1
	if font.get_string_size(place, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > r.size.x:
		place = place.get_slice(" ", 0)
		font_size = 12
	draw_string(font, r.position, place, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, font_size, UiStyle.TEXT_DIM)
