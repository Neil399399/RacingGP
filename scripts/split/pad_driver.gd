class_name PadDriver
extends Driver
## 分割畫面的玩家：一個人只聽一支手把（PlayerDriver 則是合併所有裝置）。

var gamepad := GamepadDevice.new()
var _straight_down := false


func _init(device: int) -> void:
	gamepad.only = device


func drive(command: DriveCommand, delta: float, speed_kmh: float, setup: CarSetup) -> void:
	var settings := InputSetup.settings
	gamepad.read()
	command.steer = gamepad.steer(command.steer, delta, speed_kmh, setup, settings)
	command.throttle = gamepad.throttle(delta, settings)
	command.brake = gamepad.brake()
	command.shift = 0  # 試驗版固定自排
	var down := is_down(&"straight_mode")
	command.straight_mode = down and not _straight_down
	_straight_down = down
	command.overtake = is_down(&"overtake")


func let_go() -> void:
	gamepad.let_go()


## 這支手把有沒有按著某個動作的鍵（照玩家改過的按鍵對應）。
func is_down(action: StringName) -> bool:
	return InputSetup.gamepad_bindings.codes(action).any(
		func(code: String) -> bool: return GamepadBindings.strength(gamepad.only, code) > 0.5)
