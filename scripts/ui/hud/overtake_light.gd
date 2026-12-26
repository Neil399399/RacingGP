class_name HudOvertakeLight
extends HudModeLight
## 超車模式燈：在偵測點取得後顯示待命，過啟動點亮外框，使用時整條亮起。下緣的細條是剩餘電量。


func has_news() -> bool:
	return car.overtake.granted and car.overtake.energy > 0.0


func can_use() -> bool:
	return has_news() and car.overtake.usable


func is_on() -> bool:
	return car.overtake.active


func text() -> String:
	if is_on():
		return I18n.t("OVERTAKE ON")
	if has_news() and not can_use():
		return I18n.t("OVERTAKE READY")
	return with_button(I18n.t("OVERTAKE"), &"overtake", "F")


func color() -> Color:
	return UiStyle.ACCENT


func charge() -> float:
	return car.overtake.charge() if has_news() else -1.0
