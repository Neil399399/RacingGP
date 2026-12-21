class_name CarModelLoader
extends Node3D
## 把外部車模型（glTF / GLB，例如 Sketchfab 下載的模型）套到賽車上。
##
## - 模型檔不存在時什麼都不做，繼續使用場景裡的方塊車身（所以沒放模型也能跑）。
## - 自動縮放：把模型最長的水平邊縮放到 target_length（真實 F1 約 5.6 m），
##   並把底部對齊地面、前後左右置中。
## - 模型車頭方向不一定是 -Z：用 yaw_offset_degrees 修正（常見值 0 / 90 / 180 / -90）。
## - 如果模型裡找得到四顆輪子（節點名稱含 wheel / tyre / tire 以及 FL、FR、RL、RR
##   或 front/rear + left/right），會把它們搬到 WheelXX/Spin 底下，跟著懸吊、轉向、滾動；
##   找不到就讓模型輪子保持靜止並隱藏方塊輪胎。

@export_file("*.glb", "*.gltf", "*.tscn", "*.scn") var model_path := "res://assets/cars/rb22/scene.gltf"
## 模型縮放後的車長（公尺）
@export var target_length := 5.6
## 模型繞 Y 軸的額外旋轉，用來讓車頭朝向 -Z
@export var yaw_offset_degrees := 0.0
## 縮放 / 置中後再加的位移（微調用）
@export var position_offset := Vector3.ZERO
## 模型最低點的高度（車身原點 y=0 就是輪胎接地面）
@export var ground_clearance := 0.0
@export var hide_proxy_body := true
@export var hide_proxy_wheels := true
## 嘗試把模型輪子接到懸吊節點上
@export var attach_wheels := true

const WHEEL_SLOTS := ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]

var model: Node3D


func _ready() -> void:
	if model_path.is_empty() or not ResourceLoader.exists(model_path):
		return
	var packed := load(model_path) as PackedScene
	if packed == null:
		push_warning("CarModelLoader: 無法載入 %s" % model_path)
		return
	model = packed.instantiate() as Node3D
	if model == null:
		push_warning("CarModelLoader: %s 的根節點不是 Node3D" % model_path)
		return
	add_child(model)
	_fit_model()
	var car := get_parent() as Node3D
	if hide_proxy_body:
		var body := car.get_node_or_null("Body") as Node3D
		if body:
			body.visible = false
	var attached := attach_wheels and _attach_wheels(car)
	if hide_proxy_wheels or attached:
		for slot in WHEEL_SLOTS:
			var mesh := car.get_node_or_null("%s/Spin/Mesh" % slot) as Node3D
			if mesh:
				mesh.visible = false


## 旋轉、縮放、置中，讓模型落在車身座標系裡。
func _fit_model() -> void:
	# 保留模型根節點本身的旋轉（glTF 常帶座標軸轉換），再加上 yaw 修正
	model.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_offset_degrees)), Vector3.ZERO) * Transform3D(model.basis, Vector3.ZERO)
	var aabb := _local_aabb_of(model)
	if aabb.size == Vector3.ZERO:
		return
	var length := maxf(aabb.size.x, aabb.size.z)
	var s := target_length / length if length > 0.0 else 1.0
	model.basis = model.basis.scaled(Vector3.ONE * s)
	aabb = _local_aabb_of(model)
	var center := aabb.get_center()
	model.position = Vector3(-center.x, ground_clearance - aabb.position.y, -center.z) + position_offset


## 依名稱找四顆輪子並搬到懸吊節點下；四顆都找到才動作。
func _attach_wheels(car: Node3D) -> bool:
	var found := {}
	for n in model.find_children("*", "Node3D", true, false):
		var slot := _wheel_slot(String(n.name))
		if slot.is_empty() or found.has(slot):
			continue
		# 同一顆輪子常有多層節點，只取最外層
		var parent_taken := false
		for other in found.values():
			if (other as Node).is_ancestor_of(n):
				parent_taken = true
		if not parent_taken and not _local_aabb_of(n).size.is_zero_approx():
			found[slot] = n
	if found.size() != 4:
		return false
	for slot in WHEEL_SLOTS:
		var wheel := found[slot] as Node3D
		var spin := car.get_node("%s/Spin" % slot) as Node3D
		var box := _local_aabb_of(wheel)
		# 加一個樞紐節點，讓輪子以自己的中心旋轉
		var pivot := Node3D.new()
		pivot.name = "ModelWheel"
		spin.add_child(pivot)
		pivot.global_transform = Transform3D(spin.global_basis, global_transform * box.get_center())
		wheel.reparent(pivot, true)
		# 把樞紐歸位到 Spin 原點，輪子才會跟著懸吊行程上下動
		pivot.position = Vector3.ZERO
	return true


## 以本節點座標計算 n（含子孫）所有網格的合併 AABB。
func _local_aabb_of(n: Node3D) -> AABB:
	var result := AABB()
	var first := true
	var to_local := global_transform.affine_inverse()
	var nodes: Array = [n] + n.find_children("*", "MeshInstance3D", true, false)
	for x in nodes:
		var m := x as MeshInstance3D
		if m == null or m.mesh == null or not m.is_visible_in_tree():
			continue
		var box := (to_local * m.global_transform) * m.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


static func _wheel_slot(raw: String) -> String:
	var s := raw.to_lower()
	if not (s.contains("wheel") or s.contains("tyre") or s.contains("tire")):
		return ""
	if s.contains("steering"):
		return ""
	# 黏在一起的寫法，例如 TireFL、wheel_rr
	var re := RegEx.create_from_string("(wheel|tyre|tire)s?[ ._-]*(fl|fr|rl|rr)(?![a-z])")
	var m := re.search(s)
	if m:
		var code := m.get_string(2).to_upper()
		return "Wheel%s%s" % [code[0], code[1]]
	var front := s.contains("front") or _has_token(s, ["fl", "fr", "f"])
	var rear := s.contains("rear") or s.contains("back") or _has_token(s, ["rl", "rr", "bl", "br", "r", "b"])
	var left := s.contains("left") or _has_token(s, ["fl", "rl", "bl", "l"])
	var right := s.contains("right") or _has_token(s, ["fr", "rr", "br", "r"])
	# "r" 同時可能代表 rear 或 right，用其他線索判斷
	if _has_token(s, ["fl", "fr"]):
		rear = false
	if _has_token(s, ["rl", "rr", "bl", "br"]):
		front = false
	if front == rear or left == right:
		return ""
	return "Wheel%s%s" % ["F" if front else "R", "L" if left else "R"]


static func _has_token(s: String, tokens: Array) -> bool:
	var parts := s.replace("-", "_").replace(".", "_").replace(" ", "_").split("_", false)
	for p in parts:
		if p in tokens:
			return true
	return false
