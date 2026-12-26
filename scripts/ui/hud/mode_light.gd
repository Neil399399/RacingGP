class_name HudModeLight
extends Control
## 儀表最下面一排的模式燈，直線模式與超車模式共用：不能用時暗著，可以用時亮外框並顯示要按哪個鍵，
## 使用時整條亮起。駕駛艙視角沒有底部儀表，改成單獨浮在畫面上，只在有用時出現（docked = false）。

const W := 440.0
const H := 38.0

var car: CarController
var docked := true


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	visible = car != null and (docked or has_news())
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


func color() -> Color:
	return UiStyle.INFO


## 下緣細條的比例，負數 = 不畫。
func charge() -> float:
	return -1.0


## 文字後面加上要按的鍵。方向盤的按鈕沒有名稱，只留文字。
static func with_button(label: String, action: StringName, key: String) -> String:
	if InputSetup.is_using_wheel():
		return label
	return "%s   %s" % [label, InputSetup.gamepad_label(action) if InputSetup.is_using_joypad() else key]


func _draw() -> void:
	var on := is_on()
	var ink := UiStyle.ON_ACCENT if on else (UiStyle.TEXT if has_news() else UiStyle.TEXT_FAINT)
	var fill := color() if on else (UiStyle.PANEL_INNER if docked else UiStyle.PANEL)
	UiStyle.draw_round_rect(self, Rect2(0, 0, size.x, H), fill, 14, color() if on or can_use() else UiStyle.LINE)
	var left := charge()
	draw_string(UiStyle.mono_wide(), Vector2(0, H * 0.5 + (6.0 if left < 0.0 else 3.0)), text(), HORIZONTAL_ALIGNMENT_CENTER, size.x, 17, ink)
	if left >= 0.0:
		var bar := Rect2(20, H - 8.0, size.x - 40.0, 4.0)
		draw_rect(bar, Color(ink, 0.2))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * left, bar.size.y)), ink if on else color())
