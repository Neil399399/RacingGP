class_name TouchDevice
extends DrivingDevice
## 觸控螢幕：左右拖曳 = 類比轉向，踏板只有按 / 沒按。raw_* 由 TouchControls 依手指位置填入。
## 轉向速率有自己的設定（InputSettings 的 touch_*），調整鍵盤或手把不會影響觸控。


func steer(previous: float, delta: float, speed_kmh: float, setup: CarSetup, settings: InputSettings) -> float:
	var target := _curve(raw_steer, settings)
	var rate := setup.steer_rate(speed_kmh) * settings.touch_steer_rate_multiplier
	if _is_returning(previous, target):
		rate *= settings.touch_return_multiplier
	return move_toward(previous, target, rate * delta)


func throttle(delta: float, settings: InputSettings) -> float:
	return _ramp_throttle(delta, settings)


func release() -> void:
	raw_steer = 0.0
	raw_throttle = 0.0
	raw_brake = 0.0
	overtake = false
