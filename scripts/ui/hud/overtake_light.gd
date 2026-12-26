class_name HudOvertakeLight
extends HudModeLight
## 超車模式：繞著檔位上半圈的弧線是剩餘電量，檔位下面是狀態和按鍵。
## 在偵測點取得時弧線充滿（待命，暗色），過啟動點亮起，使用時弧線跟著減少。
## 駕駛艙視角沒有底部儀表，改成一條浮動的燈，電量是下緣的細線。

const W := 140.0
const H := 112.0
## 浮動時的大小
const FLOATING := Vector2(240, 38)
## 弧線的圓心、半徑與粗細；儀表用同一組位置畫檔位和空的弧線
const CENTER := Vector2(W * 0.5, 72)
const RADIUS := 62.0
const THICKNESS := 8.0
const LABEL := Rect2(2, 86, W - 4.0, 26)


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
		return I18n.t("OT READY")
	if InputSetup.is_using_wheel():
		return I18n.t("OVERTAKE")  # 方向盤的按鈕沒有名稱
	return "%s   %s" % [I18n.t("OVERTAKE"), InputSetup.gamepad_label(&"overtake") if InputSetup.is_using_joypad() else "F"]


func color() -> Color:
	return UiStyle.ACCENT


## 剩餘電量 0~1；沒有取得時是空的。
func charge() -> float:
	return car.overtake.charge() if has_news() else 0.0


func _draw() -> void:
	var fill := Color(color(), 1.0 if is_on() or can_use() else 0.45)
	if docked:
		draw_ring(self, CENTER, charge(), fill)
		draw_state(LABEL)
		return
	draw_state(Rect2(Vector2.ZERO, FLOATING))
	var bar := Rect2(20, FLOATING.y - 7.0, FLOATING.x - 40.0, 3.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * charge(), bar.size.y)), UiStyle.ON_ACCENT if is_on() else fill)


## 上半圈的弧線，從左邊往右填到 amount（0~1），兩端是圓頭。
static func draw_ring(canvas: CanvasItem, center: Vector2, amount: float, fill: Color) -> void:
	if amount <= 0.0:
		return
	var end := PI + PI * minf(amount, 1.0)
	canvas.draw_arc(center, RADIUS, PI, end, 48, fill, THICKNESS, true)
	if fill.a >= 1.0:  # 半透明時圓頭會和弧線疊出深色
		for angle: float in [PI, end]:
			canvas.draw_circle(center + Vector2.from_angle(angle) * RADIUS, THICKNESS * 0.5, fill, true, -1.0, true)
