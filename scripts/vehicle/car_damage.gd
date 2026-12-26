class_name CarDamage
extends Node
## 撞車損傷：撞擊越重，靠近撞擊點的零件壞得越多。掛在每台車底下，玩家與 AI 車規則相同。
## 預設關閉，由 Race / RaceDirector 依 RaceSettings.damage 設定 mode。
## - 前翼左右兩半、尾翼：壞了會歪，壞到 LOST_AT 就脫落；那一端的下壓力變小（轉不進彎 / 容易甩尾）
## - 四個輪子的懸吊：輪子歪掉、抓地力變小；前輪歪了車子會往一邊偏
## - 車身在撞擊點留下刮痕
## 力道看撞擊前「垂直於接觸面」的接近速度，所以貼著牆磨幾乎不會壞，正面撞才嚴重。
## 沒有進站，所以把車重置（CarController.teleport）就會修好，代價是停下來重新起步。

## 零件剛好壞到會脫落（翼片）或嚴重歪掉（懸吊）
signal part_broken(part: Part)

enum Part { WING_FL, WING_FR, WING_REAR, WHEEL_FL, WHEEL_FR, WHEEL_RL, WHEEL_RR }

const PART_NAMES: Array[String] = [
	"FRONT WING BROKEN", "FRONT WING BROKEN", "REAR WING BROKEN",
	"SUSPENSION BROKEN", "SUSPENSION BROKEN", "SUSPENSION BROKEN", "SUSPENSION BROKEN",
]
const WINGS := [Part.WING_FL, Part.WING_FR, Part.WING_REAR]
const FIRST_WHEEL := Part.WHEEL_FL
## 零件的位置（車身座標，車頭朝 -Z）
const POSITIONS: Array[Vector2] = [
	Vector2(-0.6, -2.5), Vector2(0.6, -2.5), Vector2(0.0, 2.6),
	Vector2(-0.8, -1.55), Vector2(0.8, -1.55), Vector2(-0.8, 1.95), Vector2(0.8, 1.95),
]
## 多大的接近速度（公尺 / 秒，超過 MIN_SPEED 的部分）會讓零件全壞：翼片脆弱，懸吊較耐撞
const TOUGHNESS: Array[float] = [14.0, 14.0, 12.0, 28.0, 28.0, 28.0, 28.0]
## 接近速度低於這個（公尺 / 秒）不會壞
const MIN_SPEED := 3.0
## 兩台車互撞時速度變化由兩台分攤
const CAR_SHARE := 0.5
## 離撞擊點這麼近（公尺）受全部的力，再遠就遞減，到 REACH 為零
const NEAR := 0.5
const REACH := 1.7
## 接觸面法線的垂直分量高於這個就是地面
const GROUND_NORMAL_Y := 0.7
const LOST_AT := 0.6

## 全壞時的影響
const FRONT_DOWNFORCE_LOSS := 0.15   ## 前翼每一半
const REAR_DOWNFORCE_LOSS := 0.25
## 尾翼壞了前軸也少一點，不然前後差太多，一轉方向就打轉
const REAR_WING_FRONT_LOSS := 0.1
const WHEEL_GRIP_LOSS := 0.15
const TOE_DEG := 0.5
const CAMBER_DEG := 9.0

## 刮痕數量上限（和 car_marks.gdshader 一致），滿了就蓋掉最舊的
const MAX_MARKS := 8
## 掉下來的零件留在場上幾秒
const DEBRIS_TIME := 10.0

var mode: int = RaceSettings.Damage.OFF:
	set(v):
		mode = v
		# 沒開損傷就不必向物理引擎要接觸點
		_car.max_contacts_reported = 0 if v == RaceSettings.Damage.OFF else 6
		repair()
## 每個零件壞了多少，0~1
var levels := PackedFloat32Array()
## 前後軸剩下的下壓力比例
var front_downforce := 1.0
var rear_downforce := 1.0
## 這一步物理計算之前的速度；撞擊後的速度已經被牆擋掉了
var velocity := Vector3.ZERO
var spin := Vector3.ZERO

var _car: CarController
var _model: CarModel
var _shards: GPUParticles3D
var _marks := PackedVector4Array()
var _next_mark := 0


func _enter_tree() -> void:
	_car = get_parent() as CarController


func _ready() -> void:
	_model = _car.get_node_or_null(^"ExternalModel") as CarModel
	_shards = _car.get_node_or_null(^"Shards") as GPUParticles3D
	levels.resize(Part.size())
	_marks.resize(MAX_MARKS)


func _physics_process(_delta: float) -> void:
	velocity = _car.linear_velocity
	spin = _car.angular_velocity


## 每個物理步由 CarController._integrate_forces 呼叫。
func read_contacts(state: PhysicsDirectBodyState3D) -> void:
	if mode == RaceSettings.Damage.OFF:
		return
	var worst := 0.0
	var where := Vector3.ZERO
	var hits := PackedFloat32Array()
	hits.resize(Part.size())
	for i in state.get_contact_count():
		var normal := state.get_contact_local_normal(i)
		if absf(normal.y) > GROUND_NORMAL_Y:
			continue
		var at := state.get_contact_local_position(i)
		var closing := velocity + spin.cross(at - state.transform.origin)
		var share := 1.0
		var other := state.get_contact_collider_object(i) as CarController
		if other:
			closing -= other.damage.velocity + other.damage.spin.cross(at - other.global_position)
			share = CAR_SHARE
		var speed := absf(closing.dot(normal)) * share
		if speed <= MIN_SPEED:
			continue
		var local := state.transform.affine_inverse() * at
		_spread(hits, local, speed)
		if speed > worst:
			worst = speed
			where = local
	if worst > 0.0:
		_apply(hits, where, worst)


