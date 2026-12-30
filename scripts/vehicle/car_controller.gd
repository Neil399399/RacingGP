class_name CarController
extends RigidBody3D
## 街機 / 擬真混合的射線懸吊賽車。
##
## 每顆輪胎：射線懸吊（彈簧 + 阻尼）→ 依路面與輪胎配方計算可用抓地力（μ·Fz）
## → 縱向力（驅動 / 煞車）與側向力（滑移角曲線）共用摩擦圓。
## 驅動輪的縱向需求超過抓地力時會打滑，並大幅降低側向抓地力：
## RWD 大油門出彎容易甩尾；AWD 把驅動力分散到四輪，出彎穩定。
##
## 只收 DriveCommand（轉向、油門、煞車、換檔、直線模式、超車模式），不讀輸入裝置；指令由 driver 產生。

signal drivetrain_changed(name: String)
signal gear_changed(gear: int)

const MS_TO_KMH := 3.6
## 碰撞層：賽道 / 牆在第 1 層，車子在第 2 層（懸吊射線只打第 1 層，不會踩到別台車）
const LAYER_WORLD := 1
const LAYER_CARS := 2
## 接觸面法線的垂直分量低於此值（陡於約 70°）就不算地面
const MIN_GROUND_NORMAL_Y := 0.35

@export var setup: CarSetup
## 輪胎配方；null 時抓地力係數視為 1.0
@export var tyre: TyreCompound

## 誰在開：Race 設成 PlayerDriver，AI 車是 AiDriver；預設沒有人在開
var driver := Driver.new()
## 目前的駕駛指令（HUD、音效、震動也看這個）
var command := DriveCommand.new()
var controls_enabled := false:
	set(v):
		controls_enabled = v
		if not v:
			driver.let_go()

## 給 HUD / 攝影機 / 計時使用的狀態
var speed_kmh := 0.0
var forward_speed := 0.0
var gear := 1
var rpm := 4000.0
var auto_gearbox := true
var steer_angle := 0.0
var wheels_on_grass := 0
var wheels_on_sand := 0
var wheels_off_track := 0
var wheels_on_kerb := 0
var wheels_on_loose := 0   ## 不在柏油也不在路肩上
var wheels_slipping := 0
var is_wheelspinning := false
## 牽引力控制：0 = 關，1~10 越高越早介入。
## 預設開在中間：鍵盤 / 手把玩家才有辦法出彎；想要純手感可在電子設定面板關掉。
const TC_MAX := 10
const TC_DEFAULT := 5
## TC 介入時至少保留的縱向抓地力比例（避免彎中完全斷動力）
const TC_MIN_LONG := 0.25
var tc_level := TC_DEFAULT
## 本幀 TC 砍掉的驅動力比例（0~1），HUD 顯示用
var tc_cut := 0.0
## 起跑前：可以踩油門拉轉速，但車子不動
var launch_hold := false
## 別台電腦上的玩家在開（連線比賽）：不跑物理，由 RemoteCar 擺位置，見 make_remote()
var remote := false

## --- 輪胎熱力 / 磨耗模型 ---
## 賽道（環境）溫度 °C，由 Race 依賽道設定
var ambient_temp_c := 35.0
## 出發時的胎溫（Pirelli 以 70 °C 作為暖胎毯的參考溫度）
const TYRE_START_TEMP_C := 70.0
## 胎面的等效熱容（J/K）：決定升溫 / 降溫速度
const TYRE_HEAT_CAPACITY := 2200.0
## 滑動功率轉成胎面熱的比例
const TYRE_SLIP_HEAT := 0.35
## 胎體變形（滾動）生熱：W per (N·m/s)
const TYRE_ROLL_HEAT := 0.02
## 散熱：h = H0 + H1 × 速度（W/K）
const TYRE_COOL_H0 := 15.0
const TYRE_COOL_H1 := 0.9
## 後胎較寬（F1 約 405 mm 對前胎 305 mm）：熱容與散熱面積都較大
const TYRE_REAR_SIZE := 1.35
## 磨耗：每焦耳滑動能量的磨耗量（1.0 = 完全磨光）。
## 依自動駕駛校準（RWD、中性胎的後輪）：蒙札與鈴鹿約每公里 0.6%，約 115 km 後進入衰退斷崖。
## 改動車速、抓地力或胎溫後要重新校準，見 tests/tyre_wear_check。
const TYRE_WEAR_PER_J := 4.0e-8
## 過熱多少 °C（超出工作範圍的部分）時磨耗加倍；加倍就是上限
const TYRE_HOT_WEAR_RANGE := 20.0

