class_name HeldPedals
extends Driver
## 檢查用：方向打直，踏板固定踩著。檢查可以隨時改 throttle / brake，每台車各自一個。

var throttle := 0.0
var brake := 0.0


func _init(p_throttle := 0.0, p_brake := 0.0) -> void:
	throttle = p_throttle
	brake = p_brake


func drive(command: DriveCommand, _delta: float, _speed_kmh: float, _setup: CarSetup) -> void:
	command.steer = 0.0
	command.throttle = throttle
	command.brake = brake
