class_name HudOvertakeLight
extends HudModeLight
## 超車模式的電量表：左邊是狀態和按鍵，右邊是一顆電池，格子是剩餘電量。
## 在偵測點取得時電池充滿（待命，暗色），過啟動點亮起，使用時左邊的字整塊亮起、格子跟著減少。

const W := 640.0
const LABEL_W := 220.0
## 電池的範圍（不含右邊的正極），後面留給百分比
const BATTERY := Rect2(LABEL_W + 14.0, 5.0, 324.0, H - 10.0)
const CELLS := 10


func _init() -> void:
	super(W)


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


## 剩餘電量 0~1；沒有取得時是空的。
func charge() -> float:
	return car.overtake.charge() if has_news() else 0.0


func _draw() -> void:
	var on := is_on()
	var live := on or can_use()
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.PANEL_INNER if docked else UiStyle.PANEL, 14, UiStyle.LINE)
	if on:
		UiStyle.draw_round_rect(self, Rect2(0, 0, LABEL_W, H), color(), 14)
	var ink := UiStyle.ON_ACCENT if on else (UiStyle.TEXT if has_news() else UiStyle.TEXT_FAINT)
	draw_label(LABEL_W, ink)

	# 電池外殼與正極
	var shell := color() if live else UiStyle.TEXT_FAINT
	UiStyle.draw_round_rect(self, BATTERY, Color(0, 0, 0, 0.35), 7, shell)
	UiStyle.draw_round_rect(self, Rect2(BATTERY.end.x + 2.0, H * 0.5 - 6.0, 5.0, 12.0), shell, 2)

	# 電量格：最後一格依比例變窄
	var inner := BATTERY.grow(-4.0)
	var step := (inner.size.x + 3.0) / CELLS
	var filled := charge() * CELLS
	for i in CELLS:
		var cell := Rect2(inner.position.x + i * step, inner.position.y, step - 3.0, inner.size.y)
		draw_rect(cell, Color(1, 1, 1, 0.06))
		cell.size.x *= clampf(filled - i, 0.0, 1.0)
		if cell.size.x > 0.0:
			draw_rect(cell, Color(color(), 1.0 if live else 0.45))
	if has_news():
		draw_string(UiStyle.mono_wide(), Vector2(BATTERY.end.x + 7.0, H * 0.5 + 5.0), "%d%%" % ceili(charge() * 100.0), HORIZONTAL_ALIGNMENT_RIGHT, W - BATTERY.end.x - 21.0, FONT_SIZE, UiStyle.TEXT)
