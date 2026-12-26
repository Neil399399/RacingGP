extends Check
## 直線模式：翼片什麼時候開、關，對極速的影響，以及每條賽道的區段是否合理。
## 用法：godot --headless --fixed-fps 120 res://tests/straight_mode_check.tscn

const GARAGE := "res://resources/cars/garage_catalog.tres"
## 區段裡的彎，翼片打開時也要能全油門過：胎況剩這麼多時的過彎極速不能低於 FLAT_OUT_KMH
const GRIP := 0.9
## 區段短於這個就來不及用
const MIN_LENGTH := 200.0
## 估算進區段的車速時，往前多遠開始算（公尺）
const RUN_UP := 900.0
## 實際開車的測試用的區段：蒙札起終點直線的前段
const ZONE := Vector2(5300.0, 200.0)

var _race: Race
var _car: CarController


func _run() -> void:
	_check_power()
	_check_zones()
	await _check_race(false)
	await _check_race(true)
	await _check_settings()


func _check_power() -> void:
	var s := CarSetup.new()
	expect(s.electric_loss_kw(100.0) == 0.0 and s.electric_loss_kw(290.0) == 0.0, "full electric power up to 290 km/h")
	expect(is_equal_approx(s.electric_loss_kw(320.0), 150.0), "320 km/h: 200 kW left")
	expect(is_equal_approx(s.electric_loss_kw(345.0), 350.0) and is_equal_approx(s.electric_loss_kw(400.0), 350.0), "nothing left from 345 km/h")


## 每條賽道：區段在賽道長度內、不重疊、夠長，而且翼片開著也過得去。
func _check_zones() -> void:
	var cars := (load(GARAGE) as GarageCatalog).cars
	for def in tracks_to_check([]):
		if def.straight_zones.is_empty():
			expect(def.id in ["mc-1929", "test"], "%s: no straight mode" % def.id)
			continue
		var line := RaceLine.new(TrackGeometry.new(def))
		var used := 0.0
		var shortest := INF
		var slowest := INF
		var ok := true
		for z in def.straight_zones:
			ok = ok and z.x >= 0.0 and z.y >= 0.0 and z.x < line.length and z.y < line.length
			var length := fposmod(z.y - z.x, line.length)
			used += length
			shortest = minf(shortest, length)
		var covered := 0.0
		for i in line.count:
			covered += line.step if def.in_straight_zone(i * line.step) else 0.0
		expect(ok and shortest >= MIN_LENGTH and absf(covered - used) < 60.0, "%s: %d zones, shortest %.0f m, no overlap" % [def.id, def.straight_zones.size(), shortest])
		var spot := ""
		for car in cars:
			var where := []
			var slack := _slack(line, def, car.setup, where)
			if slack < slowest:
				slowest = slack
				spot = ", %.0f m: %.0f of %.0f km/h" % where
		expect(slowest >= 1.0, "%s: every zone is flat out with the wings open (%.2f x the speed reached%s)" % [def.id, slowest, spot])


## 區段裡最緊的地方：翼片開著的過彎極速 ÷ 那裡實際跑得到的車速。where 填入那個位置。
func _slack(line: RaceLine, def: TrackDefinition, setup: CarSetup, where: Array) -> float:
	var mu := SpeedLine.base_mu(setup, 0.93) * GRIP
	var open_aero := setup.downforce_coef * setup.straight_downforce_scale / setup.mass
	var profile := line.make_profile(setup, 1.0)
	var peak := setup.peak_torque_nm * 0.95 * 11000.0 * TAU / 60.0
	var worst := INF
	for z in def.straight_zones:
		var length := fposmod(z.y - z.x, line.length)
		# 從前面的彎開始加速，進區段時才是真的車速
		var d := -RUN_UP
		var v := line.safe_speed(profile, z.x + d, 1.0, 0.0)
		while d < length:
			v = minf(v, line.safe_speed(profile, z.x + d, 1.0, 0.0))
			var open := clampf(d / maxf(v, 1.0) / ActiveAero.TRAVEL_TIME, 0.0, 1.0)
			if open > 0.0:
				var aero := open_aero * lerpf(1.0 / setup.straight_downforce_scale, 1.0, open)
				var room := _curvature(line, z.x + d) - mu * aero
				var corner := sqrt(mu * 9.81 / room) if room > 0.0 else INF
				if corner / v < worst:
					worst = corner / v
					where.assign([fposmod(z.x + d, line.length), corner * 3.6, v * 3.6])
			var power := peak - setup.electric_loss_kw(v * 3.6) * 1000.0
			var drag := setup.drag_coef * lerpf(1.0, setup.straight_drag_scale, open)
			v += (minf(power / v, setup.max_wheel_force) - drag * v * v - 16.0 * v) / setup.mass / v * line.step
			d += line.step
	return worst


