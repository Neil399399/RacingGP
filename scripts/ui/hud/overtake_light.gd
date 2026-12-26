class_name HudOvertakeLight
extends Control
## 超車模式燈：在偵測點取得後出現，過啟動點顯示要按哪個鍵，使用時整條亮起。下緣的細條是剩餘電量。

const W := HudStraightLight.W
const H := HudStraightLight.H
const BAR := Rect2(24, H - 9.0, W - 48.0, 4.0)

var car: CarController


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	visible = car != null and car.overtake.granted and car.overtake.energy > 0.0
	if visible:
		queue_redraw()


## 要顯示的字。
func text() -> String:
	if car.overtake.active:
		return I18n.t("OVERTAKE ON")
	if not car.overtake.usable:
		return I18n.t("OVERTAKE READY")
	return HudStraightLight.with_button(I18n.t("OVERTAKE"), &"overtake", "F")


func _draw() -> void:
	var on := car.overtake.active
	var ink := UiStyle.ON_ACCENT if on else UiStyle.TEXT
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.ACCENT if on else UiStyle.PANEL, 22, UiStyle.ACCENT)
	draw_string(UiStyle.mono_wide(), Vector2(0, H * 0.5 + 3.0), text(), HORIZONTAL_ALIGNMENT_CENTER, W, 17, ink)
	draw_rect(BAR, Color(ink, 0.2))
	draw_rect(Rect2(BAR.position, Vector2(BAR.size.x * car.overtake.charge(), BAR.size.y)), ink if on else UiStyle.ACCENT)
