class_name HudModeLight
extends Control
## 儀表最下面一排的模式燈，直線模式與超車模式共用：不能用時暗著，可以用時亮外框並顯示要按哪個鍵，
## 使用時整條亮起。駕駛艙視角沒有底部儀表，改成單獨浮在畫面上，只在有用時出現（docked = false）。

const H := 38.0
const FONT_SIZE := 15

var car: CarController
var docked := true


func _init(width: float) -> void:
	custom_minimum_size = Vector2(width, H)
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
	draw_label(size.x, ink)


## 狀態文字置中畫在左邊 width 寬的範圍；英文或手把按鍵名稱太長時縮小字，不會被切掉。
func draw_label(width: float, ink: Color) -> void:
	var font := UiStyle.mono_wide()
	var label := text()
	var font_size := FONT_SIZE
	while font_size > 9 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width - 20.0:
		font_size -= 1
	draw_string(font, Vector2(0, H * 0.5 + font_size / 3.0), label, HORIZONTAL_ALIGNMENT_CENTER, width, font_size, ink)
