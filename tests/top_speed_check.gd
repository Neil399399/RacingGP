extends Check
## 量測每台車在平直柏油上的極速（全油門、中性胎、RWD / AWD，RWD 再加上直線模式），並檢查：
## - 剛體沒有額外的線性阻尼（Godot 預設 0.1 會變成隱藏的風阻，極速少約 80 km/h）
## - RWD 極速落在真實 F1 的範圍，且引擎最強的 RB22（gp1）確實最快
## - 直線模式的極速比關著高，但不會快過真實的 F1
## - 從 300 km/h 全力煞停的距離（只印出，供調校參考）
## 用法：godot --headless --fixed-fps 120 res://tests/top_speed_check.tscn

const GARAGE := "res://resources/cars/garage_catalog.tres"
const LANE := 60.0
const RUN_TIME := 45.0
const BRAKE_FROM_KMH := 300.0
const MIN_KMH := 300.0
const MAX_KMH := 350.0
## 直線模式（翼片全開）至少快這麼多
const OPEN_GAIN_KMH := 6.0

signal _stopped

var _runs: Array[Dictionary] = []
var _time := 0.0
var _braking := false


func _run() -> void:
	# Jolt 的單一平面有範圍限制，用 1 km 的方塊接成長直線
	for k in 9:
		var ground := StaticBody3D.new()
		ground.set_meta("surface", Surfaces.ASPHALT)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1200, 4, 1000)
		cs.shape = box
		ground.add_child(cs)
		add_child(ground)
		ground.position = Vector3(400, -2, 400 - k * 1000)
	for run in [[CarSetup.Drivetrain.RWD, false], [CarSetup.Drivetrain.AWD, false], [CarSetup.Drivetrain.RWD, true]]:
		for def in (load(GARAGE) as GarageCatalog).cars:
			var setup := def.setup.duplicate() as CarSetup
			setup.drivetrain = run[0]
			var car: CarController = load("res://scenes/car/f1_car.tscn").instantiate()
			add_child(car)
			car.apply_setup(setup)
			# 沒有賽道，ActiveAero 不會動，翼片停在這裡設定的位置
			car.aero.amount = 1.0 if run[1] else 0.0
			car.set_tyre(load("res://resources/tyres/medium.tres"))
			car.teleport(Transform3D(Basis(), Vector3(_runs.size() * LANE, 0.6, 0)))
			var pedals := HeldPedals.new(1.0)
			car.driver = pedals
			car.controls_enabled = true
			_runs.append({"id": def.id, "open": run[1], "car": car, "pedals": pedals, "max": 0.0, "t200": 0.0, "from": 0.0, "stop": 0.0})
	await _stopped
	set_physics_process(false)
	_judge()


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
			r.car.aero.amount = 0.0
	elif _braking and _runs.all(func(r): return r.stop > 0.0) or _time > RUN_TIME + 20.0:
		_stopped.emit()


func _judge() -> void:
	var rwd := {}
	var open := {}
	for r in _runs:
		var car: CarController = r.car
		var label := "%s %s" % [r.id, car.setup.drivetrain_name() + (" straight mode" if r.open else "")]
		expect(r.stop > 0.0, "%s: top %.1f km/h  0-200 %.2f s  brake 300-0 %.0f m" % [label, r.max, r.t200, r.stop])
		expect(car.linear_damp_mode == RigidBody3D.DAMP_MODE_REPLACE and car.linear_damp == 0.0, "%s: no hidden drag from linear damping" % label)
		if car.setup.drivetrain == CarSetup.Drivetrain.RWD:
			(open if r.open else rwd)[r.id] = r.max
			expect(r.max >= MIN_KMH and r.max <= MAX_KMH, "%s: top speed within %d-%d km/h" % [label, MIN_KMH, MAX_KMH])
	expect(rwd["gp1"] >= rwd.values().max(), "gp1 has the highest top speed")
	for id: String in rwd:
		expect(open[id] >= rwd[id] + OPEN_GAIN_KMH, "%s: straight mode adds %.1f km/h" % [id, open[id] - rwd[id]])
