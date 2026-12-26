class_name AiDriver
extends Driver
## AI 車手：產生轉向 / 油門 / 煞車指令，車子本身的物理和玩家完全相同。
##
## - 走線：沿 RaceLine 的賽車線，瞄準前方一點（pure pursuit）加上偏航角速度回授
## - 車速：RaceLine 依車款、輪胎配方、胎溫磨耗算出的安全速度 × 難度
## - 超車模式：拿到就在下一段全油門時用掉
## - 車流：跟車保持距離；前車較慢時找空的一側超車；併排時不往對方靠
## 由 RaceDirector 建立；其他車的位置從 director.entries 讀取。

const WHEELBASE := 3.55
## 兩車中心的最小橫向間隔（車寬約 2 m）
const SIDE_GAP := 2.5
## 前後中心距離小於這個就算併排（車長 5.6 m）
const ALONGSIDE := 6.6
## 每幾個物理步重新看一次車流
const THINK_EVERY := 4
## 前方有半徑小於這個（公尺）的彎時不開始超車，除非已經有半個車身併排
const TIGHT_RADIUS := 70.0
## 路面窄到中心可用範圍小於這個時，彎中不併排：落後半個車身的一方讓出來排成一列
const NARROW_LIMIT := 5.0
## 完賽時希望磨耗不超過這個（70% 之後抓地力掉得很快，而且沒有進站換胎）
const WEAR_TARGET := 0.62

## 過彎 / 煞車速度相對安全速度的倍率
var pace := 0.95
## 直線油門上限
var power := 1.0
## 起跑反應時間（秒）
var reaction := 0.25

var entry: RaceEntry
var director: RaceDirector
var line: RaceLine
var profile: RaceLine.Profile

## 保養輪胎時的速度倍率（1 = 全力）
var tyre_care := 1.0

var _tick := 0
var _lane := 0.0          ## 要走的車道（橫向位置）
var _lane_weight := 0.0   ## 0 = 走賽車線，1 = 走 _lane
var _use_lane := false
var _passing: RaceEntry
var _min_lat := -99.0     ## 併排的車限制的橫向範圍
var _max_lat := 99.0
var _follow_speed := INF
var _target_lat := 0.0
var _target_speed := 0.0
var _green_time := 0.0
var _blocked_time := 0.0  ## 頂在前車後面動不了多久
var _back_time := 0.0     ## 還要倒車多久
var _start_distance := 0.0


func setup(p_entry: RaceEntry, p_director: RaceDirector) -> void:
	entry = p_entry
	director = p_director
	line = director.line
	profile = line.make_profile(entry.car.setup, entry.car.tyre_grip_coef())
	_tick = randi() % THINK_EVERY
	_target_lat = entry.lateral
	_start_distance = entry.distance


## 起跑時先留在自己的發車線上。
func hold_grid_lane() -> void:
	_use_lane = true
	_lane = entry.lateral
	_lane_weight = 1.0


func drive(command: DriveCommand, delta: float, _speed_kmh: float, car_setup: CarSetup) -> void:
	var car := entry.car
	command.overtake = false
	if car.launch_hold:
		command.throttle = 0.6
		command.brake = 0.0
		command.steer = 0.0
		_green_time = 0.0
		return
	_green_time += delta
	_tick += 1
	if _tick % THINK_EVERY == 0:
		_think(delta * THINK_EVERY)
		_look_after_tyres(delta * THINK_EVERY)
	if _back_time > 0.0:
		# 倒車拉開距離（停住時煞車踏板 = 倒車，見 CarController._resolve_pedals）
		_back_time -= delta
		command.steer = 0.0
		command.throttle = 0.0
		command.brake = 0.7
		return
	_steer(command, delta, car, car_setup)
	_pedals(command, car, car_setup)
	if _green_time < reaction:
		command.throttle = 0.0
	# 低速按著不耗電，所以油門踩到這個難度的上限時一律用
	command.overtake = car.overtake.usable and command.throttle > power * 0.9


## 胎溫過高或照目前的磨耗撐不到終點時放慢一點，最多約 16%。
func _look_after_tyres(dt: float) -> void:
	var car := entry.car
	var temps := car.tyre_temps()
	var wears := car.tyre_wears()
	var hottest := maxf(maxf(temps[0], temps[1]), maxf(temps[2], temps[3]))
	var worst := maxf(maxf(wears[0], wears[1]), maxf(wears[2], wears[3]))
	var over_temp := hottest - (car.tyre.optimal_temp_c + car.tyre.temp_window_c + 12.0)
	var ease_off := clampf(over_temp / 30.0, 0.0, 1.0) * 0.04
	var laps := director.settings.laps
	var driven := entry.distance - _start_distance
	if laps > 0 and driven > 1500.0:
		var total := laps * line.length - _start_distance
		ease_off += clampf((worst * total / driven - WEAR_TARGET) * 0.25, 0.0, 0.12)
	elif laps == 0:
		ease_off += clampf(worst - 0.3, 0.0, 1.0) * 0.07
	tyre_care = move_toward(tyre_care, 1.0 - ease_off, dt * 0.02)


