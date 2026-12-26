extends Check
## 撞車損傷：撞哪裡壞哪裡、撞越重壞越多、操控真的變差、重置會修好，以及設定關閉時沒有作用。
## 用法：godot --headless --fixed-fps 120 res://tests/car_damage_check.tscn

const P := CarDamage.Part
const FULL := RaceSettings.Damage.FULL
const LOOKS := RaceSettings.Damage.LOOKS
const OFF := RaceSettings.Damage.OFF
const GARAGE := "res://resources/cars/garage_catalog.tres"

var _broken: Array = []


func _run() -> void:
	_build_ground()
	await _check_head_on()
	await _check_sides()
	await _check_cars()
	await _check_handling()
	await _check_models()
	await _check_race()


func _build_ground() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(3000, 1, 3000))
	_box(Vector3(0, 2, -100), Vector3(60, 4, 1))


func _box(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	body.position = at
	add_child(body)


func _spawn(at: Vector3, yaw_deg := 0.0, mode: int = FULL) -> CarController:
	var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as CarController
	var model := car.get_node(^"ExternalModel")
	car.remove_child(model)
	model.free()
	add_child(car)
	car.teleport(Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), at))
	car.damage.mode = mode
	return car


## 從牆前 room 公尺以 kmh 往 -Z 滑過去；yaw_deg 是車身的方向。回傳各零件的損傷。
func _crash(kmh: float, yaw_deg := 0.0, mode: int = FULL, slide := 0.0) -> PackedFloat32Array:
	var car := _spawn(Vector3(0, 0.05, -90.0 if yaw_deg == 0.0 else -93.0), yaw_deg, mode)
	await physics_frames(30)
	car.linear_velocity = Vector3(slide / 3.6, 0, -kmh / 3.6)
	await physics_frames(200)
	var levels := car.damage.levels.duplicate()
	car.queue_free()
	await physics_frames(2)
	return levels


func _check_head_on() -> void:
	var soft := await _crash(9.0)
	expect(soft.count(0.0) == soft.size(), "touching the wall at 9 km/h breaks nothing %s" % soft)
	var medium := await _crash(30.0)
	var hard := await _crash(90.0)
	expect(medium[P.WING_FL] > 0.1 and medium[P.WING_FL] < CarDamage.LOST_AT, "30 km/h bends the front wing (%.2f)" % medium[P.WING_FL])
	expect(hard[P.WING_FL] >= CarDamage.LOST_AT and hard[P.WING_FR] >= CarDamage.LOST_AT, "90 km/h breaks both halves off")
	expect(hard[P.WHEEL_FL] > medium[P.WHEEL_FL] and hard[P.WING_REAR] == 0.0 and hard[P.WHEEL_RL] == 0.0, "a head-on crash does not touch the rear %s" % hard)
	var off := await _crash(90.0, 0.0, OFF)
	expect(off.count(0.0) == off.size(), "damage off: nothing breaks")


func _check_sides() -> void:
	var back := await _crash(60.0, 180.0)
	expect(back[P.WING_REAR] >= CarDamage.LOST_AT and back[P.WING_FL] == 0.0, "backwards into the wall breaks the rear wing %s" % back)
	var side := await _crash(50.0, 90.0)
	# 車頭朝 -X，右側朝牆
	expect(side[P.WHEEL_FR] > 0.1 and side[P.WHEEL_RR] > 0.1 and side[P.WHEEL_FL] < 0.05 and side[P.WHEEL_RL] < 0.05, "a side hit bends the wheels on that side only %s" % side)
	var scrape := await _crash(6.0, 90.0, FULL, -200.0)
	expect(scrape.count(0.0) == scrape.size(), "sliding along the wall at 200 km/h breaks nothing %s" % scrape)


func _check_cars() -> void:
	var front := _spawn(Vector3(20, 0.05, 0))
	var rear := _spawn(Vector3(20, 0.05, 9))
	await physics_frames(30)
	rear.linear_velocity = Vector3(0, 0, -20)
	await physics_frames(120)
	expect(rear.damage.levels[P.WING_FL] > 0.1 and rear.damage.levels[P.WING_REAR] == 0.0, "hitting a car from behind damages the front wing %s" % rear.damage.levels)
	expect(front.damage.levels[P.WING_REAR] > 0.1 and front.damage.levels[P.WING_FL] == 0.0, "and the other car's rear wing %s" % front.damage.levels)
	front.queue_free()
	rear.queue_free()
	await physics_frames(2)


func _check_handling() -> void:
	var good := await _corner([], FULL)
	var no_front := await _corner([P.WING_FL, P.WING_FR], FULL)
	var looks := await _corner([P.WING_FL, P.WING_FR], LOOKS)
	expect(no_front < good * 0.85, "without the front wing the car turns less (%.3f of %.3f rad/s)" % [no_front, good])
	expect(absf(looks - good) < good * 0.01, "looks only: turns the same (%.3f)" % looks)
	var drift := await _drift([])
	var pull := await _drift([P.WHEEL_FL])
	expect(absf(drift) < 0.5 and pull > 2.0, "a bent left front wheel pulls the car to the right (%.1f m, straight car %.1f m)" % [pull, drift])


