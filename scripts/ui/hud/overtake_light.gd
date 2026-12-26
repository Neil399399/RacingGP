class_name HudOvertakeLight
extends HudModeLight
## 超車模式的電量表：左邊是狀態和按鍵，右邊是一顆電池，格子是剩餘電量。
## 在偵測點取得時電池充滿（待命，暗色），過啟動點亮起，使用時左邊的字整塊亮起、格子跟著減少。

## 最窄的寬度（駕駛艙視角）；放在儀表裡時拉長到整排，電池跟著變長
const W := 560.0
const H := 38.0
const LABEL_W := 220.0
## 電池右邊留給正極和百分比的寬度
const PERCENT_W := 82.0
const CELLS := 10


func _init() -> void:
	super(Vector2(W, H))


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
	if InputSetup.is_using_wheel():
		return I18n.t("OVERTAKE")  # 方向盤的按鈕沒有名稱
	return "%s   %s" % [I18n.t("OVERTAKE"), InputSetup.gamepad_label(&"overtake") if InputSetup.is_using_joypad() else "F"]


func color() -> Color:
	return UiStyle.ACCENT


## 剩餘電量 0~1；沒有取得時是空的。
func charge() -> float:
	return car.overtake.charge() if has_news() else 0.0


func _draw() -> void:
	var on := is_on()
	var live := on or can_use()
	UiStyle.draw_round_rect(self, Rect2(Vector2.ZERO, size), UiStyle.PANEL_INNER if docked else UiStyle.PANEL, 14, UiStyle.LINE)
	if on:
		UiStyle.draw_round_rect(self, Rect2(0, 0, LABEL_W, H), color(), 14)
	var ink := UiStyle.ON_ACCENT if on else (UiStyle.TEXT if has_news() else UiStyle.TEXT_FAINT)
	draw_label(LABEL_W, ink)

	# 電池外殼與正極
	var battery := Rect2(LABEL_W + 14.0, 5.0, size.x - LABEL_W - 14.0 - PERCENT_W, H - 10.0)
	var shell := color() if live else UiStyle.TEXT_FAINT
	UiStyle.draw_round_rect(self, battery, Color(0, 0, 0, 0.35), 7, shell)
	UiStyle.draw_round_rect(self, Rect2(battery.end.x + 2.0, H * 0.5 - 6.0, 5.0, 12.0), shell, 2)

	# 電量格：最後一格依比例變窄
	var inner := battery.grow(-4.0)
	var step := (inner.size.x + 3.0) / CELLS
	var filled := charge() * CELLS
	for i in CELLS:
		var cell := Rect2(inner.position.x + i * step, inner.position.y, step - 3.0, inner.size.y)
		draw_rect(cell, Color(1, 1, 1, 0.06))
		cell.size.x *= clampf(filled - i, 0.0, 1.0)
		if cell.size.x > 0.0:
			draw_rect(cell, Color(color(), 1.0 if live else 0.45))
	if has_news():
		draw_string(UiStyle.mono_wide(), Vector2(battery.end.x + 7.0, H * 0.5 + 5.0), "%d%%" % ceili(charge() * 100.0), HORIZONTAL_ALIGNMENT_RIGHT, size.x - battery.end.x - 21.0, FONT_SIZE, UiStyle.TEXT)
