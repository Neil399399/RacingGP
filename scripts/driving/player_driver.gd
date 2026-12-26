class_name PlayerDriver
extends Driver
## 玩家：把所有輸入裝置合併成一個指令。
## - 踏板：每種裝置各自換算，取踩最深的（方向盤的踏板沒校正前還能用鍵盤）
## - 轉向：只聽最後一個「動過方向」的裝置。按別的鍵（換視角、換檔）或踩踏板都不會搶走轉向，
##   所以方向盤打著不動時按 C，前輪不會回正
## - 換檔、直線模式：由 Race 收到按鍵時呼叫 shift() / press_straight_mode()，不分裝置
## - 超車模式：按住才有效，直接看動作有沒有按著；觸控是點一下開、再點一下關（TouchControls）

var keyboard := KeyboardDevice.new()
var gamepad := GamepadDevice.new()
var wheel := WheelDevice.new()
var devices: Array[DrivingDevice] = [keyboard, gamepad, wheel]

var _steering: DrivingDevice = keyboard
var _shifts := 0
var _straight_mode := false


func _init() -> void:
	# 一開始就偏在旁邊的方向盤不算在轉向，要動過才算
	for d in devices:
		d.read()
		d.hold_still()


func add_device(device: DrivingDevice) -> void:
	devices.append(device)


func drive(command: DriveCommand, delta: float, speed_kmh: float, setup: CarSetup) -> void:
	var settings := InputSetup.settings
	_read()
	command.steer = _steering.steer(command.steer, delta, speed_kmh, setup, settings)
	command.throttle = _deepest(func(d: DrivingDevice) -> float: return d.throttle(delta, settings))
	command.brake = _deepest(func(d: DrivingDevice) -> float: return d.brake())
	command.shift = _shifts
	_shifts = 0
	command.straight_mode = _straight_mode
	_straight_mode = false
	command.overtake = Input.is_action_pressed(&"overtake") or devices.any(func(d: DrivingDevice) -> bool: return d.overtake)


## 還沒換算的輸入（控制器設定畫面的輸入條）；合併規則和開車時相同。
func read_raw(command: DriveCommand) -> void:
	_read()
	command.steer = _steering.raw_steer
	command.throttle = _deepest(func(d: DrivingDevice) -> float: return d.raw_throttle)
	command.brake = _deepest(func(d: DrivingDevice) -> float: return d.raw_brake)


func let_go() -> void:
	_shifts = 0
	_straight_mode = false
	for d in devices:
		d.let_go()


## 升一檔（+1）或降一檔（-1），下一個物理步生效。
func shift(direction: int) -> void:
	_shifts += direction


## 開 / 關翼片，下一個物理步生效。
func press_straight_mode() -> void:
	_straight_mode = true


## 正在用哪支手把開車，-1 = 不是用手把。
func gamepad_in_use() -> int:
	return gamepad.joypad if _steering == gamepad else -1


func _read() -> void:
	for d in devices:
		d.read()
	for d in devices:
		if d != _steering and d.started_steering():
			_steering.hold_still()
			_steering = d
			break


func _deepest(pedal: Callable) -> float:
	var deepest := 0.0
	for d in devices:
		deepest = maxf(deepest, pedal.call(d))
	return deepest