func _moving(parts: Array, mode: int) -> CarController:
	var car := _spawn(Vector3(0, 0.05, 1200), 0.0, mode)
	for p: int in parts:
		car.damage.levels[p] = 1.0
	car.damage._update()
	car.controls_enabled = true
	car.linear_velocity = Vector3(0, 0, -60)
	return car


## 216 km/h 輕打方向、車子剛穩定下來時的轉向角速度。
func _corner(parts: Array, mode: int) -> float:
	var car := _moving(parts, mode)
	var pedals := HeldPedals.new(0.3)
	pedals.steer = 0.3
	car.driver = pedals
	await physics_frames(30)
	var sum := 0.0
	for i in 20:
		await get_tree().physics_frame
		sum -= car.angular_velocity.y
	car.queue_free()
	return sum / 20.0


func _drift(parts: Array) -> float:
	var car := _moving(parts, FULL)
	car.driver = HeldPedals.new(0.4)
	await physics_frames(360)
	var x := car.global_position.x
	car.queue_free()
	return x


## 每台車的完整車模和精簡車模都要切得出三片翼片，撞壞時會歪、會掉、會修好。
func _check_models() -> void:
	for def in (load(GARAGE) as GarageCatalog).cars:
		var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as CarController
		car.freeze = true
		add_child(car)
		car.damage.mode = FULL
		var loader := car.get_node(^"ExternalModel") as CarModelLoader
		var boxes := []
		for light: bool in [false, true]:
			var label := "%s %s" % [def.id, "light" if light else "full"]
			if light:
				loader.load_rival(load(def.rival_path) as RivalModel, null)
			else:
				loader.load_model(def.model_path, def.model_yaw_degrees)
			var size := []
			for slot: String in CarModel.WING_SLOTS:
				var wing := loader.wing_mesh(slot)
				size.append(wing.mesh.get_aabb().size if wing else Vector3.ZERO)
			boxes.append(size)
			expect(size[0].x > 0.6 and size[1].x > 0.6 and size[2].x > 0.8 and size[2].y > 0.3, "%s: wings cut out %s" % [label, size])
			var before := _debris()
			car.damage.hit(Vector3(-0.9, 0.36, -2.7), 8.0)
			var left := loader.wing_mesh("WingFL")
			expect(left.visible and left.basis != Basis.IDENTITY and left.material_overlay != null, "%s: a light hit bends the wing and leaves a mark" % label)
			car.damage.hit(Vector3(-0.9, 0.36, -2.7), 25.0)
			expect(not left.visible and _debris() == before + 1, "%s: a hard hit breaks it off" % label)
			expect(loader.wing_mesh("WingRear").visible, "%s: the rear wing stays" % label)
			car.damage.repair()
			expect(left.visible and left.basis.is_equal_approx(Basis.IDENTITY) and left.material_overlay == null, "%s: repaired" % label)
		var same := range(3).all(func(i: int) -> bool: return (boxes[0][i] - boxes[1][i]).length() < 0.15)
		expect(same, "%s: both models lose the same wings" % def.id)
		car.queue_free()
		await frames()


func _debris() -> int:
	return get_children().filter(func(n: Node) -> bool: return n is RigidBody3D and not n is CarController and not n.is_queued_for_deletion()).size()


## 設定會存檔、會傳到每台車；玩家撞壞時有提示，重置就修好。
func _check_race() -> void:
	var s := RaceSettings.new()
	s.damage = LOOKS
	s.save()
	expect(RaceSettings.load_saved().damage == LOOKS, "the setting survives save / load")
	s.damage = FULL
	s.opponents = 2
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	GameState.race_settings = s
	var race := (load("res://scenes/race.tscn") as PackedScene).instantiate() as Race
	add_child(race)
	await frames(2)
	expect(race.director.entries.all(func(e: RaceEntry) -> bool: return e.car.damage.mode == FULL), "every car in the race can be damaged")
	race.car.damage.part_broken.connect(func(p: int) -> void: _broken.append(p))
	race.car.damage.hit(Vector3(0.9, 0.36, -2.7), 25.0)
	expect(P.WING_FR in _broken and race.hud.toast_panel.visible, "the driver is told what broke")
	expect(race.car.damage.pace() < 0.97, "an AI driver would slow down (%.2f)" % race.car.damage.pace())
	race._reset_car()
	expect(not race.car.damage.is_damaged() and race.car.damage.pace() == 1.0, "resetting the car repairs it")
	race.queue_free()
	await frames(2)