var tyre_smoke: Array[GPUParticles3D] = []
var _wheels: Array[Wheel] = []
var _shift_timer := 0.0
var _reverse_timer := 0.0
var _ray := PhysicsRayQueryParameters3D.new()
## 前後翼片（直線模式）；場景沒有掛時是 null，等於一直關著
var aero: ActiveAero
## 超車模式的額外電力；沒有對手時永遠拿不到
var overtake := OvertakeMode.new()
## 撞車損傷；預設關閉
@onready var damage := $CarDamage as CarDamage
var _model: CarModel   ## 外部車模；測試可能把它拿掉


class Wheel:
	var node: Node3D          ## 懸吊安裝點（同時負責轉向的 yaw）
	var spin: Node3D          ## 輪胎上下移動 + 滾動
	var mount_local: Vector3
	var is_front: bool
	var drive_share := 0.0
	var grounded := false
	var compression := 0.0
	var tyre_load := 0.0
	var surface: StringName = Surfaces.ASPHALT
	var slipping := false
	var spin_angle := 0.0
	var temp_c := 70.0        ## 胎面溫度
	var wear := 0.0           ## 0 = 全新，1 = 磨光
	var grip_factor := 1.0    ## 溫度 × 磨耗造成的抓地力倍率
	var slip_power := 0.0     ## 本幀滑動功率（W）
	var damage_grip := 1.0    ## 懸吊撞壞後剩下的抓地力倍率
	var toe := 0.0            ## 懸吊撞壞後輪子自己偏多少（弧度，正值向右）


func _ready() -> void:
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	can_sleep = false
	continuous_cd = true

	for wheel_name in ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]:
		var w := Wheel.new()
		w.node = get_node(wheel_name)
		w.spin = w.node.get_node("Spin")
		w.mount_local = w.node.position
		w.is_front = wheel_name.begins_with("WheelF")
		_wheels.append(w)
	_model = get_node_or_null(^"ExternalModel") as CarModel
	aero = get_node_or_null(^"ActiveAero") as ActiveAero
	apply_setup(setup)

	_ray.exclude = [get_rid()]
	_ray.collide_with_areas = false
	_ray.collision_mask = LAYER_WORLD
	set_car_contact(true)
	for smoke_name in ["SmokeRL", "SmokeRR"]:
		var p := get_node_or_null(smoke_name) as GPUParticles3D
		if p:
			p.emitting = false
			tyre_smoke.append(p)


## 換上另一組車輛參數（賽前選車）。會複製一份，執行期調整不會改到磁碟上的資源。
func apply_setup(new_setup: CarSetup) -> void:
	setup = new_setup.duplicate() if new_setup else CarSetup.new()
	mass = setup.mass
	center_of_mass = setup.center_of_mass
	inertia = setup.inertia
	_apply_drivetrain()


## 換上一組新胎（溫度回到暖胎毯溫度、磨耗歸零）。
func set_tyre(compound: TyreCompound) -> void:
	tyre = compound
	for w in _wheels:
		w.temp_c = TYRE_START_TEMP_C
		w.wear = 0.0
		w.grip_factor = tyre_grip_factor(w.temp_c, w.wear)


## 第 index 顆輪子（FL, FR, RL, RR）的懸吊損傷，見 CarDamage。
func set_wheel_damage(index: int, grip: float, toe: float) -> void:
	_wheels[index].damage_grip = grip
	_wheels[index].toe = toe


## 會不會和其他車碰撞；關閉時只和賽道 / 牆碰撞。
func set_car_contact(on: bool) -> void:
	collision_layer = LAYER_CARS
	collision_mask = LAYER_WORLD | LAYER_CARS if on else LAYER_WORLD


## 目前輪胎的抓地力係數。
func tyre_grip_coef() -> float:
	return tyre.grip_coef if tyre else 1.0


## 四輪平均的輪胎狀態（溫度 × 磨耗）抓地力倍率，1.0 = 最佳。
func tyre_condition() -> float:
	var sum := 0.0
	for w in _wheels:
		sum += w.grip_factor
	return sum / _wheels.size()


