class_name CockpitRig
extends Node3D
## 駕駛艙視角用的方向盤：把車模裡的方向盤（含螢幕、按鈕、燈）接到同一個樞紐，
## 跟著轉向繞轉向柱旋轉，並依方向盤的位置算出車手眼睛的位置。
##
## 四台車的方向盤都是獨立網格，但有些零件跟車身共用材質，所以先用材質名稱找出
## 方向盤本體的範圍，再把整個落在範圍內的網格一起接過來。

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


## 從 model 切出方向盤，掛到 parent 底下。車模沒有方向盤時回傳 null。
static func build(model: Node3D, parent: Node3D) -> CockpitRig:
	var to_local := parent.global_transform.affine_inverse()
	var meshes: Array[MeshInstance3D] = []
	var boxes: Array[AABB] = []
	var wheel_box := AABB()
	var axis := Vector3.ZERO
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
	if not wheel_box.has_surface():
		return null
	var rig := CockpitRig.new()
	rig.name = "SteeringWheel"
	parent.add_child(rig)
	rig.position = wheel_box.get_center()
	if axis.length() > 0.0:
		rig.column_axis = axis.normalized()
	var zone := wheel_box.grow(BOX_MARGIN)
	for i in meshes.size():
		if zone.encloses(boxes[i]):
			meshes[i].reparent(rig)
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


## 車手眼睛的位置（父節點座標）。
func eye_position() -> Vector3:
	return position + EYE_OFFSET


## steer_angle：前輪轉角（弧度），正值向右。
func set_steer(steer_angle: float) -> void:
	basis = Basis(column_axis, -steer_angle * STEERING_RATIO)
