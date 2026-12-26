class_name HudModeLight
extends Control
## 儀表裡的模式燈，直線模式與超車模式共用：不能用時暗著，可以用時亮外框，使用時整塊亮起。
## 駕駛艙視角沒有底部儀表，改成單獨浮在畫面上，只在有用時出現（docked = false）。

const FONT_SIZE := 15

var car: CarController
var docked := true
var enabled := true


func _init(min_size: Vector2) -> void:
	custom_minimum_size = min_size
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	visible = car != null and enabled and (docked or has_news())
	if visible:
		queue_redraw()


## 有東西要告訴玩家：可以用、快可以用了，或正在用。
func has_news() -> bool:
	return can_use() or is_on()


func can_use() -> bool:
	return false


func is_on() -> bool:
	return false


## 要顯示的字。
func text() -> String:
	return ""


## 縮寫，不含按鍵。
func short_name() -> String:
	return text()


func color() -> Color:
	return UiStyle.INFO


func _draw() -> void:
	draw_state(Rect2(Vector2.ZERO, size))


## 一塊圓角底和置中的狀態文字；手把按鍵名稱太長時縮小字，不會被切掉。
func draw_state(rect: Rect2) -> void:
	var on := is_on()
	var ink := UiStyle.ON_ACCENT if on else (UiStyle.TEXT if has_news() else UiStyle.TEXT_FAINT)
	var fill := color() if on else (UiStyle.PANEL_INNER if docked else UiStyle.PANEL)
	UiStyle.draw_round_rect(self, rect, fill, 12, color() if on or can_use() else UiStyle.LINE)
	var font := UiStyle.mono_wide()
	var label := text()
	var font_size := FONT_SIZE
	while font_size > 9 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > rect.size.x - 16.0:
		font_size -= 1
	draw_string(font, rect.position + Vector2(0, rect.size.y * 0.5 + font_size / 3.0), label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, ink)
