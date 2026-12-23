class_name KeyboardDevice
extends DrivingDevice
## 鍵盤：方向與踏板都只有按 / 沒按。油門漸進，轉向速率隨車速變慢，放開方向鍵時較快回正。


func read() -> void:
	raw_steer = _pressed(&"steer_right") - _pressed(&"steer_left")
	raw_throttle = _pressed(&"accelerate")
	raw_brake = _pressed(&"brake")


func steer(previous: float, delta: float, speed_kmh: float, setup: CarSetup, settings: InputSettings) -> float:
	var rate := setup.steer_rate(speed_kmh)
	if _is_returning(previous, raw_steer):
		rate *= settings.keyboard_return_multiplier
	return move_toward(previous, raw_steer, rate * delta)


func throttle(delta: float, settings: InputSettings) -> float:
	return _ramp_throttle(delta, settings)


## 只看這個動作綁的鍵盤按鍵，不看同一個動作上的手把按鍵。
static func _pressed(action: StringName) -> float:
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey and Input.is_physical_key_pressed((ev as InputEventKey).physical_keycode):
			return 1.0
	return 0.0
