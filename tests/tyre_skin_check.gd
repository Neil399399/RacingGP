extends SceneTree
## Checks that every car model gets the chosen compound's sidewall texture on all
## four tyres, in the race (CarModelLoader) and on the setup turntable (TyreSkin).
## Usage: godot --headless -s res://tests/tyre_skin_check.gd

const MODELS := [
	"res://assets/cars/2026_redbull_rb22/scene.gltf",
	"res://assets/cars/2026_ferrari_sf-26/scene.gltf",
	"res://assets/cars/2026_mercedes_w17/scene.gltf",
	"res://assets/cars/2026_audi_r26/scene.gltf",
]
const COMPOUNDS := ["soft", "medium", "hard"]


func _init() -> void:
	await process_frame
	var ok := true
	for path: String in MODELS:
		var car_name := path.get_base_dir().get_file()
		var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as RigidBody3D
		car.freeze = true
		root.add_child(car)
		var loader := car.get_node("ExternalModel") as CarModelLoader
		# soft is set before the model loads, the others after
		loader.set_tyre(load("res://resources/tyres/soft.tres"))
		loader.load_model(path, 180.0)
		for id: String in COMPOUNDS:
			var compound := load("res://resources/tyres/%s.tres" % id) as TyreCompound
			ok = _check(ok, compound.sidewall_texture != null, "%s has a sidewall texture" % id)
			loader.set_tyre(compound)
			for slot in CarModelLoader.WHEEL_SLOTS:
				var wheel := loader.get_node_or_null("ModelWheel_%s/Roll/Wheel" % slot) as MeshInstance3D
				ok = _check(ok, wheel != null and _wears(wheel, compound), "%s %s race: %s" % [car_name, slot, id])
		car.queue_free()

		var holder := Node3D.new()
		root.add_child(holder)
		var model := (load(path) as PackedScene).instantiate() as Node3D
		holder.add_child(model)
		var materials := TyreSkin.apply_to_model(holder, model)
		ok = _check(ok, not materials.is_empty(), "%s turntable: tyres found" % car_name)
		if not materials.is_empty():
			var wheels: PackedVector4Array = materials[0].get_shader_parameter(&"wheels")
			for i in 4:
				ok = _check(ok, absf(wheels[i].w - 0.355) < 0.02, "%s turntable: tyre %d radius %.3f m" % [car_name, i, wheels[i].w])
		holder.queue_free()
		await process_frame
	print("TYRE SKIN CHECK: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _wears(wheel: MeshInstance3D, compound: TyreCompound) -> bool:
	var found := false
	for s in wheel.mesh.get_surface_count():
		var mat := wheel.mesh.surface_get_material(s)
		if not TyreSkin.is_tyre_material(mat):
			continue
		found = true
		var sm := mat as ShaderMaterial
		if sm == null or sm.get_shader_parameter(&"sidewall_tex") != compound.sidewall_texture:
			return false
	return found


func _check(ok: bool, cond: bool, label: String) -> bool:
	print(("  ok   " if cond else "  FAIL ") + label)
	return ok and cond