## 胎溫與磨耗造成的抓地力倍率。沒有指定配方時固定為 1。
## - 工作範圍內：最多掉 3%（中心最好）
## - 低於範圍：每 15 °C 再掉約 7%（冷胎打滑），最低 0.78
## - 高於範圍：每 15 °C 再掉約 8%（過熱），最低 0.8
## - 磨耗 0~70%：線性掉 4%；超過 70% 進入「斷崖」，磨光時再掉 20%
func tyre_grip_factor(temp_c: float, wear: float) -> float:
	if tyre == null:
		return 1.0
	var d := (temp_c - tyre.optimal_temp_c) / tyre.temp_window_c
	var t: float
	if absf(d) <= 1.0:
		t = 1.0 - 0.03 * d * d
	elif d < 0.0:
		t = maxf(0.78, 0.97 - 0.07 * (-d - 1.0))
	else:
		t = maxf(0.8, 0.97 - 0.08 * (d - 1.0))
	var wf: float
	if wear < 0.7:
		wf = 1.0 - 0.04 * wear / 0.7
	else:
		wf = 0.96 - 0.2 * pow(clampf((wear - 0.7) / 0.3, 0.0, 1.0), 1.5)
	return t * wf


func tyre_peak_slip_deg() -> float:
	return setup.peak_slip_angle_deg * (tyre.peak_slip_scale if tyre else 1.0)


func tyre_slide_ratio() -> float:
	return clampf(setup.slide_grip_ratio + (tyre.slide_grip_offset if tyre else 0.0), 0.3, 1.0)


## 四輪平均胎溫 / 磨耗（HUD、測試用）。順序 FL, FR, RL, RR。
func tyre_temps() -> PackedFloat32Array:
	var a := PackedFloat32Array()
	for w in _wheels:
		a.append(w.temp_c)
	return a


func tyre_wears() -> PackedFloat32Array:
	var a := PackedFloat32Array()
	for w in _wheels:
		a.append(w.wear)
	return a


## 方塊車身的塗裝顏色（外部 3D 模型不受影響）。
func set_livery(color: Color) -> void:
	var paint := load("res://resources/materials/car_paint.tres") as Material
	var mat := paint.duplicate() as StandardMaterial3D
	mat.albedo_color = color
	var body := get_node_or_null("Body")
	if body == null:
		return
	for m in body.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh and mi.mesh.surface_get_material(0) == paint:
			mi.material_override = mat


func toggle_drivetrain() -> void:
	setup.drivetrain = CarSetup.Drivetrain.AWD if setup.drivetrain == CarSetup.Drivetrain.RWD else CarSetup.Drivetrain.RWD
	_apply_drivetrain()
	drivetrain_changed.emit(setup.drivetrain_name())


## TC 等級對應的抓地力使用上限（佔摩擦圓的比例）。
## 1 = 很寬鬆（允許明顯空轉），10 = 很保守；5 ≈ 0.99，剛好壓在抓地力極限內。
static func tc_allow(level: int) -> float:
	return lerpf(1.15, 0.8, float(level - 1) / float(TC_MAX - 1))


func set_tc_level(v: int) -> void:
	tc_level = clampi(v, 0, TC_MAX)


func set_brake_bias(v: float) -> void:
	setup.brake_bias_front = clampf(v, 0.45, 0.7)


func toggle_gearbox() -> void:
	auto_gearbox = not auto_gearbox


## 把車放到指定位置、清除速度並修好損傷（重置 / 發車格）。
func teleport(xform: Transform3D) -> void:
	global_transform = xform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	gear = 1
	rpm = setup.idle_rpm
	command.steer = 0.0
	damage.repair()
	reset_physics_interpolation()


## 改由 RemoteCar 控制。
func make_remote() -> void:
	remote = true
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	damage.enabled = false


## 目前的樣子，送給其他電腦（連線比賽）。
func read_state() -> CarState:
	var s := CarState.new()
	s.position = global_position
	s.rotation = global_basis.get_rotation_quaternion()
	s.velocity = linear_velocity
	s.spin = angular_velocity
	s.forward_speed = forward_speed
	s.steer_angle = steer_angle
	s.rpm = rpm
	s.throttle = command.throttle
	s.brake = command.brake
	s.gear = gear
	s.flaps = aero.amount if aero else 0.0
	for i in _wheels.size():
		s.compression[i] = _wheels[i].compression
	for i in tyre_smoke.size():
		if tyre_smoke[i].emitting:
			s.smoke |= 1 << i
	return s


