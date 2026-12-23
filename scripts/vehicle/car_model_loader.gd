class_name CarModelLoader
extends CarModel
## 賽車場景裡的車模：把 CarModel 接到車上。
##
## - 模型檔不存在時繼續使用場景裡的方塊車身（所以沒放模型也能跑），有模型時把方塊藏起來。
## - 有方向盤的車模會把 CockpitMount 移到車手眼睛的位置。
## - 轉向、滾動、懸吊由 CarController 每幀告訴它（CarModel.set_steer / set_wheel）。

## 預設模型（race 沒指定車款時使用）
@export_file("*.glb", "*.gltf", "*.tscn", "*.scn") var model_path := "res://assets/cars/2026_redbull_rb22/scene.gltf"
## 預設模型繞 Y 軸的額外旋轉，用來讓車頭朝向 -Z
@export var yaw_offset_degrees := 180.0

var _car: Node3D
var _default_eye := Vector3.ZERO   ## 方塊車身的眼睛位置
var _requested := false


func _ready() -> void:
	_car = get_parent() as Node3D
	var mount := _cockpit_mount()
	if mount:
		_default_eye = mount.position
	# 等 race 有機會指定車款；沒人指定就載入預設模型
	_load_default.call_deferred()


func _load_default() -> void:
	if not _requested:
		load_model(model_path, yaw_offset_degrees)


## 換成指定的模型。path 為空或檔案不存在時改回方塊車身。
func load_model(path: String, yaw_degrees := 0.0) -> bool:
	_requested = true
	var packed: PackedScene = null
	if not path.is_empty():
		if ResourceLoader.exists(path):
			packed = load(path) as PackedScene
		if packed == null:
			push_warning("CarModelLoader: 無法載入模型 %s，使用方塊車身" % path)
	var ok := build(packed, yaw_degrees)
	_set_eye(transform * cockpit.eye_position() if cockpit else _default_eye)
	_set_proxy_visible(not ok)
	return ok


## 對手車：掛上精簡車模，見 CarModel.build_rival。
func load_rival(rival: RivalModel, compound: TyreCompound) -> void:
	_requested = true
	build_rival(rival, compound)
	_set_eye(_default_eye)
	_set_proxy_visible(false)


func _cockpit_mount() -> Node3D:
	return _car.get_node_or_null(^"CockpitMount") as Node3D if _car else null


func _set_eye(p: Vector3) -> void:
	var mount := _cockpit_mount()
	if mount:
		mount.position = p


func _set_proxy_visible(v: bool) -> void:
	if _car == null:
		return
	var body := _car.get_node_or_null("Body") as Node3D
	if body:
		body.visible = v
	for slot in WHEEL_SLOTS:
		var mesh := _car.get_node_or_null("%s/Spin/Mesh" % slot) as Node3D
		if mesh:
			mesh.visible = v