# ---------------------------------------------------------------- 車流

func _think(dt: float) -> void:
	var v := entry.speed
	_min_lat = -line.limit
	_max_lat = line.limit
	_follow_speed = INF
	var blocker: RaceEntry
	var blocker_gap := INF
	var tight := _tight_ahead(v)
	var single_file := tight and line.limit < NARROW_LIMIT
	for o in director.entries:
		if o == entry or not director.solid(entry, o):
			continue
		var gap := line.gap(o.progress, entry.progress)
		if gap < -14.0 or gap > 25.0 + v * 1.6:
			continue
		var side := entry.lateral - o.lateral
		if absf(gap) < ALONGSIDE:
			# 併排：留在自己這一側
			if absf(side) > 1.2 or gap < 0.0:
				if side >= 0.0:
					_min_lat = maxf(_min_lat, o.lateral + SIDE_GAP)
				else:
					_max_lat = minf(_max_lat, o.lateral - SIDE_GAP)
				# 已經擠在一起又在後半個車身：收一點油讓開
				if gap > 1.5 and absf(side) < SIDE_GAP - 0.5:
					_follow_speed = minf(_follow_speed, maxf(o.speed - 1.0, 4.0))
				if single_file and o.speed > 8.0 and (gap > 1.5 or (gap > 0.0 and side * line.turn[int(entry.progress / line.step) % line.count] < 0.0)):
					_follow_speed = minf(_follow_speed, maxf(o.speed - 3.0, 6.0))
				continue
		if gap <= 0.0:
			continue
		var in_path := minf(absf(side), absf(_target_lat - o.lateral)) < SIDE_GAP - 0.3
		if in_path and gap < blocker_gap:
			blocker = o
			blocker_gap = gap
	if blocker:
		_deal_with(blocker, blocker_gap, v, tight)
	elif _passing and line.gap(entry.progress, _passing.progress) > ALONGSIDE + 2.0:
		_passing = null
		_use_lane = false
	elif _passing == null and entry.distance - _start_distance > 120.0:
		_use_lane = false
	if _passing and absf(line.gap(_passing.progress, entry.progress)) > 60.0:
		_passing = null
		_use_lane = false
	_lane_weight = move_toward(_lane_weight, 1.0 if _use_lane else 0.0, dt / (0.6 if _use_lane else 1.6))


## 前方有車擋在路線上：能超就換到空的一側，不能就跟車。
func _deal_with(o: RaceEntry, gap: float, v: float, tight: bool) -> void:
	var free_speed := _limit_speed(entry.progress + v * 0.4, 0.0)
	var closing := v - o.speed
	var catching := closing > 0.5 or free_speed > o.speed + 2.0
	# 停在路上的車（打轉、撞牆）在哪裡都要繞過去
	var stopped := o.speed < 8.0
	if catching and gap < 14.0 + maxf(closing, 0.0) * 2.2 and (stopped or not tight):
		var lane := _pick_lane(o, gap)
		if not is_nan(lane):
			_passing = o
			_use_lane = true
			_lane = lane
	elif tight and _use_lane and not stopped:
		# 進彎前還沒併排就放棄，回到賽車線上排隊
		_passing = null
		_use_lane = false
	# 側向讓開之前先保持距離，不要追撞
	if absf(entry.lateral - o.lateral) < SIDE_GAP - 0.4:
		var want := ALONGSIDE + 0.6 + v * (0.05 if _passing == o else 0.1)
		if stopped:
			want += 1.5  # 留出轉向繞過去的空間
		var room := gap - want
		# 還剩多少距離就容許多少速差：以煞車能收掉為準，低速時下壓力小、煞得比較慢
		var extra := sqrt(2.0 * minf(11.0 + v * 0.25, 25.0) * room) if room > 0.0 else room * 1.2
		_follow_speed = minf(_follow_speed, maxf(o.speed + extra, 3.0))
		if stopped and gap < ALONGSIDE + 1.0 and v < 1.0:
			_blocked_time += THINK_EVERY / float(Engine.physics_ticks_per_second)
			if _blocked_time > 0.6:
				_blocked_time = 0.0
				_back_time = 1.8
		else:
			_blocked_time = 0.0