## 照別台電腦送來的樣子顯示：車速、轉速、輪子、翼片、煙。位置由 RemoteCar 擺。
func show_state(s: CarState) -> void:
	forward_speed = s.forward_speed
	speed_kmh = s.velocity.length() * MS_TO_KMH
	steer_angle = s.steer_angle
	rpm = s.rpm
	gear = s.gear
	command.throttle = s.throttle
	command.brake = s.brake
	if aero:
		aero.amount = s.flaps
		aero.is_open = s.flaps > 0.5
	for i in _wheels.size():
		_wheels[i].grounded = true
		_wheels[i].compression = s.compression[i]
	for i in tyre_smoke.size():
		var on := s.smoke & (1 << i) != 0
		if tyre_smoke[i].emitting != on:
			tyre_smoke[i].emitting = on


## 沒有消息的遠端車：停止轉動和冒煙。
func set_silent() -> void:
	show_state(CarState.new())


func _apply_drivetrain() -> void:
	for w in _wheels:
		if setup.drivetrain == CarSetup.Drivetrain.RWD:
			w.drive_share = 0.0 if w.is_front else 0.5
		else:
			w.drive_share = (setup.awd_front_split if w.is_front else 1.0 - setup.awd_front_split) * 0.5


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	damage.read_contacts(state)


