extends Node
## Headless 煙霧測試：載入比賽場景，用簡單的自動駕駛跑一圈，輸出速度 / 檔位 / 計時。
## 用法：godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- [秒數] [rwd|awd] [賽道 id，例如 it-1922 | grass] [車款 gp1|df2|ld3|pu4] [輪胎 soft|medium|hard] [圈數]
## 完成一圈（或時間到）就結束。

var race: Node
var car: CarController
var track: Track
var timer: LapTimer
var elapsed := 0.0
var duration := 150.0
var next_log := 0.0
var max_speed := 0.0
var log_every := 3.0
var grass_mode := false
var laps_done := 0
var max_laps := 1
var resets := 0
var _ap_progress := -1.0
var _sp := [0.0, 0.0, 0.0, 0.0]
var _rp := [0.0, 0.0, 0.0, 0.0]
var _stuck_time := 0.0  ## 在草地上直線全油門，量測草地極速


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		duration = float(args[0])
	var track_id := args[2] if args.size() > 2 else "test_circuit"
	if track_id == "grass":
		track_id = "test_circuit"
		grass_mode = true
	# 自動駕駛的圈速不要寫進玩家的最快圈紀錄
	get_node("/root/LapRecords").save_path = "user://smoke_test_lap_records.cfg"
	GameState.selected_track = load("res://resources/tracks/%s.tres" % track_id)
	GameState.selected_car = load("res://resources/cars/%s.tres" % (args[3] if args.size() > 3 else "gp1"))
	GameState.selected_tyre = load("res://resources/tyres/%s.tres" % (args[4] if args.size() > 4 else "medium"))
	if args.size() > 5:
		max_laps = int(args[5])
	GameState.drivetrain = CarSetup.Drivetrain.AWD if args.size() > 1 and args[1] == "awd" else CarSetup.Drivetrain.RWD
	race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	race.begin()
	car = race.get_node("Car")
	track = race.get_node("Track")
	timer = race.get_node("LapTimer")
	timer.lap_completed.connect(func(t, best, valid):
		print("LAP %s best=%s valid=%s  tyre temp %s wear %s" % [LapTimer.format_time(t), best, valid, _fmt(car.tyre_temps(), 1.0, "%.0f"), _fmt(car.tyre_wears(), 100.0, "%.1f%%")])
		laps_done += 1
		print("  avg slip power W %s  avg roll power kW %s" % [_sp.map(func(x): return int(x / t)), _rp.map(func(x): return int(x / t / 1000.0))])
		_sp = [0.0, 0.0, 0.0, 0.0]
		_rp = [0.0, 0.0, 0.0, 0.0]
		if laps_done >= max_laps:
			print("max speed %.1f km/h, resets %d" % [max_speed, resets])
			get_tree().quit())
	timer.sector_completed.connect(func(i, t, best): print("  S%d %.3f" % [i + 1, t]))
	timer.record_broken.connect(func(t, prev, track_rec): print("  NEW RECORD %s (previous %s, track record %s)" % [LapTimer.format_time(t), LapTimer.format_time(prev), track_rec]))
	print("%s: length %.1f m (official %.0f), drivetrain %s, car %s, tyre %s (grip ×%.2f)" % [track.def.display_name, track.length, track.def.official_length_m, car.setup.drivetrain_name(), GameState.selected_car.display_name, car.tyre.display_name, car.tyre_grip_coef()])


func _process(delta: float) -> void:
	elapsed += delta
	if car == null or not car.controls_enabled:
		return
	_autopilot()
	for i in 4:
		_sp[i] += car._wheels[i].slip_power * delta
		_rp[i] += car._wheels[i].tyre_load * absf(car.forward_speed) * delta
	max_speed = maxf(max_speed, car.speed_kmh)
	if elapsed >= next_log:
		next_log = elapsed + log_every
		print("t=%5.1f  %3d km/h  gear %d  rpm %5d  prog %6.1f  off %d  thr %.1f brk %.1f spin %s  lap %s" % [
			elapsed, car.speed_kmh, car.gear, car.rpm, track.get_progress(car.global_position),
			car.wheels_off_track, car.input.throttle, car.input.brake, car.is_wheelspinning,
			LapTimer.format_time(timer.lap_time)])
		print("    tyre temp %s grip %s" % [_fmt(car.tyre_temps(), 1.0, "%.0f"), _fmt(PackedFloat32Array(car._wheels.map(func(w): return w.grip_factor)), 1.0, "%.3f")])
		for w in car._wheels:
			print("    grounded %s comp %.3f load %6.0f surf %s slip %s" % [w.grounded, w.compression, w.tyre_load, w.surface, w.slipping])
		print("    y %.3f vel %s" % [car.global_position.y, car.linear_velocity])
	if elapsed > duration:
		print("max speed %.1f km/h, best lap %s" % [max_speed, LapTimer.format_time(timer.best_lap)])
		get_tree().quit()


func _autopilot() -> void:
	if grass_mode:
		if elapsed < 3.5:
			car.teleport(Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 200)))
		_press(&"accelerate", 1.0)
		return
	var p := track.get_progress_near(car.global_position, _ap_progress)
	_ap_progress = p
	# 卡住（撞牆 / 打轉）超過 4 秒就重置，像玩家按 R
	_stuck_time = _stuck_time + get_process_delta_time() if car.speed_kmh < 15.0 else 0.0
	if _stuck_time > 4.0:
		_stuck_time = 0.0
		resets += 1
		print("  RESET at prog %.0f (pos %s, up %s, wheels grounded %d)" % [p, car.global_position, car.global_basis.y.snappedf(0.01), car._wheels.filter(func(w): return w.grounded).size()])
		car.teleport(track.reset_transform_near(car.global_position))
	var look := clampf(car.speed_kmh * 0.12, 8.0, 30.0)
	var aim := track.transform_at_progress(p + look).origin
	var local := car.global_transform.affine_inverse() * aim
	var steer := clampf(atan2(local.x, -local.z) * 3.0, -1.0, 1.0)
	# 依前方曲率決定目標速度
	var max_curv := 0.0
	for d in [20.0, 50.0, 80.0, 120.0, 160.0]:
		var a: Vector3 = -track.transform_at_progress(p + d).basis.z
		var b: Vector3 = -track.transform_at_progress(p + d + 10.0).basis.z
		var reach: float = d / maxf(car.speed_kmh / 3.6, 1.0)
		max_curv = maxf(max_curv, a.angle_to(b) / 10.0 / clampf(reach, 0.6, 3.0))
	var target_kmh := clampf(sqrt(1.6 * 9.81 / maxf(max_curv, 0.0001)) * 3.6, 60.0, 360.0)
	_press(&"steer_right", maxf(steer, 0.0))
	_press(&"steer_left", maxf(-steer, 0.0))
	if car.speed_kmh > target_kmh + 5.0:
		_press(&"accelerate", 0.0)
		_press(&"brake", 1.0)
	else:
		_press(&"brake", 0.0)
		var thr := 1.0 if car.speed_kmh < target_kmh else 0.3
		# 像玩家一樣：打滑或車尾滑出時收油
		var yaw_rate := absf(car.angular_velocity.y)
		if car.is_wheelspinning or yaw_rate > 0.9:
			thr = 0.35
		_press(&"accelerate", thr)


func _press(action: StringName, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _fmt(a: PackedFloat32Array, scale: float, f: String) -> String:
	var out := PackedStringArray()
	for v in a:
		out.append(f % (v * scale))
	return "/".join(out)
