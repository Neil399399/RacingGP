class_name HudStraightLight
extends HudModeLight
## 直線模式燈（縮寫 SM）：在可用區段裡亮外框，翼片打開時整塊亮起。要按哪個鍵寫在左下的按鍵提示。

const W := 68.0
const H := 30.0


func _init() -> void:
	super(Vector2(W, H))


func can_use() -> bool:
	return car.aero != null and car.aero.in_zone


func is_on() -> bool:
	return car.aero != null and car.aero.is_open


func text() -> String:
	return "SM"