## 真的開比賽場景，把車放在蒙札大直線上；區段用自己的，前後才都是直的。
func _check_race(auto: bool) -> void:
	var label := "auto" if auto else "button"
	var def: TrackDefinition = load("res://resources/tracks/it-1922.tres").duplicate()
	def.straight_zones = PackedVector2Array([ZONE])
	GameState.selected_track = def
	GameState.race_settings = RaceSettings.practice()
	GameState.race_settings.auto_straight = auto
	_race = (load("res://scenes/race.tscn") as PackedScene).instantiate()
	add_child(_race)
	_car = _race.car
	_car.freeze = false
	_car.controls_enabled = true
	var pedals := HeldPedals.new(1.0)
	_car.driver = pedals
	var zone := ZONE
	await _place(zone.x - 80.0, 60.0)
	expect(not _car.aero.is_open and not _race.hud.straight_light.has_news(), "%s: closed before the zone" % label)
	await _until(func() -> bool: return _car.aero.in_zone)
	await physics_frames(3)
	await frames(2)
	expect(_race.hud.straight_light.visible and _race.hud.straight_light.can_use(), "%s: the light shows inside the zone" % label)
	expect(_car.aero.is_open == auto, "%s: %s when the zone starts" % [label, "opens" if auto else "waits"])
	if not auto:
		_car.command.straight_mode = true
		await physics_frames(2)
		expect(_car.aero.is_open, "button opens the wings")
		_car.command.straight_mode = true
		await physics_frames(2)
		expect(not _car.aero.is_open, "pressing again closes them")
		await physics_frames(130)
		expect(not _car.aero.is_open, "and they stay closed")
		_car.command.straight_mode = true
	await physics_frames(60)
	expect(_car.aero.is_open and _car.aero.amount == 1.0, "%s: fully open within half a second" % label)
	pedals.brake = 1.0
	pedals.throttle = 0.0
	await physics_frames(3)
	expect(not _car.aero.is_open, "%s: braking closes them" % label)
	await physics_frames(50)
	expect(_car.aero.amount == 0.0, "%s: fully closed again" % label)
	pedals.brake = 0.0
	pedals.throttle = 1.0
	# 早一點按，進區段時就會打開
	if not auto:
		await _place(zone.x - 30.0, 60.0)
		_car.command.straight_mode = true
		await _until(func() -> bool: return _car.aero.in_zone)
		await physics_frames(3)
		expect(_car.aero.is_open, "an early press opens them at the start of the zone")
	await _place(zone.y - 60.0, 70.0)
	if not _car.aero.is_open:
		_car.command.straight_mode = true
	await physics_frames(5)
	expect(_car.aero.is_open, "%s: open near the end of the zone" % label)
	await _until(func() -> bool: return not _car.aero.in_zone)
	await physics_frames(3)
	expect(not _car.aero.is_open, "%s: closes where the zone ends" % label)
	_race.queue_free()
	await frames(2)


func _place(progress: float, speed: float) -> void:
	var xf := _race.track.geometry.transform_at_progress(progress, 0.0, 0.05)
	_car.teleport(xf)
	_car.linear_velocity = -xf.basis.z * speed
	await physics_frames(4)


func _until(done: Callable) -> void:
	for i in 600:
		if done.call():
			return
		await get_tree().physics_frame


## 按鍵與選單。
func _check_settings() -> void:
	GameState.race_settings = RaceSettings.practice()
	GameState.race_settings.auto_straight = false
	_race = (load("res://scenes/race.tscn") as PackedScene).instantiate()
	add_child(_race)
	_race.car.controls_enabled = true
	_race.player_driver.press_straight_mode()
	var command := DriveCommand.new()
	_race.player_driver.drive(command, 0.01, 100.0, _race.car.setup)
	expect(command.straight_mode, "the button reaches the car as a command")
	_race.player_driver.drive(command, 0.01, 100.0, _race.car.setup)
	expect(not command.straight_mode, "one press counts once")
	_race.hud.pause_menu.straight_mode_requested.emit()
	expect(_race.car.aero.auto and RaceSettings.load_saved().auto_straight, "the pause menu switches to automatic and remembers it")
	_race.queue_free()
	await frames(2)
	var old := ConfigFile.new()
	old.set_value("gamepad", "toggle_line", PackedStringArray(["b0"]))
	old.save(SaveFolder.file(GamepadBindings.SAVE_FILE))
	InputSetup.load_saved()
	expect(InputSetup.gamepad_bindings.codes(&"straight_mode").is_empty(), "a button the player already uses is not taken over")


## 前後三個取樣點的平均曲率；單一點的尖峰只有 4 公尺長，車子感覺不到。
func _curvature(line: RaceLine, progress: float) -> float:
	var i := int(progress / line.step)
	var sum := 0.0
	for k in [-1, 0, 1]:
		sum += line._curv_line[posmod(i + k, line.count)]
	return sum / 3.0