func _physics_process(delta: float) -> void:
	if freeze:
		return
	var xf := global_transform
	var up := xf.basis.y
	var fwd := -xf.basis.z
	var vel := linear_velocity
	forward_speed = vel.dot(fwd)
	speed_kmh = vel.length() * MS_TO_KMH

	var command_speed := forward_speed * MS_TO_KMH
	if controls_enabled:
		driver.drive(command, delta, command_speed, setup)
	else:
		command.release(delta)
	steer_angle = command.steer * setup.max_steer_angle(command_speed)
	_shift_manually()
	if command.straight_mode:
		command.straight_mode = false
		if aero:
			aero.press()
	overtake.hold(command.overtake)

	var pedals := _resolve_pedals(delta)
	var throttle: float = pedals.x
	var brake: float = pedals.y

	var drive_force := _update_engine(delta, throttle)
	_apply_aero(xf, fwd, vel)

	var space := get_world_3d().direct_space_state
	var cut_sum := 0.0
	var cut_base := 0.0
	var total_drive_slip := 0.0
	var driven := 0
	wheels_on_grass = 0
	wheels_on_sand = 0
	wheels_off_track = 0
	wheels_on_kerb = 0
	wheels_on_loose = 0
	wheels_slipping = 0

	for w in _wheels:
		var mount := xf * w.mount_local
		var ray_len := setup.rest_length + setup.wheel_radius
		_ray.from = mount
		_ray.to = mount - up * ray_len
		var hit := space.intersect_ray(_ray)
		# 牆不是地面：側翻貼在牆上時，輪胎不能抓著牆往上開
		w.grounded = not hit.is_empty() and hit.normal.y > MIN_GROUND_NORMAL_Y
		w.slipping = false
		if not w.grounded:
			w.compression = 0.0
			w.tyre_load = 0.0
			_update_tyre_thermal(w, 0.0, 0.0, vel.length(), delta)
			continue

		var contact: Vector3 = hit.position
		var offset := contact - xf.origin
		w.compression = ray_len - mount.distance_to(contact)
		w.surface = Surfaces.from_collider(hit.collider)
		var surf := Surfaces.get_params(w.surface)
		if w.surface == Surfaces.GRASS:
			wheels_on_grass += 1
		elif w.surface == Surfaces.SAND:
			wheels_on_sand += 1
		if surf.offroad:
			wheels_off_track += 1
		if w.surface == Surfaces.KERB:
			wheels_on_kerb += 1
		elif w.surface != Surfaces.ASPHALT:
			wheels_on_loose += 1

		# --- 懸吊 ---
		var point_vel := vel + angular_velocity.cross(offset)
		var spring := setup.spring_stiffness * w.compression
		var damp := -setup.damper * point_vel.dot(up)
		var fz := maxf(0.0, spring + damp)
		w.tyre_load = fz
		apply_force(up * fz, offset)

		# --- 輪胎方向 ---
		var wheel_fwd := fwd
		if w.is_front:
			wheel_fwd = fwd.rotated(up, -steer_angle - w.toe)
		var wheel_right := wheel_fwd.cross(up)
		var v_long := point_vel.dot(wheel_fwd)
		var v_lat := point_vel.dot(wheel_right)

		# --- 可用抓地力 ---
		var mu: float = setup.tyre_grip * tyre_grip_coef() * w.grip_factor * w.damage_grip * surf.grip
		mu *= setup.front_grip_scale if w.is_front else setup.rear_grip_scale
		if surf.offroad and setup.drivetrain == CarSetup.Drivetrain.AWD:
			mu *= setup.awd_offroad_grip_bonus
		var cap := mu * fz

		# --- 側向滑移角（先算：TC 需要知道輪胎側向已經用掉多少抓地力）---
		var slip_angle := atan2(v_lat, maxf(absf(v_long), 4.0))
		var lat_use := absf(_tyre_curve(slip_angle))

		# --- 縱向需求 ---
		var fx := drive_force * w.drive_share
		# 牽引力控制：像真的 TC 一樣看輪胎的「合成」滑移（摩擦圓），
		# 彎中輪胎側向已接近極限時就少給動力，避免出彎全油門把車尾甩出去。
		if tc_level > 0 and fx > 0.0:
			var allow := tc_allow(tc_level)
			var budget := cap * sqrt(maxf(allow * allow - lat_use * lat_use, TC_MIN_LONG * TC_MIN_LONG))
			cut_base += fx
			if fx > budget:
				cut_sum += fx - budget
				fx = budget
		if launch_hold:
			brake = 1.0
		if brake > 0.0:
			var bias := setup.brake_bias_front if w.is_front else 1.0 - setup.brake_bias_front
			var b := setup.max_brake_force * brake * bias * 0.5
			# 低速時用比例式煞車，避免在 0 附近來回抖動
			fx -= clampf(v_long * 2000.0, -b, b)

		# --- 側向（滑移角曲線）---
		var fy := -cap * signf(slip_angle) * lat_use

		# --- 摩擦圓：縱向優先，打滑時側向抓地力大減 ---
		var ratio := absf(fx) / maxf(cap, 1.0)
		var lat_scale := 1.0
		if ratio > 1.0:
			fx = signf(fx) * cap * 0.9
			# 需求越超過抓地力（油門越大），側向抓地力掉越多
			lat_scale = lerpf(setup.wheelspin_lateral_grip, setup.wheelspin_lateral_grip * 0.55, clampf((ratio - 1.0) * 0.5, 0.0, 1.0))
			w.slipping = true
		else:
			lat_scale = sqrt(maxf(0.0, 1.0 - ratio * ratio * 0.85))
		fy *= lat_scale
		if absf(slip_angle) > deg_to_rad(tyre_peak_slip_deg()) * 1.6 and absf(v_lat) > 3.0:
			w.slipping = true
		if w.slipping:
			wheels_slipping += 1

		# --- 胎溫 / 磨耗：滑動功率 = 力 × 滑動速度 ---
		var slip_power := absf(fy * v_lat)
		if w.slipping and absf(fx) > 0.0 and w.drive_share > 0.0 and throttle > 0.3:
			# 驅動輪空轉：油門需求超過抓地力越多，滑動速度越大（1.5~6 m/s）
			slip_power += absf(fx) * clampf(1.5 + (ratio - 1.0) * 8.0, 1.5, 6.0)
		else:
			# 正常抓地時縱向滑移率約 0~3%，跟用掉的抓地力成正比
			slip_power += absf(fx) * absf(v_long) * 0.03 * minf(ratio, 1.0)
		# 草地 / 碎石上滑動不太加熱胎面
		_update_tyre_thermal(w, slip_power * (0.3 if surf.offroad else 1.0), fz * absf(v_long), absf(v_long), delta)

		# --- 路面阻力（草地 / 緩衝區吃速度，不受摩擦圓限制）---
		var resist: float = -v_long * surf.rolling
		var cap_kmh: float = surf.speed_cap_kmh
		if cap_kmh > 0.0:
			var excess := absf(v_long) - cap_kmh / MS_TO_KMH
			if excess > 0.0:
				resist -= signf(v_long) * minf(excess * mass * 0.5, mass * 0.25 * 9.81 * 1.1)

		apply_force(wheel_fwd * (fx + resist) + wheel_right * fy, offset)

		if w.drive_share > 0.0:
			driven += 1
			if w.slipping and throttle > 0.3:
				total_drive_slip += 1.0

	is_wheelspinning = driven > 0 and total_drive_slip > 0.0
	tc_cut = lerpf(tc_cut, cut_sum / cut_base if cut_base > 0.0 else 0.0, 0.3)
	_update_smoke()


