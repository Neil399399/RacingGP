class_name CarSetup
extends Resource
## 賽車的所有可調參數。複製 resources/cars/f1_car_setup.tres 即可做出不同車款 / 調校。

enum Drivetrain { RWD, AWD }

@export var drivetrain: Drivetrain = Drivetrain.RWD

@export_group("Chassis")
@export var mass := 798.0
## 重心（車身本地座標）。偏低、偏後讓車子穩定但仍保有後驅特性。
@export var center_of_mass := Vector3(0.0, 0.22, 0.15)
## 轉動慣量 (pitch, yaw, roll)。不設的話 Godot 會依碰撞盒自動估算，
## 細長車身的 roll 慣量會太小，造成懸吊抖動。
@export var inertia := Vector3(1100.0, 1250.0, 260.0)

@export_group("Suspension")
@export var rest_length := 0.30
@export var spring_stiffness := 250000.0
@export var damper := 5500.0
@export var wheel_radius := 0.33

@export_group("Tyres")
## 光頭胎在柏油上的摩擦係數。
@export var tyre_grip := 1.75
## 側向力達到峰值的滑移角（度）。
@export var peak_slip_angle_deg := 7.0
## 超過峰值後（滑動中）剩餘的抓地力比例。
@export_range(0.3, 1.0) var slide_grip_ratio := 0.8
@export var front_grip_scale := 1.0
@export var rear_grip_scale := 1.04
## 驅動輪打滑時剩餘的側向抓地力（0~1）。數值越小，大油門越容易甩尾。
@export_range(0.05, 1.0) var wheelspin_lateral_grip := 0.7

@export_group("Aero")
## 下壓力係數：F = k * v²（N，v 為 m/s）。
@export var downforce_coef := 3.2
## 下壓力分配到前軸的比例。
@export_range(0.0, 1.0) var aero_balance_front := 0.42
## 風阻係數：F = k * v²。
@export var drag_coef := 0.85
## 直線模式（翼片全開）時，風阻與下壓力剩下的倍率。FIA 沒有公布數字，這是估計值。
@export_range(0.3, 1.0) var straight_drag_scale := 0.8
@export_range(0.3, 1.0) var straight_downforce_scale := 0.65

@export_group("Engine")
@export var peak_torque_nm := 620.0
@export var idle_rpm := 4000.0
@export var peak_torque_rpm := 11000.0
@export var redline_rpm := 15000.0
## 輪上最大驅動力（N）。模擬 F1 的扭力 map：低檔位不會無限放大扭力，
## 但仍大於後輪靜態抓地力 → RWD 大油門會甩尾，AWD 分散到四輪則穩定。
@export var max_wheel_force := 13000.0
## 峰值扭力裡來自電動馬達（MGU-K）的功率（kW）。高速時規則要求遞減，見 electric_loss_kw()。
@export var electric_power_kw := 350.0
## 油門踏板曲線指數（>1 = 前段較細膩，方便控制出彎）。
@export_range(1.0, 3.0, 0.05) var throttle_curve := 1.5
## 鬆油門時的引擎煞車（N，作用在驅動輪）。
@export var engine_brake_force := 1800.0

@export_group("Gearbox")
@export var gear_ratios := PackedFloat32Array([3.33, 2.76, 2.28, 1.88, 1.56, 1.29, 1.07, 0.88])
@export var final_drive := 6.0
@export var reverse_ratio := 2.9
@export var upshift_rpm := 14300.0
@export var downshift_rpm := 9300.0
@export var shift_time := 0.05

@export_group("Brakes")
@export var max_brake_force := 34000.0
@export_range(0.0, 1.0) var brake_bias_front := 0.57

@export_group("Drivetrain")
## 後驅傳動效率高 → 極速較高。
@export var rwd_efficiency := 0.97
## 四驅傳動損失較大 → 極速較低，但出彎穩、草地抓地力好。
@export var awd_efficiency := 0.86
@export_range(0.0, 1.0) var awd_front_split := 0.4
## 四驅在草地 / 緩衝區的額外抓地力倍率。
@export var awd_offroad_grip_bonus := 1.45

@export_group("Steering")
@export var max_steer_low_speed_deg := 28.0
@export var max_steer_high_speed_deg := 4.5
## 到這個時速（km/h）時轉角收斂到 high speed 值。
@export var steer_speed_ref_kmh := 260.0
## 轉向速率（每秒可轉動的「方向輸入量」，1 = 打滿）。
@export var steer_rate_low_speed := 5.0
@export var steer_rate_high_speed := 1.4


func total_ratio(gear: int) -> float:
	if gear < 0:
		return reverse_ratio * final_drive
	if gear == 0:
		return 0.0
	return gear_ratios[gear - 1] * final_drive


func engine_torque(rpm: float) -> float:
	# 簡化的扭力曲線：怠速 65% → 峰值 100% → 紅線 82%
	if rpm <= peak_torque_rpm:
		var t := inverse_lerp(idle_rpm, peak_torque_rpm, rpm)
		return peak_torque_nm * lerpf(0.65, 1.0, clampf(t, 0.0, 1.0))
	var t2 := inverse_lerp(peak_torque_rpm, redline_rpm, rpm)
	return peak_torque_nm * lerpf(1.0, 0.82, clampf(t2, 0.0, 1.0))


## 這個車速下少了多少電力（kW）。2026 規則的上限：290 km/h 前 350 kW，之後每 km/h 少 5 kW，
## 340 到 345 km/h 之間降到零。扭力曲線是全電力的，所以高速時要扣掉這個。
## 超車模式的上限較高：約 337 km/h 前都是 350 kW，355 km/h 才歸零。
func electric_loss_kw(speed_kmh: float, overtake := false) -> float:
	var limit := 1800.0 - 5.0 * speed_kmh if speed_kmh < 340.0 else 6900.0 - 20.0 * speed_kmh
	if overtake:
		limit = 7100.0 - 20.0 * speed_kmh
	return electric_power_kw - clampf(limit, 0.0, electric_power_kw)


func drivetrain_efficiency() -> float:
	return rwd_efficiency if drivetrain == Drivetrain.RWD else awd_efficiency


## 依車速計算最大轉角（弧度），乘上轉向指令即為前輪轉角。低速靈活、高速沉穩。
func max_steer_angle(speed_kmh: float) -> float:
	return deg_to_rad(lerpf(max_steer_low_speed_deg, max_steer_high_speed_deg, ease(_steer_speed_t(speed_kmh), 0.5)))


## 依車速計算轉向速率（每秒走多少轉向指令），車速越快越慢。
func steer_rate(speed_kmh: float) -> float:
	return lerpf(steer_rate_low_speed, steer_rate_high_speed, ease(_steer_speed_t(speed_kmh), 0.6))


func _steer_speed_t(speed_kmh: float) -> float:
	return clampf(absf(speed_kmh) / steer_speed_ref_kmh, 0.0, 1.0)


func drivetrain_name() -> String:
	return "RWD" if drivetrain == Drivetrain.RWD else "AWD"
