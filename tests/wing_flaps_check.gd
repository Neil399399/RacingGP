extends Check
## 會動的翼片：每台車的前後翼片都切得出來、打開後會放平，精簡車模跟完整車模一致，
## 而且跟著 ActiveAero 動。
## 用法：godot --headless res://tests/wing_flaps_check.tscn

const GARAGE := "res://resources/cars/garage_catalog.tres"
## 打開後翼片至少要動這麼多才看得出來（公尺）；W17 的前翼只有最後一片會動，動得最少
const MIN_TRAVEL := 0.03
## 尾翼片打開後最多比原本高出多少，再高就會突出端板
const MAX_ABOVE := 0.04
## 車身底板的高度，前翼片放平後不能更低
const FLOOR := 0.08


func _run() -> void:
	for def in (load(GARAGE) as GarageCatalog).cars:
		if def.model_path.is_empty():
			print("  --   %s: box body, no wings to check" % def.id)
			continue
		var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as CarController
		car.freeze = true
		add_child(car)
		var loader := car.get_node(^"ExternalModel") as CarModelLoader
		loader.load_model(def.model_path, def.model_yaw_degrees)
		await _check_model(def.id + " full model", car, loader)
		if loader.flaps and not def.rival_path.is_empty():
			var pivots := loader.flaps.pivots
			var turns := loader.flaps.turns
			loader.load_rival(load(def.rival_path) as RivalModel, null)
			await _check_model(def.id + " light model", car, loader)
			var same := loader.flaps != null
			for i in WingFlaps.FLAP_COUNT if same else 0:
				same = same and pivots[i].distance_to(loader.flaps.pivots[i]) < 0.001 and turns[i].distance_to(loader.flaps.turns[i]) < 0.001
			expect(same, "%s: light model flaps hinge like the full one" % def.id)
		car.queue_free()
		await frames()


func _check_model(label: String, car: CarController, loader: CarModelLoader) -> void:
	expect(loader.flaps != null, "%s: has flaps on both wings" % label)
	if loader.flaps == null:
		return
	car.aero.amount = 0.0
	await frames(2)
	var shut := _points(loader)
	car.aero.amount = 1.0
	await frames(2)
	var open := _points(loader)
	for flap: WingFlaps.Flap in [WingFlaps.Flap.FRONT_LEFT, WingFlaps.Flap.FRONT_RIGHT]:
		var drop := 0.0
		var lowest := INF
		for i in shut[flap].size():
			drop = maxf(drop, shut[flap][i].y - open[flap][i].y)
			lowest = minf(lowest, open[flap][i].y)
		var side := "left" if flap == WingFlaps.Flap.FRONT_LEFT else "right"
		expect(drop > MIN_TRAVEL and lowest > FLOOR, "%s: front %s flap drops %.0f mm, still %.0f mm up" % [label, side, drop * 1000.0, lowest * 1000.0])
	var rear := WingFlaps.Flap.REAR
	var lift := 0.0
	var top_shut := 0.0
	var top_open := 0.0
	for i in shut[rear].size():
		lift = maxf(lift, open[rear][i].y - shut[rear][i].y)
		top_shut = maxf(top_shut, shut[rear][i].y)
		top_open = maxf(top_open, open[rear][i].y)
	expect(lift > MIN_TRAVEL and top_open < top_shut + MAX_ABOVE,
			"%s: rear flap lifts %.0f mm, its top %.0f mm higher" % [label, lift * 1000.0, (top_open - top_shut) * 1000.0])
	car.aero.amount = 0.0
	await frames(2)
	expect(_points(loader) == shut, "%s: closes again" % label)


## 每片翼片現在的頂點，車身座標。
func _points(loader: CarModelLoader) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	for flap: WingFlaps.Flap in WingFlaps.Flap.values():
		var node := loader.flaps.flap_node(flap) as MeshInstance3D
		var points := PackedVector3Array()
		for s in node.mesh.get_surface_count():
			points.append_array(node.transform * (node.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array))
		result.append(points)
	return result
