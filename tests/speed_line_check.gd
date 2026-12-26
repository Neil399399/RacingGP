extends "res://tests/smoke_test.gd"
## 驗證煞車參考線的顏色可信：自動駕駛完全照線開（車速壓在線的安全速度 × 倍率），
## 倍率 1.0（線剛好不紅）應該能留在賽道上；倍率調高（線一直是紅的）就應該衝出去。
## 用法同 smoke_test，最後多一個倍率：
## godot --headless --fixed-fps 120 res://tests/speed_line_check.tscn -- 200 rwd it-1922 gp1 medium 1 1.0
## 通過條件：倍率 ≤ 1.0 要跑完、沒有衝出去也沒有重置，線用的車速也跟得上實際車速；
## 倍率 ≥ 1.2 一定要衝出去（線才不是太保守）。中間的倍率在界線上，只印數字。

const MUST_RUN_OFF := 1.2
## 線用的車速比實際車速差超過 MAX_LAG_KMH、而且連續 MAX_LAG_TIME 秒才算跟不上：
## 線慢一幀更新，碰撞的瞬間差距會跳一下（量到最多 10.7 km/h），這是正常的。
const MAX_LAG_KMH := 5.0
const MAX_LAG_TIME := 0.25

var pace := 1.0
var _off_events := 0
var _was_off := false
var _max_lag := 0.0  ## 線用的車速和實際車速最大差多少（km/h）
var _lag_time := 0.0
var _longest_lag := 0.0


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 6:
		pace = float(args[6])
	log_every = INF
	next_log = INF
	await super._run()


func _process(delta: float) -> void:
	super._process(delta)
	if _finished or car == null or not car.controls_enabled:
		return
	var shown: Variant = track.speed_line.mesh.surface_get_material(0).get_shader_parameter(&"car_speed")
	if shown != null:  # 第一幀 Race 還沒更新過
		var lag := absf(shown - maxf(car.forward_speed, 0.0)) * 3.6
		_max_lag = maxf(_max_lag, lag)
		_lag_time = _lag_time + delta if lag > MAX_LAG_KMH else 0.0
		_longest_lag = maxf(_longest_lag, _lag_time)
	var off := car.wheels_off_track >= 4
	if off and not _was_off:
		_off_events += 1
		print("  OFF at prog %.0f  %d km/h (line %d km/h)" % [pilot.progress, car.speed_kmh, track.speed_line.safe_speed_at(pilot.progress, car.tyre_condition()) * 3.6])
	_was_off = off


func _judge() -> void:
	print("pace x%.2f: off track %d, resets %d, line speed lag %.1f km/h" % [pace, _off_events, resets, _max_lag])
	if pace >= MUST_RUN_OFF:
		expect(_off_events > 0, "runs off at x%.2f, so the line is not too cautious (%d time(s))" % [pace, _off_events])
	elif pace <= 1.0:
		super._judge()
		expect(resets == 0, "never gets stuck at the line's speed (%d reset(s))" % resets)
		expect(_off_events == 0, "stays on the track at the line's speed (%d time(s) off)" % _off_events)
		expect(_longest_lag <= MAX_LAG_TIME, "the line keeps up with the car's speed (off by more than %.0f km/h for %.2f s)" % [MAX_LAG_KMH, _longest_lag])
	else:
		expect(true, "x%.2f is on the edge, only measured" % pace)


func _make_pilot() -> Autopilot:
	var p := LinePilot.new(car, track.geometry)
	p.line = track.speed_line
	p.pace = pace
	return p


## 轉向瞄準線上前方一點，加上偏航角速度回授（和 AiDriver 相同）；油門 / 煞車照線的顏色開。
class LinePilot extends Autopilot:
	var line: SpeedLine
	var pace := 1.0

	func wanted_steer() -> float:
		var v := maxf(car.forward_speed, 0.0)
		var ahead := progress + clampf(5.0 + v * 0.2, 7.0, 20.0)
		var aim := geometry.transform_at_progress(ahead, geometry.racing_line_at(ahead).x).origin
		var local := car.global_transform.affine_inverse() * aim
		var dist := maxf(Vector2(local.x, local.z).length(), 3.0)
		var curvature := 2.0 * sin(atan2(local.x, -local.z)) / dist
		var yaw_rate := -car.angular_velocity.dot(car.global_basis.y)
		var angle := atan(AiDriver.WHEELBASE * curvature) + (curvature * v - yaw_rate) * 0.09
		return angle / car.setup.max_steer_angle(v * 3.6)

	func _pedals() -> void:
		var v := car.forward_speed
		# 0.05 秒的反應距離
		var target := line.safe_speed_at(progress + v * 0.05, car.tyre_condition()) * pace
		device.raw_brake = clampf((v - target) * 0.7, 0.0, 1.0)
		device.raw_throttle = 0.0 if v > target else clampf((target - v) * 0.5, 0.0, 0.35 if car.is_wheelspinning else 1.0)
