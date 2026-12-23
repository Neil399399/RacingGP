extends Node
## Checks the cockpit view: every garage car's steering wheel is split out and
## turns the right way, the eye point sits behind it, and the camera cycles
## through chase, cockpit and T-cam.
## Usage: godot --headless res://tests/cockpit_view_check.tscn

const GARAGE := "res://resources/cars/garage_catalog.tres"
const STEER := 0.2


func _ready() -> void:
	var ok := true
	var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as CarController
	car.freeze = true
	add_child(car)
	car.set_physics_process(false)
	var loader := car.get_node("ExternalModel") as CarModelLoader
	var mount := car.get_node("CockpitMount") as Node3D
	var box_eye := mount.position
	for def in (load(GARAGE) as GarageCatalog).cars:
		var id := def.id
		if def.model_path.is_empty():
			print("  --   %s: box body, no steering wheel" % id)
			continue
		loader.load_model(def.model_path, def.model_yaw_degrees)
		var rig := loader.cockpit
		ok = _check(ok, rig != null and rig.get_child_count() >= 5, "%s: steering wheel split out" % id)
		if rig == null:
			continue
		var eye := mount.position - rig.position
		ok = _check(ok, eye.y > 0.1 and eye.z > 0.3 and absf(mount.position.x) < 0.01, "%s: eye above and behind the wheel, centred" % id)
		# A model with the wrong model_yaw_degrees has its steering wheel behind the middle
		ok = _check(ok, rig.position.z < -0.1, "%s: nose points forward (steering wheel at z %.2f m)" % [id, rig.position.z])
		ok = _check(ok, rig.column_axis.z > 0.9, "%s: column points at the driver" % id)
		var w := rig.screen_box.size
		ok = _check(ok, rig.has_screen() and absf(w.x / w.y - float(HudWheelScreen.SIZE.x) / HudWheelScreen.SIZE.y) < 0.1, "%s: wheel screen found (%.0f x %.0f mm)" % [id, w.x * 1000.0, w.y * 1000.0])
		car.steer_angle = STEER
		await get_tree().process_frame
		await get_tree().process_frame
		# Steering right: the top of the wheel moves to the right (+X)
		ok = _check(ok, rig.basis.y.x > 0.5, "%s: turns right with the front wheels" % id)
		car.steer_angle = 0.0
	loader.load_model("")
	ok = _check(ok, loader.cockpit == null and mount.position.is_equal_approx(box_eye), "box body: default eye point restored")

	var camera := RaceCamera.new()
	camera.target = car
	add_child(camera)
	var seen: Array[String] = [camera.mode_name()]
	for i in 3:
		camera.toggle_mode()
		seen.append(camera.mode_name())
		if camera.mode == RaceCamera.Mode.COCKPIT:
			ok = _check(ok, camera.global_position.is_equal_approx(mount.global_position), "cockpit camera sits at the eye point")
	ok = _check(ok, seen == ["CHASE", "COCKPIT", "T-CAM", "CHASE"], "camera cycles %s" % [seen])
	camera.free()
	car.free()

	var race := (load("res://scenes/race.tscn") as PackedScene).instantiate() as Race
	add_child(race)
	await get_tree().process_frame
	var dash_shown: Array[bool] = []
	for i in 3:
		await get_tree().process_frame
		await get_tree().process_frame
		dash_shown.append(race.hud.dash.visible)
		race.camera.toggle_mode()
	ok = _check(ok, race.hud.wheel_screen != null, "race: gear and speed drawn on the wheel screen")
	ok = _check(ok, dash_shown == [true, false, true], "race: bottom dash hidden only in the cockpit view")
	print("COCKPIT VIEW CHECK: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


func _check(ok: bool, cond: bool, label: String) -> bool:
	print(("  ok   " if cond else "  FAIL ") + label)
	return ok and cond