## 在車身座標的 local 位置以 speed（公尺 / 秒）撞上不會動的東西。
func hit(local: Vector3, speed: float) -> void:
	if mode == RaceSettings.Damage.OFF or speed <= MIN_SPEED:
		return
	var hits := PackedFloat32Array()
	hits.resize(Part.size())
	_spread(hits, local, speed)
	_apply(hits, local, speed)


## 同一次撞擊常有好幾個接觸點，每個零件只算最重的那一點。
func _spread(hits: PackedFloat32Array, local: Vector3, speed: float) -> void:
	for p in Part.size():
		var distance := Vector2(local.x, local.z).distance_to(POSITIONS[p])
		var closeness := clampf(inverse_lerp(REACH, NEAR, distance), 0.0, 1.0)
		hits[p] = maxf(hits[p], (speed - MIN_SPEED) / TOUGHNESS[p] * closeness)


func _apply(hits: PackedFloat32Array, where: Vector3, speed: float) -> void:
	var broken: Array[Part] = []
	for p: Part in Part.values():
		var before := levels[p]
		levels[p] = minf(1.0, before + hits[p])
		if before < LOST_AT and levels[p] >= LOST_AT:
			broken.append(p)
	_marks[_next_mark] = Vector4(where.x, where.y, where.z, clampf(speed / 20.0, 0.25, 1.0))
	_next_mark = (_next_mark + 1) % MAX_MARKS
	if _shards:
		_shards.position = where
		_shards.restart()
	for p in broken:
		if p in WINGS:
			_drop(p)
	_update()
	for p in broken:
		part_broken.emit(p)


## 全部修好。
func repair() -> void:
	levels.fill(0.0)
	_marks.fill(Vector4.ZERO)
	_next_mark = 0
	_update()


func is_damaged() -> bool:
	return levels.count(0.0) < levels.size()


## AI 過彎要放慢多少：抓地力較差的那一軸決定極限，車速和抓地力的平方根成正比。
func pace() -> float:
	if mode != RaceSettings.Damage.FULL:
		return 1.0
	# 中高速彎的抓地力約一半來自下壓力
	var front := lerpf(1.0, front_downforce, 0.5) * (1.0 - WHEEL_GRIP_LOSS * maxf(levels[Part.WHEEL_FL], levels[Part.WHEEL_FR]))
	var rear := lerpf(1.0, rear_downforce, 0.5) * (1.0 - WHEEL_GRIP_LOSS * maxf(levels[Part.WHEEL_RL], levels[Part.WHEEL_RR]))
	return sqrt(minf(front, rear))


func _update() -> void:
	var handling := 1.0 if mode == RaceSettings.Damage.FULL else 0.0
	var front_loss := FRONT_DOWNFORCE_LOSS * (levels[Part.WING_FL] + levels[Part.WING_FR]) + REAR_WING_FRONT_LOSS * levels[Part.WING_REAR]
	front_downforce = 1.0 - front_loss * handling
	rear_downforce = 1.0 - REAR_DOWNFORCE_LOSS * levels[Part.WING_REAR] * handling
	for i in 4:
		var level := levels[FIRST_WHEEL + i]
		# 被往內撞歪：左前輪指向右邊、右前輪指向左邊
		var toe := deg_to_rad(TOE_DEG) * level * (1.0 if i == 0 else -1.0) if i < 2 else 0.0
		_car.set_wheel_damage(i, 1.0 - WHEEL_GRIP_LOSS * level * handling, toe * handling)
	if _model:
		for i in WINGS.size():
			_model.set_wing(CarModel.WING_SLOTS[i], levels[WINGS[i]], levels[WINGS[i]] >= LOST_AT)
		for i in 4:
			_model.set_camber(CarModel.WHEEL_SLOTS[i], deg_to_rad(CAMBER_DEG) * levels[FIRST_WHEEL + i])
		_model.set_marks(_marks if is_damaged() else PackedVector4Array())


## 翼片脫落：同一塊網格變成會翻滾的碎片，只和賽道碰撞，不會絆倒後面的車。
func _drop(part: Part) -> void:
	var wing: MeshInstance3D = _model.wing_mesh(CarModel.WING_SLOTS[WINGS.find(part)]) if _model else null
	if wing == null:
		return
	var box := wing.mesh.get_aabb()
	var body := RigidBody3D.new()
	body.name = "Debris"
	body.mass = 10.0
	body.collision_layer = 0
	body.collision_mask = CarController.LAYER_WORLD
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = box.size.max(Vector3.ONE * 0.05)
	shape.position = box.get_center()
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = wing.mesh
	body.add_child(mesh)
	body.process_mode = Node.PROCESS_MODE_PAUSABLE
	var at := wing.global_transform
	_car.add_sibling(body)
	body.global_transform = at
	body.reset_physics_interpolation()
	body.linear_velocity = _car.linear_velocity * 0.7 + Vector3(randf_range(-2.0, 2.0), randf_range(2.0, 4.0), randf_range(-2.0, 2.0))
	body.angular_velocity = Vector3(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0), randf_range(-6.0, 6.0))
	var life := Timer.new()
	life.one_shot = true
	life.autostart = true
	life.wait_time = DEBRIS_TIME
	life.timeout.connect(body.queue_free)
	body.add_child(life)
