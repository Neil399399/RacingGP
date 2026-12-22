class_name CockpitRig
extends Node3D
## 駕駛艙視角用的方向盤：把車模裡的方向盤（含螢幕、按鈕、燈）接到同一個樞紐，
## 跟著轉向繞轉向柱旋轉，並依方向盤的位置算出車手眼睛的位置。
##
## 先用材質名稱找出方向盤本體的範圍，再把整個落在範圍內的網格一起接過來。
## 有些零件跟車身共用材質、合併在同一個網格裡（例如 R26 的方向盤外殼），這種就
## 把整塊落在範圍內的相連面切出來。

## 材質名稱含這些字（不分大小寫）就是方向盤本體
const WHEEL_KEYWORDS: PackedStringArray = ["steeringwheel", "_sw"]
const LCD_KEYWORD := "lcd"
## 找零件時範圍往外放寬多少公尺（再大會把 SF-26 的擋風片也包進來）
const BOX_MARGIN := 0.015
## 方向盤轉角 / 前輪轉角。前輪最多 28°，對應方向盤約 170°
const STEERING_RATIO := 6.0
## 眼睛相對方向盤中心的位置：上方、後方（公尺）
const EYE_OFFSET := Vector3(0.0, 0.2, 0.42)

## 轉向柱方向（指向車手），以父節點座標表示
var column_axis := Vector3.BACK
## 螢幕的範圍（方向盤未轉動時，本節點座標）；沒有螢幕時大小為零
var screen_box := AABB()
var _screens: Array[MeshInstance3D] = []


## 從 model 切出方向盤，掛到 parent 底下。車模沒有方向盤時回傳 null。
static func build(model: Node3D, parent: Node3D) -> CockpitRig:
	var to_local := parent.global_transform.affine_inverse()
	var meshes: Array[MeshInstance3D] = []
	var boxes: Array[AABB] = []
	var wheel_box := AABB()
	var axis := Vector3.ZERO
	var screens: Array[MeshInstance3D] = []
	var screen_box := AABB()
	for x in model.find_children("*", "MeshInstance3D", true, false):
		var mi := x as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var xf := to_local * mi.global_transform
		var box := xf * mi.get_aabb()
		meshes.append(mi)
		boxes.append(box)
		var mat := mi.get_active_material(0)
		var mat_name := mat.resource_name.to_lower() if mat else ""
		for k in WHEEL_KEYWORDS:
			if mat_name.contains(k):
				wheel_box = wheel_box.merge(box) if wheel_box.has_surface() else box
				break
		if mat_name.contains(LCD_KEYWORD):
			axis += _facing(mi.mesh, xf)
			screen_box = box if screens.is_empty() else screen_box.merge(box)
			screens.append(mi)
	if not wheel_box.has_surface():
		return null
	var rig := CockpitRig.new()
	rig.name = "SteeringWheel"
	parent.add_child(rig)
	rig.position = wheel_box.get_center()
	if axis.length() > 0.0:
		rig.column_axis = axis.normalized()
	rig._screens = screens
	rig.screen_box = AABB(screen_box.position - rig.position, screen_box.size)
	var zone := wheel_box.grow(BOX_MARGIN)
	for i in meshes.size():
		if zone.encloses(boxes[i]):
			meshes[i].reparent(rig)
			if rig._covers_screen(boxes[i]):
				meshes[i].visible = false
		elif zone.intersects(boxes[i]):
			rig._carve(meshes[i], to_local * meshes[i].global_transform, zone)
	return rig


## 網格的平均法線（依面積加權），一律取朝向車手（+Z）的那一面。
static func _facing(mesh: Mesh, xf: Transform3D) -> Vector3:
	var faces := mesh.get_faces()
	var sum := Vector3.ZERO
	for i in range(0, faces.size() - 2, 3):
		var a := xf * faces[i]
		var n := (xf * faces[i + 1] - a).cross(xf * faces[i + 2] - a)
		sum += n if n.z >= 0.0 else -n
	return sum


## 這個零件（父節點座標的範圍）是否整個疊在螢幕上：螢幕本身、貼在螢幕上的固定燈號。
func _covers_screen(box: AABB) -> bool:
	if not has_screen():
		return false
	var area := Rect2(position.x + screen_box.position.x, position.y + screen_box.position.y, screen_box.size.x, screen_box.size.y)
	return area.grow(0.004).encloses(Rect2(box.position.x, box.position.y, box.size.x, box.size.y))


## 這個點是否擋在螢幕前面。
func _blocks_screen(p: Vector3) -> bool:
	var q := p - position - screen_box.position
	return has_screen() and q.x > 0.0 and q.x < screen_box.size.x and q.y > 0.0 and q.y < screen_box.size.y and q.z > screen_box.size.z


