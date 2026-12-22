class_name TyreSkin
extends RefCounted
## 把輪胎配方（TyreCompound）的胎壁貼圖套到車模的輪胎上。
## 比賽中的車（CarModelLoader）與賽前設定的展示台（CarPreview）共用。
## 貼圖怎麼對到輪胎上，見 resources/shaders/tyre_sidewall.gdshader。

const SHADER_PATH := "res://resources/shaders/tyre_sidewall.gdshader"
## 材質名稱含這些字（不分大小寫）就是輪胎；輪圈、碟盤不算
const TYRE_KEYWORDS: PackedStringArray = ["sidewall", "tread", "tyre", "tire"]


static func is_tyre_material(mat: Material) -> bool:
	if mat == null:
		return false
	var n := mat.resource_name.to_lower()
	for k in TYRE_KEYWORDS:
		if n.contains(k):
			return true
	return false


## 以車模原本的輪胎材質為底建立新材質。
## to_car：網格座標 → 車身座標；wheels：每顆輪胎的 (中心 xyz, 半徑)，1 或 4 個。
static func make_material(base: Material, to_car: Transform3D, wheels: Array[Vector4]) -> ShaderMaterial:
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
	for i in 4:
		padded.append(wheels[mini(i, wheels.size() - 1)])
	m.set_shader_parameter(&"wheels", padded)
	return m


static func set_compound(materials: Array[ShaderMaterial], compound: TyreCompound) -> void:
	if compound == null or compound.sidewall_texture == null:
		return
	for m in materials:
		m.set_shader_parameter(&"sidewall_tex", compound.sidewall_texture)


## 輪胎的外框 → (中心, 半徑)。
static func wheel_from_box(box: AABB) -> Vector4:
	var c := box.get_center()
	return Vector4(c.x, c.y, c.z, maxf(box.size.y, box.size.z) * 0.5)


## 幫整台車模（輪子還沒切開）換上輪胎材質，回傳建立的材質。root 的座標系就是車身座標。
static func apply_to_model(root: Node3D, model: Node3D) -> Array[ShaderMaterial]:
	var surfaces: Array[Dictionary] = []   # {mi, surface, xf}
	var boxes := {}   # 前後左右 -> AABB
	var to_root := root.global_transform.affine_inverse()
	for x in model.find_children("*", "MeshInstance3D", true, false):
		var mi := x as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := to_root * mi.global_transform
		for s in mi.mesh.get_surface_count():
			if not is_tyre_material(mi.get_active_material(s)):
				continue
			surfaces.append({"mi": mi, "surface": s, "xf": xf})
			for v in mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
				var p := xf * v
				var key := Vector2i(int(signf(p.x)), int(signf(p.z)))
				boxes[key] = (boxes[key] as AABB).expand(p) if boxes.has(key) else AABB(p, Vector3.ZERO)
	var result: Array[ShaderMaterial] = []
	if boxes.is_empty():
		return result
	var wheels: Array[Vector4] = []
	for key in boxes:
		wheels.append(wheel_from_box(boxes[key]))
	for s in surfaces:
		var mi := s.mi as MeshInstance3D
		var m := make_material(mi.get_active_material(s.surface), s.xf, wheels)
		mi.set_surface_override_material(s.surface, m)
		result.append(m)
	return result
