class_name GamepadDevice
extends DrivingDevice
## 手把：扳機 = 線性油門 / 煞車，搖桿經過死區、反應曲線與轉向速率。
## 玩家把油門改綁在按鍵上時只有 0 / 1，就像鍵盤一樣漸進。

## 最近有動作的那支手把（震動用），-1 = 還沒有
var joypad := -1
## 只聽這一支手把（分割畫面一人一支）；-1 = 所有手把
var only := -1
var digital_throttle := false


func _init() -> void:
	steer_move = 0.05  # 搖桿放開時的飄移不算


func read() -> void:
	raw_steer = _strength(&"steer_right") - _strength(&"steer_left")
	raw_throttle = _strength(&"accelerate")
	raw_brake = _strength(&"brake")
	digital_throttle = InputSetup.is_gamepad_throttle_digital()


func steer(previous: float, delta: float, speed_kmh: float, setup: CarSetup, settings: InputSettings) -> float:
	var target := _curve(raw_steer, settings)
	if settings.analog_steer_rate_multiplier <= 0.0:
		return target  # 直通
	return move_toward(previous, target, setup.steer_rate(speed_kmh) * settings.analog_steer_rate_multiplier * delta)


func throttle(delta: float, settings: InputSettings) -> float:
	if digital_throttle:
		return _ramp_throttle(delta, settings)
	_pedal = raw_throttle
	return raw_throttle


## 所有手把裡最大的力道；軸從死區邊緣重新由 0 開始。
func _strength(action: StringName) -> float:
	var strongest := 0.0
	var deadzone := InputMap.action_get_deadzone(action)
	var pads: Array = InputSetup.gamepads() if only < 0 else [only]
	for device: int in pads:
		for code: String in InputSetup.gamepad_bindings.codes(action):
			var v := GamepadBindings.strength(device, code)
			if GamepadBindings.is_axis(code):
				v = clampf(inverse_lerp(deadzone, 1.0, v), 0.0, 1.0)
			if v > strongest:
				strongest = v
				joypad = device
	return strongest
