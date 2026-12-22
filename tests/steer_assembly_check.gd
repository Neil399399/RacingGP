extends SceneTree
## Checks that each car model's front wheel assembly (upright, brake duct …)
## is split out and steers with the wheel, while only the tyre/rim rolls, and
## that every wheel rolls around its own (cambered) axle without wobbling.
## Usage: godot --headless -s res://tests/steer_assembly_check.gd

const MODELS := [
	"res://assets/cars/2026_redbull_rb22/scene.gltf",
	"res://assets/cars/2026_ferrari_sf-26/scene.gltf",
	"res://assets/cars/2026_mercedes_w17/scene.gltf",
	"res://assets/cars/2026_audi_r26/scene.gltf",
]


func _init() -> void:
	await process_frame
	var ok := true
	for path in MODELS:
		var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as RigidBody3D
		car.freeze = true
		root.add_child(car)
		var loader := car.get_node("ExternalModel") as CarModelLoader
		loader.load_model(path, 180.0)
		for slot in CarModelLoader.WHEEL_SLOTS:
			var wobble := await _wobble_mm(car, loader, slot)
			ok = _check(ok, wobble < 1.0, "%s %s rolls true (wobble %.2f mm)" % [path.get_base_dir().get_file(), slot, wobble])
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
			ok = _check(ok, tris > 200, "%s %s: upright split out (%d tris)" % [path.get_base_dir().get_file(), slot, tris])
			if pivot:
				ok = _check(ok, is_equal_approx(pivot.rotation.y, -0.35), "%s steers the whole assembly" % slot)
				ok = _check(ok, roll != null and upright != null and not roll.is_ancestor_of(upright), "%s only the wheel rolls" % slot)
		for slot in ["WheelRL", "WheelRR"]:
			var pivot := loader.get_node_or_null("ModelWheel_%s" % slot) as Node3D
			ok = _check(ok, pivot != null and pivot.get_node_or_null("Upright") == null, "%s rear: no steered upright" % slot)
		car.queue_free()
		await process_frame
	print("STEER ASSEMBLY CHECK: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


## Turns the wheel through one revolution and returns how far (mm) the tyre's
## outermost sideways point near the top moves; 0 for a wheel that spins true.
func _wobble_mm(car: Node3D, loader: CarModelLoader, slot: String) -> float:
	var roll := loader.get_node("ModelWheel_%s/Roll" % slot) as Node3D
	var mesh := (roll.get_node("Wheel") as MeshInstance3D).mesh
	var verts := PackedVector3Array()
	for s in mesh.get_surface_count():
		if TyreSkin.is_tyre_material(mesh.surface_get_material(s)):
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
