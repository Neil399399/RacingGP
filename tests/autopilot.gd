class_name Autopilot
extends Driver
## 檢查用的自動駕駛：沿中心線開，依前方彎度決定煞車點。所有跑圈的檢查共用這一份。
## 只決定原始的轉向與踏板，再交給 device 換算，所以開起來和真人用那種裝置一樣有漸進油門與轉向速率。
## 每台車一個，不碰全域 Input。

const SAMPLES := [20.0, 50.0, 80.0, 120.0, 160.0]  ## 往前看幾公尺的彎度

var car: CarController
var geometry: TrackGeometry
var device: DrivingDevice
## 過彎目標速度用的側向加速度（g）
var corner_g := 1.6
var progress := -1.0


func _init(p_car: CarController, p_geometry: TrackGeometry, p_device: DrivingDevice = TouchDevice.new()) -> void:
	car = p_car
	geometry = p_geometry
	device = p_device


func drive(command: DriveCommand, delta: float, speed_kmh: float, setup: CarSetup) -> void:
	progress = geometry.progress_near(car.global_position, progress)
	_steer(delta)
	_pedals()
	var settings := InputSetup.settings
	command.steer = device.steer(command.steer, delta, speed_kmh, setup, settings)
	command.throttle = device.throttle(delta, settings)
	command.brake = device.brake()


func let_go() -> void:
	device.let_go()


func _steer(_delta: float) -> void:
	device.raw_steer = clampf(wanted_steer(), -1.0, 1.0)


func _pedals() -> void:
	var target := corner_kmh()
	device.raw_brake = 1.0 if car.speed_kmh > target + 5.0 else 0.0
	if device.raw_brake > 0.0:
		device.raw_throttle = 0.0
	elif car.is_wheelspinning or absf(car.angular_velocity.y) > 0.9:
		device.raw_throttle = 0.35  # 像玩家一樣：打滑或車尾滑出時收油
	else:
		device.raw_throttle = 1.0 if car.speed_kmh < target else 0.3


## 朝前方中心線上一點要打多少方向（可能超過 ±1）。
func wanted_steer() -> float:
	var look := clampf(car.speed_kmh * 0.12, 8.0, 30.0)
	var aim := geometry.transform_at_progress(progress + look).origin
	var local := car.global_transform.affine_inverse() * aim
	return atan2(local.x, -local.z) * 3.0


## 依前方曲率決定的目標速度（km/h）；離得越遠的彎越晚才需要慢下來。
func corner_kmh() -> float:
	var max_curv := 0.0
	for d: float in SAMPLES:
		var reach := d / maxf(car.speed_kmh / 3.6, 1.0)
		max_curv = maxf(max_curv, absf(geometry.curvature_at(progress + d + 5.0, 5.0)) / clampf(reach, 0.6, 3.0))
	return clampf(sqrt(corner_g * 9.81 / maxf(max_curv, 0.0001)) * 3.6, 60.0, 360.0)
