class_name GamepadRumble
extends Node
## 手把震動：看車子的狀態決定強度。路肩（高頻）、草地 / 碎石（低頻）、輪胎打滑或鎖死。
## 只在玩家自己用手把開車時震動（完賽交給 AI 後就停）。

const INTERVAL := 0.06
const DURATION := 0.12
const MIN_KMH := 15.0

var car: CarController
var driver: PlayerDriver
var _timer := 0.0


func _init(p_car: CarController, p_driver: PlayerDriver) -> void:
	name = "GamepadRumble"
	car = p_car
	driver = p_driver


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0 or car.driver != driver or not car.controls_enabled or driver.gamepad_in_use() < 0:
		return
	_timer = INTERVAL
	var s := strength(car)
	InputSetup.rumble(driver.gamepad_in_use(), s.x, s.y, DURATION)


## x = 高頻小馬達，y = 低頻大馬達。
static func strength(c: CarController) -> Vector2:
	if absf(c.speed_kmh) <= MIN_KMH:
		return Vector2.ZERO
	var speed_t := clampf(absf(c.speed_kmh) / 200.0, 0.0, 1.0)
	var weak := c.wheels_on_kerb * (0.25 + 0.35 * speed_t)
	var strong := c.wheels_on_loose * (0.12 + 0.18 * speed_t)
	if c.command.brake > 0.3:
		weak += c.wheels_slipping * 0.15  # 鎖死
	else:
		strong += c.wheels_slipping * 0.08  # 滑胎 / 空轉
	return Vector2(weak, strong)