func _process(delta: float) -> void:
	# 輪胎視覺：懸吊位置、轉向、滾動（方塊輪胎與外部車模同一個姿態）
	if _model:
		_model.set_steer(steer_angle)
		_model.set_flaps(aero.amount if aero else 0.0)
	for w in _wheels:
		var y := -(setup.rest_length - w.compression) if w.grounded else -setup.rest_length
		var target := Vector3(0.0, y, 0.0)
		w.spin.position = w.spin.position.lerp(target, minf(1.0, delta * 30.0))
		if w.is_front:
			w.node.rotation.y = -steer_angle
		var spin_speed := forward_speed / setup.wheel_radius
		if w.slipping and w.drive_share > 0.0 and command.throttle > 0.3:
			spin_speed = maxf(spin_speed, 0.0) + 40.0
		w.spin_angle = wrapf(w.spin_angle - spin_speed * delta, -PI, PI)
		w.spin.rotation.x = w.spin_angle
		if _model:
			_model.set_wheel(w.node.name, w.spin.position.y + setup.rest_length, w.spin_angle)


func _resolve_pedals(delta: float) -> Vector2:
	var throttle := command.throttle
	var brake := command.brake
	# 停車時持續按煞車 → 倒車檔；倒車中油門當煞車用
	if gear >= 1:
		if forward_speed < 0.8 and brake > 0.5 and throttle < 0.1:
			_reverse_timer += delta
			if _reverse_timer > 0.35:
				_shift(-1)
				_reverse_timer = 0.0
		else:
			_reverse_timer = 0.0
		return Vector2(throttle, brake)
	# gear == -1
	if throttle > 0.1 and forward_speed > -0.8:
		_shift(1)
		return Vector2(throttle, 0.0)
	return Vector2(brake, throttle)


func _update_engine(delta: float, throttle: float) -> float:
	_shift_timer = maxf(0.0, _shift_timer - delta)
	var ratio := setup.total_ratio(gear)
	var wheel_omega := absf(forward_speed) / setup.wheel_radius
	var rpm_from_wheels := wheel_omega * ratio * 60.0 / TAU

	if gear >= 1 and auto_gearbox and _shift_timer <= 0.0:
		if rpm_from_wheels > setup.upshift_rpm and gear < setup.gear_ratios.size():
			_shift(gear + 1)
		elif gear > 1 and rpm_from_wheels < setup.downshift_rpm:
			var lower_rpm := wheel_omega * setup.total_ratio(gear - 1) * 60.0 / TAU
			if lower_rpm < setup.upshift_rpm - 600.0:
				_shift(gear - 1)
		ratio = setup.total_ratio(gear)
		rpm_from_wheels = wheel_omega * ratio * 60.0 / TAU

	# 起步離合器滑動 + 打滑時轉速上升
	var target_rpm := maxf(rpm_from_wheels, setup.idle_rpm + throttle * 3500.0 * (1.0 - clampf(rpm_from_wheels / 9000.0, 0.0, 1.0)))
	if is_wheelspinning:
		target_rpm = maxf(target_rpm, rpm_from_wheels + 2500.0 * throttle)
	target_rpm = clampf(target_rpm, setup.idle_rpm, setup.redline_rpm)
	rpm = lerpf(rpm, target_rpm, 1.0 - exp(-delta * 18.0))

	if _shift_timer > 0.0 or launch_hold:
		return 0.0
	var dir := -1.0 if gear < 0 else 1.0
	if throttle <= 0.01:
		# 引擎煞車
		return -signf(forward_speed) * setup.engine_brake_force * clampf(rpm_from_wheels / setup.redline_rpm, 0.0, 1.0)
	if rpm_from_wheels >= setup.redline_rpm:
		return 0.0  # 斷油
	var torque := setup.engine_torque(rpm) * pow(throttle, setup.throttle_curve)
	var force := torque * ratio * setup.drivetrain_efficiency() / setup.wheel_radius
	var kmh := forward_speed * MS_TO_KMH
	var loss := setup.electric_loss_kw(kmh)
	if overtake.active and loss > 0.0:
		var normal := loss
		loss = setup.electric_loss_kw(kmh, true)
		overtake.spend((normal - loss) * 1000.0 * pow(throttle, setup.throttle_curve) * delta)
	if loss > 0.0:
		force -= loss * 1000.0 * pow(throttle, setup.throttle_curve) * setup.drivetrain_efficiency() / forward_speed
		force = maxf(force, 0.0)
	force = minf(force, setup.max_wheel_force * throttle)
	if gear < 0:
		force = minf(force, mass * 4.0)  # 倒車限力
	return force * dir


