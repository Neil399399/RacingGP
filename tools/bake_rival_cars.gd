extends SceneTree
## 從完整車模產生對手車用的精簡車模（assets/cars/rivals/<車款 id>.res，見 RivalModel）。
## 換了車模或新增車款後重新執行：
##   godot --headless -s res://tools/bake_rival_cars.gd
##
## - 貼圖不大於 FLAT_TEXTURE px 的材質（碳纖維、鍍鉻、純色件）改用平均色的頂點色，合併成一個表面
## - 只在駕駛艙視角看得到的零件（CarMaterials.COCKPIT_ONLY）不要
## - 每個表面用 meshoptimizer 減面，並保留更遠距離用的 LOD

const OUT_DIR := "res://assets/cars/rivals"
const FLAT_TEXTURE := 256
## 最近距離使用的面數比例
const KEEP_RATIO := 0.22
## 面數少於這個的表面不減
const KEEP_TRIANGLES := 1500

var _flat: StandardMaterial3D
var _average := {}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	_flat = StandardMaterial3D.new()
	_flat.resource_name = "rival_flat"
	_flat.vertex_color_use_as_albedo = true
	_flat.vertex_color_is_srgb = true
	_flat.roughness = 0.42
	var garage := load("res://resources/cars/garage_catalog.tres") as GarageCatalog
	for def in garage.cars:
		if def.model_path.is_empty() or not ResourceLoader.exists(def.model_path):
			continue
		await _bake(def)
	quit()


func _bake(def: CarDefinition) -> void:
	var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as Node3D
	root.add_child(car)
	await process_frame
	var loader := car.get_node(^"ExternalModel") as CarModelLoader
	loader.load_model(def.model_path, def.model_yaw_degrees)
	loader.set_tyre(load("res://resources/tyres/medium.tres"))
	var out := RivalModel.new()
	var before := 0
	var moving_nodes: Array[Node] = []
	for slot: String in CarModel.WHEEL_SLOTS:
		var pivot := loader.get_node(NodePath("ModelWheel_" + slot)) as Node3D
		moving_nodes.append(pivot)
		var w := _merge([pivot.get_node(^"Roll/Wheel")], pivot.global_transform)
		before += w[1]
		out.wheels.append(w[0])
		var upright := pivot.get_node_or_null(^"Upright")
		if upright:
			var u := _merge([upright], pivot.global_transform)
			before += u[1]
			out.uprights.append(u[0])
		else:
			out.uprights.append(null)
		out.centers.append(loader.wheels[slot].center)
		out.axles.append(loader.wheels[slot].axle)
	if loader.flaps:
		for flap: WingFlaps.Flap in WingFlaps.Flap.values():
			var node := loader.flaps.flap_node(flap)
			var f := _merge([node], node.global_transform)
			before += f[1]
			out.flaps.append(f[0])
		out.flap_pivots = loader.flaps.pivots
		out.flap_turns = loader.flaps.turns
		moving_nodes.append(loader.flaps)
	var body_nodes: Array = []
	for m in loader.find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).is_visible_in_tree() and not moving_nodes.any(func(p: Node) -> bool: return p.is_ancestor_of(m)):
			body_nodes.append(m)
	var b := _merge(body_nodes, loader.global_transform)
	before += b[1]
	out.body = b[0]
	var path := "%s/%s.res" % [OUT_DIR, def.id]
	ResourceSaver.save(out, path, ResourceSaver.FLAG_COMPRESS)
	var after := _triangles(out.body)
	var surfaces := out.body.get_surface_count()
	for m: ArrayMesh in out.wheels + out.uprights + out.flaps:
		if m:
			after += _triangles(m)
			surfaces += m.get_surface_count()
	print("%s: %d -> %d triangles, %d surfaces, %d KB" % [def.id, before, after, surfaces, FileAccess.get_file_as_bytes(path).size() / 1024])
	car.free()


## 把多個網格依材質合併並減面。回傳 [ArrayMesh, 原本的面數]。
func _merge(nodes: Array, frame: Transform3D) -> Array:
	var groups := {}   # 材質 -> SurfaceTool
	var count := 0
	for mi: MeshInstance3D in nodes:
		var xf := frame.affine_inverse() * mi.global_transform
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			var src := mi.mesh.surface_get_arrays(s)
			var tris := TyreSkin.triangle_vertices(src).size() / 3
			count += tris
			if CarMaterials.matches(mat, CarMaterials.COCKPIT_ONLY):
				continue
			var flat := _is_flat(mat)
			var key: Material = _flat if flat else mat
			if not groups.has(key):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[key] = st
			_append(groups[key], src, xf, _average_color(mat) if flat else Color(0, 0, 0, 0), not flat)
	var mesh := ArrayMesh.new()
	for mat: Material in groups:
		var st: SurfaceTool = groups[mat]
		st.index()
		if mat != _flat:
			st.generate_tangents()
		_add_reduced(mesh, st.commit_to_arrays(), mat)
	return [mesh, count]