## 把 mi 裡整塊落在 zone 內的相連面切出來，改掛到方向盤上；疊在螢幕上的直接拿掉。
func _carve(mi: MeshInstance3D, xf: Transform3D, zone: AABB) -> void:
	var rest := ArrayMesh.new()
	var carved := ArrayMesh.new()
	var changed := false
	for s in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(s)
		var primitive: Mesh.PrimitiveType = (mi.mesh as ArrayMesh).surface_get_primitive_type(s) if mi.mesh is ArrayMesh else Mesh.PRIMITIVE_TRIANGLES
		var mat := mi.get_active_material(s)
		var parts := {}
		if primitive == Mesh.PRIMITIVE_TRIANGLES and arrays[Mesh.ARRAY_INDEX] != null:
			parts = _split_components(arrays, xf, zone)
		if parts.is_empty():
			rest.add_surface_from_arrays(primitive, arrays)
			rest.surface_set_material(rest.get_surface_count() - 1, mat)
			continue
		changed = true
		if not (parts.rest as PackedInt32Array).is_empty():
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			rest.add_surface_from_arrays(primitive, CarModelLoader.subset_arrays(arrays, verts, Basis.IDENTITY, parts.rest))
			rest.surface_set_material(rest.get_surface_count() - 1, mat)
		if not (parts.wheel as PackedInt32Array).is_empty():
			carved.add_surface_from_arrays(primitive, CarModelLoader.subset_arrays(arrays, parts.positions, xf.basis.orthonormalized(), parts.wheel))
			carved.surface_set_material(carved.get_surface_count() - 1, mat)
	if not changed:
		return
	if rest.get_surface_count() > 0:
		mi.mesh = rest
	else:
		mi.visible = false
	if carved.get_surface_count() > 0:
		var part := MeshInstance3D.new()
		part.mesh = carved
		add_child(part)


## 依相連關係分面：整塊都在 zone 內的歸到 wheel（疊在螢幕上的丟掉），其餘歸到 rest。
## 車身上穿過方向盤、擋在螢幕前的面（W17 的轉向柱末端）也丟掉。
## positions 是以方向盤中心為原點的頂點。沒有東西要切時回傳空字典。
func _split_components(arrays: Array, xf: Transform3D, zone: AABB) -> Dictionary:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# 接縫處的頂點會重複，位置相同的視為同一點；範圍外的頂點不用編號
	var ids := PackedInt32Array()
	ids.resize(verts.size())
	ids.fill(-1)
	var welded := {}
	var points := PackedVector3Array()
	var positions := PackedVector3Array()
	positions.resize(verts.size())
	for i in verts.size():
		var p := xf * verts[i]
		positions[i] = p - position
		if zone.has_point(p):
			var key := Vector3i((p * 10000.0).round())
			if not welded.has(key):
				welded[key] = points.size()
				points.append(p)
			ids[i] = welded[key]
	if points.is_empty():
		return {}
	var parent := PackedInt32Array(range(points.size()))
	var outside := PackedByteArray()   # 跟範圍外的面相連的點
	outside.resize(points.size())
	for t in range(0, indices.size() - 2, 3):
		var a := ids[indices[t]]
		var b := ids[indices[t + 1]]
		var c := ids[indices[t + 2]]
		if a >= 0 and b >= 0 and c >= 0:
			var ra := _find(parent, a)
			parent[_find(parent, b)] = ra
			parent[_find(parent, c)] = ra
		else:
			for v: int in [a, b, c]:
				if v >= 0:
					outside[v] = 1
	var rejected := {}
	var boxes := {}
	for i in points.size():
		var r := _find(parent, i)
		if outside[i] == 1:
			rejected[r] = true
		boxes[r] = (boxes[r] as AABB).expand(points[i]) if boxes.has(r) else AABB(points[i], Vector3.ZERO)
	var on_screen := {}
	for r in boxes:
		if _covers_screen(boxes[r]):
			on_screen[r] = true
	var wheel := PackedInt32Array()
	var rest := PackedInt32Array()
	for t in range(0, indices.size() - 2, 3):
		var a := ids[indices[t]]
		var r := _find(parent, a) if a >= 0 else -1
		if r < 0 or rejected.has(r):
			var blocks := false
			for k in 3:
				var id := ids[indices[t + k]]
				blocks = blocks or (id >= 0 and _blocks_screen(points[id]))
			if blocks:
				continue
			rest.append_array(indices.slice(t, t + 3))
		elif not on_screen.has(r):
			wheel.append_array(indices.slice(t, t + 3))
	if rest.size() == indices.size():
		return {}
	return {"wheel": wheel, "rest": rest, "positions": positions}


static func _find(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		i = parent[i]
	return i


func has_screen() -> bool:
	return not _screens.is_empty()


## 用 texture 取代車模螢幕上的固定貼圖。
func show_on_screen(texture: Texture2D) -> void:
	for s in _screens:
		s.visible = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = texture
	var quad := QuadMesh.new()
	quad.size = Vector2(screen_box.size.x, screen_box.size.y)
	quad.material = mat
	var screen := MeshInstance3D.new()
	screen.name = "Screen"
	screen.mesh = quad
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(screen)
	var up := column_axis.cross(Vector3.RIGHT).normalized()
	screen.transform = Transform3D(Basis(up.cross(column_axis), up, column_axis), screen_box.get_center() + column_axis * 0.0005)


## 車手眼睛的位置（父節點座標）。
func eye_position() -> Vector3:
	return position + EYE_OFFSET


## steer_angle：前輪轉角（弧度），正值向右。
func set_steer(steer_angle: float) -> void:
	basis = Basis(column_axis, -steer_angle * STEERING_RATIO)
