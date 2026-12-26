class_name HeldPedals
extends Driver
## 檢查用：方向和踏板固定不動（方向預設打直）。檢查可以隨時改 throttle / brake / steer，每台車各自一個。

var throttle := 0.0
var brake := 0.0
var steer := 0.0


func _init(p_throttle := 0.0, p_brake := 0.0) -> void:
	throttle = p_throttle
	brake = p_brake


func drive(command: DriveCommand, _delta: float, _speed_kmh: float, _setup: CarSetup) -> void:
	command.steer = steer
	command.throttle = throttle
	command.brake = brake