func _apply_aero(xf: Transform3D, fwd: Vector3, vel: Vector3) -> void:
	var v2 := vel.length_squared()
	if v2 < 1.0:
		return
	var up := xf.basis.y
	# 側翻 / 仰起時底板離開地面、下壓力消失，才不會把車吸在牆上（正常行駛與傾斜彎不受影響）
	var flaps := aero.amount if aero else 0.0
	var down := setup.downforce_coef * lerpf(1.0, setup.straight_downforce_scale, flaps) * forward_speed * forward_speed * smoothstep(0.3, 0.7, up.y)
	var front_pt := xf.basis * Vector3(0.0, 0.2, -1.8)
	var rear_pt := xf.basis * Vector3(0.0, 0.2, 1.8)
	apply_force(-up * down * setup.aero_balance_front * damage.front_downforce, front_pt)
	apply_force(-up * down * (1.0 - setup.aero_balance_front) * damage.rear_downforce, rear_pt)
	apply_central_force(-vel.normalized() * setup.drag_coef * lerpf(1.0, setup.straight_drag_scale, flaps) * v2)


## 手動換檔：切到手排。倒車中不管升檔降檔都回到一檔。
func _shift_manually() -> void:
	if command.shift == 0:
		return
	auto_gearbox = false
	_shift(maxi(gear + command.shift, 1) if gear >= 1 else 1)
	command.shift = 0


func _shift(new_gear: int) -> void:
	new_gear = clampi(new_gear, -1, setup.gear_ratios.size())
	if new_gear == 0 or new_gear == gear:
		return
	gear = new_gear
	_shift_timer = setup.shift_time
	gear_changed.emit(gear)


func _tyre_curve(slip_angle: float) -> float:
	var x := absf(slip_angle) / deg_to_rad(tyre_peak_slip_deg())
	var y: float
	if x < 1.0:
		y = x * (2.0 - x)
	else:
		y = lerpf(1.0, tyre_slide_ratio(), clampf((x - 1.0) * 0.5, 0.0, 1.0))
	return signf(slip_angle) * y


## 單一節點胎面溫度模型：
##   C·dT/dt = 滑動生熱 + 滾動生熱 − (h0 + h1·v)(T − 環境溫度)
## 磨耗跟滑動能量成正比；過熱（範圍以上）或冷胎（範圍以下，類似 graining）磨耗加劇。
func _update_tyre_thermal(w: Wheel, slip_power: float, roll_power: float, speed: float, delta: float) -> void:
	w.slip_power = slip_power
	if tyre == null:
		return
	var heat := (slip_power * TYRE_SLIP_HEAT + roll_power * TYRE_ROLL_HEAT) * tyre.heat_gain
	var size := 1.0 if w.is_front else TYRE_REAR_SIZE
	var cool := (TYRE_COOL_H0 + TYRE_COOL_H1 * speed) * size * (w.temp_c - ambient_temp_c)
	w.temp_c += (heat - cool) / (TYRE_HEAT_CAPACITY * size) * delta
	var hot := clampf((w.temp_c - (tyre.optimal_temp_c + tyre.temp_window_c)) / TYRE_HOT_WEAR_RANGE, 0.0, 1.0)
	var cold := maxf(0.0, (tyre.optimal_temp_c - tyre.temp_window_c) - w.temp_c) / 40.0
	w.wear = minf(1.0, w.wear + slip_power * delta * TYRE_WEAR_PER_J * tyre.wear_rate * (1.0 + hot + cold))
	w.grip_factor = tyre_grip_factor(w.temp_c, w.wear)


func _update_smoke() -> void:
	for i in tyre_smoke.size():
		var w: Wheel = _wheels[2 + mini(i, 1)]  # 後輪
		var dirt := w.grounded and w.surface != Surfaces.ASPHALT and w.surface != Surfaces.KERB and speed_kmh > 40.0
		var on := w.grounded and ((w.slipping and speed_kmh > 8.0) or dirt)
		if tyre_smoke[i].emitting != on:
			tyre_smoke[i].emitting = on
