extends Node3D
## 量測每台車在平直柏油上的極速（全油門、中性胎、RWD / AWD），並檢查：
## - 剛體沒有額外的線性阻尼（Godot 預設 0.1 會變成隱藏的風阻，極速少約 80 km/h）
## - RWD 極速落在真實 F1 的範圍，且標示「極速最高」的 LD-3（W17）確實最快
## - 從 300 km/h 全力煞停的距離（只印出，供調校參考）
## 用法：godot --headless --fixed-fps 120 res://tests/top_speed_check.tscn

const CARS := ["gp1", "df2", "ld3", "pu4"]
const LANE := 60.0
const RUN_TIME := 45.0
const BRAKE_FROM_KMH := 300.0
const MIN_KMH := 300.0
const MAX_KMH := 350.0

var _runs: Array[Dictionary] = []
var _time := 0.0
var _braking := false


func _ready() -> void:
	# Jolt 的單一平面有範圍限制，用 1 km 的方塊接成長直線
	for k in 9:
		var ground := StaticBody3D.new()
		ground.set_meta("surface", Surfaces.ASPHALT)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(800, 4, 1000)
		cs.shape = box
		ground.add_child(cs)
		add_child(ground)
		ground.position = Vector3(200, -2, 400 - k * 1000)
	for drivetrain in [CarSetup.Drivetrain.RWD, CarSetup.Drivetrain.AWD]:
		for id in CARS:
			var setup: CarSetup = load("res://resources/cars/%s.tres" % id).setup.duplicate()
			setup.drivetrain = drivetrain
			var car: CarController = load("res://scenes/car/f1_car.tscn").instantiate()
			add_child(car)
			car.apply_setup(setup)
			car.set_tyre(load("res://resources/tyres/medium.tres"))
			car.teleport(Transform3D(Basis(), Vector3(_runs.size() * LANE, 0.6, 0)))
			var pedals := HeldPedals.new(1.0)
			car.driver = pedals
			car.controls_enabled = true
			_runs.append({"id": id, "car": car, "pedals": pedals, "max": 0.0, "t200": 0.0, "from": 0.0, "stop": 0.0})


func _physics_process(delta: float) -> void:
	_time += delta
	for r in _runs:
		var car: CarController = r.car
		if not _braking:
			r.max = maxf(r.max, car.speed_kmh)
			if r.t200 == 0.0 and car.speed_kmh >= 200.0:
				r.t200 = _time
		else:
			if r.from == 0.0 and car.speed_kmh <= BRAKE_FROM_KMH:
				r.from = car.global_position.z
			if r.stop == 0.0 and car.speed_kmh < 5.0:
				r.stop = r.from - car.global_position.z
	if not _braking and _time > RUN_TIME:
		_braking = true
		for r in _runs:
			r.pedals.throttle = 0.0
			r.pedals.brake = 1.0
	elif _braking and _runs.all(func(r): return r.stop > 0.0):
		_finish()
	elif _time > RUN_TIME + 20.0:
		print("FAIL: cars did not stop")
		get_tree().quit(1)


func _finish() -> void:
	var ok := true
	var rwd := {}
	for r in _runs:
		var car: CarController = r.car
		print("%s %s  top %.1f km/h  0-200 %.2f s  brake 300-0 %.0f m" % [r.id, car.setup.drivetrain_name(), r.max, r.t200, r.stop])
		if car.linear_damp_mode != RigidBody3D.DAMP_MODE_REPLACE or car.linear_damp != 0.0:
			ok = false
			print("  FAIL: linear damping adds hidden drag")
		if car.setup.drivetrain == CarSetup.Drivetrain.RWD:
			rwd[r.id] = r.max
			if r.max < MIN_KMH or r.max > MAX_KMH:
				ok = false
				print("  FAIL: outside %d-%d km/h" % [MIN_KMH, MAX_KMH])
	if rwd["ld3"] < rwd.values().max():
		ok = false
		print("FAIL: ld3 should have the highest top speed")
	print("TOP SPEED CHECK ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)
