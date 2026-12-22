class_name RaceCamera
extends Camera3D
## 三種視角，依序切換：
## - CHASE：追尾，跟隨車頭方向（無位置延遲 → 低延遲手感），FOV 隨速度增加
## - COCKPIT：車手眼睛的位置，看得到 Halo 和跟著轉的方向盤
## - TCAM：架在車頂 airbox 上方的 T-Cam
## 在 _process 讀取物理插值後的車輛 Transform，高刷新率螢幕也平滑。

enum Mode { CHASE, COCKPIT, TCAM }

const MODE_NAMES := {Mode.CHASE: "CHASE", Mode.COCKPIT: "COCKPIT", Mode.TCAM: "T-CAM"}

@export var target: CarController
@export var mode := Mode.CHASE

@export_group("Chase")
@export var chase_distance := 5.6
@export var chase_height := 1.85
@export var chase_look_ahead := 6.0
@export var chase_look_height := 0.9
## 速度越快，攝影機往後拉一點
@export var chase_speed_pullback := 0.5
## 跟隨車頭方向的平滑度（越大越緊）
@export var heading_stiffness := 7.0

@export_group("FOV")
## 垂直 FOV。太廣角時高速下車子和前方的路都會變得很小，所以隨速度只略微增加
@export var base_fov := 62.0
@export var max_fov := 70.0
@export var fov_speed_ref_kmh := 320.0
@export var cockpit_fov := 64.0
@export var tcam_fov := 78.0

var _heading := Vector3.FORWARD
var _fov := 62.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	current = true
	_fov = base_fov
	snap()


func toggle_mode() -> void:
	mode = ((mode + 1) % Mode.size()) as Mode
	snap()


func mode_name() -> String:
	return MODE_NAMES[mode]


## 車載視角（駕駛艙 / T-Cam），固定在車身上。
func is_onboard() -> bool:
	return mode != Mode.CHASE


## 立刻對齊（切換視角 / 重置車輛時用）。
func snap() -> void:
	if target == null:
		return
	var t := target.global_transform
	_heading = _pitched(-t.basis.z)
	_update(0.0, t)


func _process(delta: float) -> void:
	if target == null:
		return
	_update(delta, target.get_global_transform_interpolated())


func _update(delta: float, t: Transform3D) -> void:
	var speed_t := clampf(target.speed_kmh / fov_speed_ref_kmh, 0.0, 1.0)
	match mode:
		Mode.CHASE:
			var car_fwd := _pitched(-t.basis.z)
			var k := 1.0 - exp(-heading_stiffness * delta) if delta > 0.0 else 1.0
			_heading = _heading.slerp(car_fwd, k).normalized()
			var dist := chase_distance + chase_speed_pullback * speed_t
			var pos := t.origin - _heading * dist + Vector3.UP * chase_height
			var look := t.origin + _heading * chase_look_ahead + Vector3.UP * chase_look_height
			global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
			var target_fov := lerpf(base_fov, max_fov, speed_t * speed_t)
			_fov = lerpf(_fov, target_fov, 1.0 - exp(-4.0 * delta)) if delta > 0.0 else target_fov
			fov = _fov
		Mode.COCKPIT:
			_mount_on(^"CockpitMount", t)
			fov = cockpit_fov + 4.0 * speed_t
		Mode.TCAM:
			_mount_on(^"TCamMount", t)
			fov = tcam_fov + 4.0 * speed_t


func _mount_on(path: NodePath, t: Transform3D) -> void:
	global_transform = t * (target.get_node(path) as Node3D).transform


func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 0.0001 else Vector3.FORWARD


## 保留上下坡的俯仰（追尾視角跟著坡度），但限制角度，車子跳動 / 翻滾時不會亂甩。
func _pitched(v: Vector3) -> Vector3:
	var flat := _flat(v)
	var pitch := clampf(asin(clampf(v.normalized().y, -1.0, 1.0)), -0.35, 0.35)
	return (flat * cos(pitch) + Vector3.UP * sin(pitch)).normalized()
