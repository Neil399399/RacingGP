class_name HudStraightLight
extends Control
## 儀表上方的直線模式燈：進入可用區段時出現，翼片打開時整條亮起。手動時一起顯示要按哪個鍵。

const W := 380.0
const H := 44.0

var car: CarController


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func _process(_d: float) -> void:
	visible = car != null and car.aero != null and (car.aero.in_zone or car.aero.is_open)
	if visible:
		queue_redraw()


## 要顯示的字。
func text() -> String:
	if car.aero.is_open:
		return I18n.t("STRAIGHT MODE ON")
	if car.aero.auto:
		return I18n.t("STRAIGHT MODE")
	if InputSetup.is_using_joypad():
		return "%s   %s" % [I18n.t("STRAIGHT MODE"), InputSetup.gamepad_label(&"straight_mode")]
	if InputSetup.is_using_wheel():
		return I18n.t("STRAIGHT MODE")
	return "%s   %s" % [I18n.t("STRAIGHT MODE"), I18n.t("SPACE")]


func _draw() -> void:
	var on := car.aero.is_open
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.INFO if on else UiStyle.PANEL, 22, UiStyle.INFO)
	draw_string(UiStyle.mono_wide(), Vector2(0, H * 0.5 + 6.0), text(), HORIZONTAL_ALIGNMENT_CENTER, W, 17, UiStyle.TEXT)
