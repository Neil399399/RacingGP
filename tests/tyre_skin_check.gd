extends Check
## Checks that every garage car gets the chosen compound's sidewall texture on all
## four tyres: in the race, as an AI driver's light model and on the setup turntable.
## Usage: godot --headless res://tests/tyre_skin_check.tscn

const GARAGE := "res://resources/cars/garage_catalog.tres"
const COMPOUNDS := ["soft", "medium", "hard"]


func _run() -> void:
	for def in (load(GARAGE) as GarageCatalog).cars:
		if def.model_path.is_empty():
			print("  --   %s: box body, no tyres to skin" % def.id)
			continue
		var car_name := def.id
		var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as RigidBody3D
		car.freeze = true
		add_child(car)
		var loader := car.get_node("ExternalModel") as CarModelLoader
		# soft is set before the model loads, the others after
		loader.set_tyre(load("res://resources/tyres/soft.tres"))
		expect(loader.load_model(def.model_path, def.model_yaw_degrees), "%s: model loads" % car_name)
		for id: String in COMPOUNDS:
			var compound := load("res://resources/tyres/%s.tres" % id) as TyreCompound
			expect(compound.sidewall_texture != null, "%s has a sidewall texture" % id)
			loader.set_tyre(compound)
			for slot in CarModel.WHEEL_SLOTS:
				var wheel := loader.get_node_or_null("ModelWheel_%s/Roll/Wheel" % slot) as MeshInstance3D
				expect(wheel != null and _wears(wheel, compound), "%s %s race: %s" % [car_name, slot, id])
		for id: String in (COMPOUNDS if not def.rival_path.is_empty() else []):
			var compound := load("res://resources/tyres/%s.tres" % id) as TyreCompound
			loader.load_rival(load(def.rival_path) as RivalModel, compound)
			for slot in CarModel.WHEEL_SLOTS:
				var wheel := loader.get_node_or_null("ModelWheel_%s/Roll/Wheel" % slot) as MeshInstance3D
				expect(wheel != null and _wears(wheel, compound), "%s %s AI driver: %s" % [car_name, slot, id])
		car.queue_free()

		var table := CarModel.new()
		add_child(table)
		table.set_tyre(load("res://resources/tyres/soft.tres"))
		expect(table.build(load(def.model_path) as PackedScene, def.model_yaw_degrees, false), "%s turntable: model loads" % car_name)
		for id: String in COMPOUNDS:
			var compound := load("res://resources/tyres/%s.tres" % id) as TyreCompound
			table.set_tyre(compound)
			var skins: Array[ShaderMaterial] = []
			for x in table.find_children("*", "MeshInstance3D", true, false):
				var mi := x as MeshInstance3D
				for s in mi.mesh.get_surface_count():
					if CarMaterials.is_tyre(mi.get_active_material(s)):
						skins.append(mi.get_active_material(s) as ShaderMaterial)
			expect(not skins.is_empty() and skins.all(func(m: ShaderMaterial) -> bool: return m != null and m.get_shader_parameter(&"sidewall_tex") == compound.sidewall_texture), "%s turntable: %s" % [car_name, id])
			if id == COMPOUNDS[0] and not skins.is_empty() and skins[0]:
				var wheels: PackedVector4Array = skins[0].get_shader_parameter(&"wheels")
				for i in 4:
					expect(absf(wheels[i].w - 0.355) < 0.02, "%s turntable: tyre %d radius %.3f m" % [car_name, i, wheels[i].w])
		table.queue_free()
		await frames()


func _wears(wheel: MeshInstance3D, compound: TyreCompound) -> bool:
	var found := false
	for s in wheel.mesh.get_surface_count():
		var mat := wheel.get_active_material(s)
		if not CarMaterials.is_tyre(mat):
			continue
		found = true
		var sm := mat as ShaderMaterial
		if sm == null or sm.get_shader_parameter(&"sidewall_tex") != compound.sidewall_texture:
			return false
	return found
