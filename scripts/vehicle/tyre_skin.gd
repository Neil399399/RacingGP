class_name TyreSkin
extends RefCounted
## 把輪胎配方（TyreCompound）的胎壁貼圖套到車模的輪胎上。
## 由 CarModel 使用；哪些材質算輪胎見 CarMaterials。
## 貼圖怎麼對到輪胎上，見 resources/shaders/tyre_sidewall.gdshader。

const SHADER_PATH := "res://resources/shaders/tyre_sidewall.gdshader"


## 以車模原本的輪胎材質為底建立新材質。
## to_car：網格座標 → 車身座標；wheels：每顆輪胎的 (中心 xyz, 半徑)，1 到 4 個；
## axles：對應的輪軸方向（見 fit_axle）。
static func make_material(base: Material, to_car: Transform3D, wheels: Array[Vector4], axles: Array[Vector3]) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.resource_name = base.resource_name
	m.shader = load(SHADER_PATH)
	var std := base as BaseMaterial3D
	if std:
		m.set_shader_parameter(&"base_albedo", std.albedo_texture)
		m.set_shader_parameter(&"base_color", std.albedo_color)
		m.set_shader_parameter(&"base_roughness", std.roughness)
		if std.normal_enabled:
			m.set_shader_parameter(&"base_normal", std.normal_texture)
	m.set_shader_parameter(&"to_car", Projection(to_car))
	var padded := PackedVector4Array()
	var padded_axles := PackedVector3Array()
	for i in 4:
		padded.append(wheels[mini(i, wheels.size() - 1)])
		padded_axles.append(axles[mini(i, axles.size() - 1)])
	m.set_shader_parameter(&"wheels", padded)
	m.set_shader_parameter(&"axles", padded_axles)
	return m


## 網格改以 center（車身座標）為原點時用的材質副本。
static func recentered(mat: ShaderMaterial, center: Vector3) -> ShaderMaterial:
	var m := mat.duplicate() as ShaderMaterial
	m.set_shader_parameter(&"to_car", Projection(Transform3D(Basis.IDENTITY, center)))
	return m


static func set_compound(materials: Array[ShaderMaterial], compound: TyreCompound) -> void:
	if compound == null or compound.sidewall_texture == null:
		return
	for m in materials:
		m.set_shader_parameter(&"sidewall_tex", compound.sidewall_texture)


## 把表面攤成三角形頂點（每三個一個三角形）。
static func triangle_vertices(arrays: Array) -> PackedVector3Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_INDEX] == null or (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		return verts
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var out := PackedVector3Array()
	out.resize(indices.size())
	for i in indices.size():
		out[i] = verts[indices[i]]
	return out


## 輪胎的外框 → (中心, 半徑)。
static func wheel_from_box(box: AABB) -> Vector4:
	var c := box.get_center()
	return Vector4(c.x, c.y, c.z, maxf(box.size.y, box.size.z) * 0.5)


## 從輪胎的三角形（每三個頂點一個）求輪軸方向，單位向量、朝 +X 那一側。
## 車模的前輪帶外傾角（約 2-3°），輪軸不是水平的；繞 X 軸滾動會讓輪子左右擺。
## 輪胎是旋轉體，表面沿輪軸的分布最窄，所以取面積加權共變異數最小的方向。
static func fit_axle(tris: PackedVector3Array) -> Vector3:
	var area := 0.0
	var mean := Vector3.ZERO
	for t in range(0, tris.size() - 2, 3):
		var w := (tris[t + 1] - tris[t]).cross(tris[t + 2] - tris[t]).length()
		area += w
		mean += (tris[t] + tris[t + 1] + tris[t + 2]) / 3.0 * w
	if area <= 0.0:
		return Vector3.RIGHT
	mean /= area
	var cx := Vector3.ZERO
	var cy := Vector3.ZERO
	var cz := Vector3.ZERO
	for t in range(0, tris.size() - 2, 3):
		var w := (tris[t + 1] - tris[t]).cross(tris[t + 2] - tris[t]).length() / area
		var d := (tris[t] + tris[t + 1] + tris[t + 2]) / 3.0 - mean
		cx += d * d.x * w
		cy += d * d.y * w
		cz += d * d.z * w
	# 對「跡數 − 共變異數」做冪次迭代，收斂到共變異數最小的方向
	var trace := cx.x + cy.y + cz.z
	var axle := Vector3.RIGHT
	for i in 60:
		axle = (axle * trace - Vector3(cx.dot(axle), cy.dot(axle), cz.dot(axle))).normalized()
	return axle


## 幫整台車模（輪子還沒切開）換上輪胎材質。root 的座標系就是車身座標。
## 回傳 {materials: Array[ShaderMaterial], axles: 輪子 slot -> 輪軸方向}。
static func apply_to_model(root: Node3D, model: Node3D) -> Dictionary:
	var surfaces: Array[Dictionary] = []   # {mi, surface, xf}
	var boxes := {}   # 輪子 slot -> AABB
	var tris := {}   # 輪子 slot -> 三角形頂點
	var to_root := root.global_transform.affine_inverse()
	for x in model.find_children("*", "MeshInstance3D", true, false):
		var mi := x as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := to_root * mi.global_transform
		for s in mi.mesh.get_surface_count():
			if not CarMaterials.is_tyre(mi.get_active_material(s)):
				continue
			surfaces.append({"mi": mi, "surface": s, "xf": xf})
			for v in triangle_vertices(mi.mesh.surface_get_arrays(s)):
				var p := xf * v
				var key := CarModel.slot_at(p)
				boxes[key] = (boxes[key] as AABB).expand(p) if boxes.has(key) else AABB(p, Vector3.ZERO)
				if not tris.has(key):
					tris[key] = []
				(tris[key] as Array).append(p)
	var result: Array[ShaderMaterial] = []
	var axles := {}
	if boxes.is_empty():
		return {"materials": result, "axles": axles}
	var wheels: Array[Vector4] = []
	var directions: Array[Vector3] = []
	for key: String in boxes:
		axles[key] = fit_axle(PackedVector3Array(tris[key]))
		wheels.append(wheel_from_box(boxes[key]))
		directions.append(axles[key])
	for s in surfaces:
		var mi := s.mi as MeshInstance3D
		var m := make_material(mi.get_active_material(s.surface), s.xf, wheels, directions)
		mi.set_surface_override_material(s.surface, m)
		result.append(m)
	return {"materials": result, "axles": axles}
