extends Check
## 超車模式：電力上限、每條賽道的偵測點、一秒判定、電量用完就停、實際快多少，以及按鍵和儀表燈。
## 用法：godot --headless --fixed-fps 120 res://tests/overtake_mode_check.tscn

const LANE := 60.0
## 多出來的電力最少、最多該快多少（km/h）；太多就會變成按了必過
const GAIN := Vector2(4.0, 25.0)

var _ground: Array[Node] = []


func _run() -> void:
	_check_power()
	_check_lines()
	_check_detection()
	await _check_speed()
	await _check_race()


func _check_power() -> void:
	var s := CarSetup.new()
	expect(s.electric_loss_kw(330.0, true) == 0.0, "overtake: full electric power at 330 km/h")
	expect(is_equal_approx(s.electric_loss_kw(345.0, true), 150.0), "overtake: 200 kW left at 345 km/h")
	expect(is_equal_approx(s.electric_loss_kw(355.0, true), 350.0), "overtake: nothing left from 355 km/h")
	var never_worse := true
	for v in range(0, 400, 5):
		never_worse = never_worse and s.electric_loss_kw(v, true) <= s.electric_loss_kw(v)
	expect(never_worse, "overtake never gives less power than normal")


func _check_lines() -> void:
	for def in tracks_to_check([]):
		var g := TrackGeometry.new(def)
		var lines := g.overtake_lines(def.straight_zones)
		expect(lines.x > g.length * 0.5 and lines.y > lines.x and lines.y - lines.x < 300.0 and lines.y < g.length,
			"%s: detection at %.0f m, usable from %.0f m (lap %.0f m)" % [def.id, lines.x, lines.y, g.length])


## 前車先過偵測點，後車晚 gap 秒過，再開到啟動點。
func _check_detection() -> void:
	var def: TrackDefinition = load("res://resources/tracks/it-1922.tres")
	var g := TrackGeometry.new(def)
	for it: Array in [[0.9, 1, true], [1.1, 1, false], [0.9, 0, false]]:
		var det := OvertakeDetection.new(g, def.straight_zones)
		var front := _entry()
		var back := _entry()
		# lap 0 = 起跑後還沒過起終點線
		var base: float = (int(it[1]) - 1) * g.length
		var label := "%.1f s behind%s" % [it[0], "" if it[1] else ", before the first lap"]
		_pass(det, front, base + det.detection, 10.0)
		_pass(det, back, base + det.detection, 10.0 + float(it[0]))
		expect(not front.car.overtake.granted, "%s: nothing for the car in front" % label)
		expect(back.car.overtake.granted == it[2] and not back.car.overtake.usable, "%s: %s" % [label, "gets overtake mode" if it[2] else "gets nothing"])
		back.car.overtake.hold(true)
		expect(not back.car.overtake.active, "%s: not usable before the activation point" % label)
		_pass(det, back, base + det.activation, 12.0)
		back.car.overtake.hold(true)
		expect(back.car.overtake.active == it[2], "%s: %s after it" % [label, "usable" if it[2] else "still nothing"])
		_pass(det, back, base + g.length + det.detection, 90.0)
		expect(not back.car.overtake.granted, "%s: gone at the next detection point" % label)
		# 被重置到後面、再開過一次同一點：前一個通過的是自己
		_pass(det, back, base + g.length + det.detection, 90.5)
		expect(not back.car.overtake.granted, "%s: a car cannot follow itself" % label)
		front.car.free()
		back.car.free()