func _append(st: SurfaceTool, src: Array, xf: Transform3D, color: Color, textured: bool) -> void:
	var verts: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = src[Mesh.ARRAY_TEX_UV] if src[Mesh.ARRAY_TEX_UV] else PackedVector2Array()
	var index: PackedInt32Array = src[Mesh.ARRAY_INDEX] if src[Mesh.ARRAY_INDEX] else PackedInt32Array(range(verts.size()))
	var nb := xf.basis.inverse().transposed()
	var flip := xf.basis.determinant() < 0.0
	for t in range(0, index.size() - 2, 3):
		for k: int in ([0, 2, 1] if flip else [0, 1, 2]):
			var i := index[t + k]
			if textured:
				st.set_uv(uvs[i] if i < uvs.size() else Vector2.ZERO)
			else:
				st.set_color(color)
			st.set_normal((nb * normals[i]).normalized())
			st.add_vertex(xf * verts[i])


## 用 ImporterMesh 產生一串 LOD，挑面數最接近目標的當成最近距離的網格，更粗的留作遠距離 LOD。
func _add_reduced(mesh: ArrayMesh, arrays: Array, mat: Material) -> void:
	var full := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	im.generate_lods(60.0, 25.0, [])
	var target := maxi(int(full * KEEP_RATIO), KEEP_TRIANGLES)
	var lods := {}
	var base_index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for l in im.get_surface_lod_count(0):
		var idx := im.get_surface_lod_indices(0, l)
		if idx.is_empty():
			continue
		if base_index.size() / 3 > target:
			base_index = idx
			lods.clear()
		else:
			lods[im.get_surface_lod_size(0, l)] = idx
	# 只留下用得到的頂點
	var src := im.get_surface_arrays(0)
	src[Mesh.ARRAY_INDEX] = base_index
	var packed := _compact(src, base_index, lods)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, packed[0], [], packed[1])
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)


func _compact(src: Array, base: PackedInt32Array, lods: Dictionary) -> Array:
	var remap := {}
	var used := PackedInt32Array()
	var lists: Array = [base] + lods.values()
	for list: PackedInt32Array in lists:
		for i in list:
			if not remap.has(i):
				remap[i] = used.size()
				used.append(i)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV]:
		if src[a] == null or src[a].is_empty():
			continue
		var data: Variant = src[a].duplicate()
		data.resize(used.size())
		for k in used.size():
			data[k] = src[a][used[k]]
		out[a] = data
	if src[Mesh.ARRAY_TANGENT]:
		var tan := PackedFloat32Array()
		for i in used:
			for k in 4:
				tan.append(src[Mesh.ARRAY_TANGENT][i * 4 + k])
		out[Mesh.ARRAY_TANGENT] = tan
	var map_list := func(list: PackedInt32Array) -> PackedInt32Array:
		var r := PackedInt32Array()
		for i in list:
			r.append(remap[i])
		return r
	out[Mesh.ARRAY_INDEX] = map_list.call(base)
	var out_lods := {}
	for k: float in lods:
		out_lods[k] = map_list.call(lods[k])
	return [out, out_lods]


func _is_flat(mat: Material) -> bool:
	var std := mat as BaseMaterial3D
	if std == null:
		return mat == null
	if std.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	var tex := std.albedo_texture
	return tex == null or maxi(tex.get_width(), tex.get_height()) <= FLAT_TEXTURE or CarMaterials.matches(std, CarMaterials.FINE_PATTERN)


func _average_color(mat: Material) -> Color:
	if _average.has(mat):
		return _average[mat]
	var std := mat as BaseMaterial3D
	var c := Color(0.1, 0.1, 0.1)
	if std:
		c = std.albedo_color
		if std.albedo_texture:
			var img := Image.load_from_file(ProjectSettings.globalize_path(std.albedo_texture.resource_path))
			img.convert(Image.FORMAT_RGBA8)
			img.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
			c *= img.get_pixel(0, 0)
	c.a = 1.0
	_average[mat] = c
	return c


static func _triangles(m: ArrayMesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		n += m.surface_get_array_index_len(s) / 3
	return n
