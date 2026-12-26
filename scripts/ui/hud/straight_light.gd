class_name HudStraightLight
extends HudModeLight
## 直線模式燈：在可用區段裡亮外框，翼片打開時整條亮起。

const W := 240.0


func _init() -> void:
	super(W)


func can_use() -> bool:
	return car.aero != null and car.aero.in_zone


func is_on() -> bool:
	return car.aero != null and car.aero.is_open


func text() -> String:
	if is_on():
		return I18n.t("STRAIGHT MODE ON")
	if car.aero == null or car.aero.auto:
		return I18n.t("STRAIGHT MODE")
	return with_button(I18n.t("STRAIGHT MODE"), &"straight_mode", I18n.t("SPACE"))