func _entry() -> RaceEntry:
	var e := RaceEntry.new()
	e.car = (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate()
	e.speed = 80.0
	return e


## 以 80 m/s 剛好在 time 過 distance 這一點。
func _pass(det: OvertakeDetection, e: RaceEntry, distance: float, time: float) -> void:
	e.distance = distance + 0.4
	det.update(e, distance - 0.2, time + 0.005)


## 三台車翼片都打開、從 250 km/h 全油門：一般、一次的電量、不限電量。
func _check_speed() -> void:
	for k in 5:
		var body := StaticBody3D.new()
		body.set_meta("surface", Surfaces.ASPHALT)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(400, 4, 1000)
		shape.shape = box
		body.add_child(shape)
		body.position = Vector3(0, -2, 100 - k * 1000)
		add_child(body)
		_ground.append(body)
	var cars: Array[CarController] = []
	for i in 3:
		var car: CarController = (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate()
		add_child(car)
		car.apply_setup(load("res://resources/cars/f1_car_setup.tres"))
		car.set_tyre(load("res://resources/tyres/medium.tres"))
		car.aero.amount = 1.0
		car.teleport(Transform3D(Basis(), Vector3((i - 1) * LANE, 0.6, 0)))
		car.linear_velocity = Vector3(0, 0, -250.0 / 3.6)
		car.driver = _Holding.new(i > 0)
		car.controls_enabled = true
		car.overtake.grant()
		car.overtake.enable()
		cars.append(car)
	var top := [0.0, 0.0, 0.0]
	var empty_at := 0.0
	var at_1km := [0.0, 0.0, 0.0]
	for step in 40 * 120:
		await get_tree().physics_frame
		for i in 3:
			top[i] = maxf(top[i], cars[i].speed_kmh)
			if at_1km[i] == 0.0 and cars[i].global_position.z < -1000.0:
				at_1km[i] = step / 120.0
		cars[2].overtake.energy = OvertakeMode.ENERGY
		if empty_at == 0.0 and cars[1].overtake.energy == 0.0:
			empty_at = step / 120.0
		if cars.any(func(c: CarController) -> bool: return c.global_position.z < -3800.0):
			break
	print("  top %.1f / %.1f / %.1f km/h, 1 km in %.2f / %.2f / %.2f s, empty after %.1f s" % (top + at_1km + [empty_at]))
	expect(cars[0].overtake.charge() == 1.0, "no button, no energy used")
	expect(empty_at > 0.0 and not cars[1].overtake.active, "the energy runs out and overtake mode stops")
	expect(at_1km[1] < at_1km[0], "one charge is faster over 1 km")
	expect(top[2] - top[0] >= GAIN.x and top[2] - top[0] <= GAIN.y, "without a limit it adds %.1f km/h" % (top[2] - top[0]))
	for n: Node in cars + _ground:
		n.queue_free()
	await frames(2)


class _Holding extends HeldPedals:
	var held: bool

	func _init(p_held: bool) -> void:
		super(1.0)
		held = p_held

	func drive(command: DriveCommand, delta: float, speed_kmh: float, setup: CarSetup) -> void:
		super(command, delta, speed_kmh, setup)
		command.overtake = held


## 比賽場景：按鍵傳到車子，燈在取得時亮起，和直線模式燈並排在儀表裡。
func _check_race() -> void:
	GameState.selected_track = load("res://resources/tracks/it-1922.tres")
	var s := RaceSettings.new()
	s.opponents = 1
	GameState.race_settings = s
	var race: Race = (load("res://scenes/race.tscn") as PackedScene).instantiate()
	add_child(race)
	await frames(2)
	race.car.controls_enabled = true
	expect(not race.hud.overtake_light.has_news(), "the light is off without overtake mode")
	race.car.overtake.grant()
	await frames(2)
	expect(race.hud.overtake_light.visible and race.hud.overtake_light.has_news(), "the light shows once it is granted")
	expect(race.hud.overtake_light.text() == "OT" and not race.hud.overtake_light.can_use(), "it names no button before the activation point")
	race.car.overtake.enable()
	expect(race.hud.overtake_light.text() == "OT  F", "it names the button after it")
	expect(not race.hud.overtake_light.get_global_rect().intersects(race.hud.straight_light.get_global_rect()), "it does not cover the straight mode light")
	for light: HudModeLight in [race.hud.overtake_light, race.hud.straight_light]:
		expect(race.hud.dash.get_global_rect().encloses(light.get_global_rect()), "%s sits inside the dash" % light.get_script().get_global_name())
	var command := DriveCommand.new()
	Input.action_press(&"overtake")
	race.player_driver.drive(command, 0.01, 300.0, race.car.setup)
	expect(command.overtake, "holding the button asks for overtake mode")
	race.car.overtake.hold(command.overtake)
	expect(race.hud.overtake_light.is_on(), "the light says it is on")
	Input.action_release(&"overtake")
	race.player_driver.drive(command, 0.01, 300.0, race.car.setup)
	expect(not command.overtake, "letting go stops it")
	_check_touch(race)
	race.queue_free()
	await frames(2)


## 觸控：點一下 OT 開、再點一下關，不用一直按著；電量失效時自己放開。SM 只在手動時出現。
func _check_touch(race: Race) -> void:
	var touch := TouchControls.new()
	touch.bind(race.car, race.hud)
	race.player_driver.add_device(touch.device)
	race.add_child(touch)
	race.hud.overtake_light.enabled = true
	race.car.aero.auto = true
	expect(touch._mode_buttons().size() == 1, "touch: only OT while straight mode is automatic")
	race.car.aero.auto = false
	expect(touch._mode_buttons().size() == 2, "touch: SM joins it when straight mode is manual")
	var command := DriveCommand.new()
	var at: Vector2 = (touch._mode_buttons()[0][2] as Rect2).get_center()
	for wanted: bool in [true, false, true]:
		for pressed: bool in [true, false]:
			var ev := InputEventScreenTouch.new()
			ev.position = at
			ev.pressed = pressed
			touch._input(ev)
		race.player_driver.drive(command, 0.01, 300.0, race.car.setup)
		expect(command.overtake == wanted, "touch: a tap turns overtake %s" % ("on" if wanted else "off"))
	race.car.overtake.revoke()
	touch._process(0.0)
	race.player_driver.drive(command, 0.01, 300.0, race.car.setup)
	expect(not command.overtake, "touch: it lets go once the energy is gone")
	expect(race.hud.overtake_light.text() == "OT", "touch: the dash names no key")
