extends SceneTree
## Checks that every garage car's front wheel assembly (upright, brake duct …)
## is split out and steers with the wheel, while only the tyre/rim rolls, and
## that every wheel rolls around its own (cambered) axle without wobbling.
## Usage: godot --headless -s res://tests/steer_assembly_check.gd

const GARAGE := "res://resources/cars/garage_catalog.tres"


func _init() -> void:
	await process_frame
	var ok := true
	for def in (load(GARAGE) as GarageCatalog).cars:
		if def.model_path.is_empty():
			print("  --   %s: box body, no model to check" % def.id)
			continue
		var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as RigidBody3D
		car.freeze = true
		root.add_child(car)
		var loader := car.get_node("ExternalModel") as CarModelLoader
		if not loader.load_model(def.model_path, def.model_yaw_degrees):
			ok = _check(ok, false, "%s: model loads" % def.id)
			car.free()
			continue
		var missing := CarMaterials.missing(loader)
		ok = _check(ok, missing.is_empty(), "%s: has every needed material %s" % [def.id, missing])
		for slot in CarModel.WHEEL_SLOTS:
			var wobble := await _wobble_mm(car, loader, slot)
			ok = _check(ok, wobble < 1.0, "%s %s rolls true (wobble %.2f mm)" % [def.id, slot, wobble])
		car.set("steer_angle", 0.35)
		await process_frame
		await process_frame
		for slot in ["WheelFL", "WheelFR"]:
			var pivot := loader.get_node_or_null("ModelWheel_%s" % slot) as Node3D
			var upright := pivot.get_node_or_null("Upright") as MeshInstance3D if pivot else null
			var roll := pivot.get_node_or_null("Roll") as Node3D if pivot else null
			var tris := 0
			if upright:
				for s in upright.mesh.get_surface_count():
					tris += (upright.mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			ok = _check(ok, tris > 200, "%s %s: upright split out (%d tris)" % [def.id, slot, tris])
			if pivot:
				ok = _check(ok, is_equal_approx(pivot.rotation.y, -0.35), "%s steers the whole assembly" % slot)
				ok = _check(ok, roll != null and upright != null and not roll.is_ancestor_of(upright), "%s only the wheel rolls" % slot)
		for slot in ["WheelRL", "WheelRR"]:
			var pivot := loader.get_node_or_null("ModelWheel_%s" % slot) as Node3D
			ok = _check(ok, pivot != null and pivot.get_node_or_null("Upright") == null, "%s rear: no steered upright" % slot)
		ok = await _check_rival(ok, def, car, loader)
		car.queue_free()
		await process_frame
	print("STEER ASSEMBLY CHECK: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


## The light model must stand on the same wheels as the full one, and steer and roll.
func _check_rival(ok: bool, def: CarDefinition, car: Node3D, loader: CarModelLoader) -> bool:
	if def.rival_path.is_empty():
		print("  --   %s: no light model, AI drivers use the full one" % def.id)
		return ok
	var full := loader.wheels.duplicate(true)
	loader.load_rival(load(def.rival_path) as RivalModel, null)
	await process_frame
	await process_frame
	# A tyre in the body would stay put while the real wheels steer and roll
	var body := (loader.model.get_node(^"Body") as MeshInstance3D).mesh
	var stuck := range(body.get_surface_count()).any(func(i: int) -> bool: return CarMaterials.is_tyre(body.surface_get_material(i)))
	ok = _check(ok, not stuck, "%s: light model has no tyres stuck in the body" % def.id)
	for slot: String in CarModel.WHEEL_SLOTS:
		var light: Dictionary = loader.wheels.get(slot, {})
		ok = _check(ok, full.has(slot) and not light.is_empty(), "%s %s: in both models" % [def.id, slot])
		if not full.has(slot) or light.is_empty():
			continue
		var off := (full[slot].center as Vector3).distance_to(light.center) * 1000.0
		ok = _check(ok, off < 1.0 and (full[slot].axle as Vector3).angle_to(light.axle) < 0.001, "%s %s: light model wheel in the same place (%.2f mm)" % [def.id, slot, off])
		var want := -0.35 if slot in CarModel.STEERED_SLOTS else 0.0
		ok = _check(ok, absf((light.pivot as Node3D).rotation.y - want) < 0.001, "%s %s: light model steers" % [def.id, slot])
	return ok


## Turns the wheel through one revolution and returns how far (mm) the tyre's
## outermost sideways point near the top moves; 0 for a wheel that spins true.
func _wobble_mm(car: Node3D, loader: CarModelLoader, slot: String) -> float:
	var roll := loader.get_node("ModelWheel_%s/Roll" % slot) as Node3D
	var mesh := (roll.get_node("Wheel") as MeshInstance3D).mesh
	var verts := PackedVector3Array()
	for s in mesh.get_surface_count():
		if CarMaterials.is_tyre(mesh.surface_get_material(s)):
			verts.append_array(mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX])
	var lo := INF
	var hi := -INF
	for step in 8:
		for w in car.get("_wheels"):
			w.spin_angle = TAU * step / 8.0
		await process_frame
		var side := -INF
		for v in verts:
			var p := roll.basis * v
			if p.y > 0.0 and absf(p.z) < 0.06:
				side = maxf(side, p.x)
		lo = minf(lo, side)
		hi = maxf(hi, side)
	return (hi - lo) * 1000.0


func _check(ok: bool, cond: bool, label: String) -> bool:
	print(("  ok   " if cond else "  FAIL ") + label)
	return ok and cond