func _tight_ahead(v: float) -> bool:
	var i := int(entry.progress / line.step)
	for k in int((12.0 + v * 1.1) / line.step):
		if absf(line.turn[(i + k) % line.count]) > 1.0 / TIGHT_RADIUS:
			return true
	return false


## 超車走哪一側：避開其他車、偏好下一個彎的內側與離自己近的一側。沒有空間時回傳 NAN。
func _pick_lane(o: RaceEntry, gap: float) -> float:
	var ahead := line.turn[posmod(int((entry.progress + gap + entry.speed * 1.5) / line.step), line.count)]
	var best := NAN
	var best_cost := INF
	for side: float in [-1.0, 1.0]:
		var lat := o.lateral + side * (SIDE_GAP + 0.2)
		if absf(lat) > line.limit:
			continue
		var blocked := false
		for other in director.entries:
			if other == entry or other == o or not director.solid(entry, other):
				continue
			var g := line.gap(other.progress, entry.progress)
			if g > -ALONGSIDE and g < gap + 9.0 and absf(other.lateral - lat) < SIDE_GAP - 0.2:
				blocked = true
				break
		if blocked:
			continue
		var cost := absf(lat - entry.lateral) - signf(ahead) * side * minf(absf(ahead) * 300.0, 2.0)
		if _passing == o and signf(_lane - o.lateral) == side:
			cost -= 2.5  # 已經選了這邊就不要左右換來換去
		if cost < best_cost:
			best_cost = cost
			best = lat
	return best


# ---------------------------------------------------------------- 操控

func _steer(command: DriveCommand, delta: float, car: CarController, s: CarSetup) -> void:
	var v := maxf(car.forward_speed, 0.0)
	var look := clampf(5.0 + v * 0.2, 7.0, 20.0)
	var lat := lerpf(line.lateral_at(entry.progress + look), _lane, _lane_weight)
	if _min_lat > _max_lat:
		lat = (_min_lat + _max_lat) * 0.5  # 左右都有車：走中間
	else:
		lat = clampf(lat, _min_lat, _max_lat)
	lat = clampf(lat, -line.limit, line.limit)
	# 目標橫移速度有限，換車道才不會甩尾；賽車線本身的橫移不受限（差距小時直接跟上）
	var rate := 4.5 + v * 0.05
	_target_lat = move_toward(_target_lat, lat, rate * delta)
	var aim := line.point_at(entry.progress + look, _target_lat)
	var local := car.global_transform.affine_inverse() * aim
	var dist := maxf(Vector2(local.x, local.z).length(), 3.0)
	var alpha := atan2(local.x, -local.z)
	var curvature := 2.0 * sin(alpha) / dist
	var yaw_rate := -car.angular_velocity.dot(car.global_basis.y)
	var angle := atan(WHEELBASE * curvature) + (curvature * v - yaw_rate) * 0.09
	var raw := clampf(angle / s.max_steer_angle(v * 3.6), -1.0, 1.0)
	command.steer = move_toward(command.steer, raw, 6.0 * delta)


## 進度 p 處可以開多快（已乘上難度，撞壞時會放慢）。
func _limit_speed(p: float, off_line: float) -> float:
	return line.safe_speed(profile, p, SpeedLine.grip_blend(entry.car.tyre_condition()), off_line) * pace * tyre_care * entry.car.damage.pace()


func _pedals(command: DriveCommand, car: CarController, s: CarSetup) -> void:
	var v := car.forward_speed
	var p := entry.progress
	var off := clampf(absf(_target_lat - line.lateral_at(p)) / 2.5, 0.0, 1.0)
	var here := _limit_speed(p + maxf(v, 0.0) * 0.06, off)
	var span := maxf(8.0, v * 0.2)
	var ahead := _limit_speed(p + span, off)
	var target := minf(here, _follow_speed)
	# 偏離目標路線太多（被撞、滑出去）時先慢下來
	if absf(entry.lateral) > line.limit + 1.5:
		target = minf(target, 22.0)
	_target_speed = target
	var over := v - target
	if over > 0.4:
		# 前饋：安全速度曲線要求的減速度；回授：超速多少
		var need := maxf(0.0, (here * here - ahead * ahead) / (2.0 * span)) if target == here else 0.0
		command.brake = clampf(need * s.mass / s.max_brake_force * 0.9 + over * 0.12, 0.0, 1.0)
		command.throttle = 0.0
	else:
		command.brake = 0.0
		command.throttle = clampf(0.25 - over * 0.45, 0.0, 1.0)
		# 即將進入煞車區就先收油
		if ahead < v and target == here:
			command.throttle = minf(command.throttle, 0.3)
		command.throttle = minf(command.throttle, power)
		if car.is_wheelspinning:
			command.throttle = minf(command.throttle, 0.5)
