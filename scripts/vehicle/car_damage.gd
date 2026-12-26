class_name CarDamage
extends Node
## 撞車損傷：撞擊越重，靠近撞擊點的零件壞得越多。掛在每台車底下，玩家與 AI 車規則相同。
## 預設關閉，由 Race / RaceDirector 依 RaceSettings.damage 設定 enabled。
## 只影響操控，車子的外觀不變（Neil 決定的）；玩家從輪胎卡的車身示意看哪裡壞了。
## - 前翼左右兩半、尾翼：那一端的下壓力變小（轉不進彎 / 容易甩尾）
## - 四個輪子的懸吊：抓地力變小；前輪撞歪了車子會往一邊偏
## 力道看撞擊前「垂直於接觸面」的接近速度，所以貼著牆磨幾乎不會壞，正面撞才嚴重。
## 沒有進站，所以把車重置（CarController.teleport）就會修好，代價是停下來重新起步。

## 零件剛好壞到 BROKEN_AT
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
## 壞到這個程度就提示玩家
const BROKEN_AT := 0.6

## 全壞時的影響
const FRONT_DOWNFORCE_LOSS := 0.15   ## 前翼每一半
const REAR_DOWNFORCE_LOSS := 0.25
## 尾翼壞了前軸也少一點，不然前後差太多，一轉方向就打轉
const REAR_WING_FRONT_LOSS := 0.1
const WHEEL_GRIP_LOSS := 0.15
const TOE_DEG := 0.5

var enabled := false:
	set(v):
		enabled = v
		# 沒開損傷就不必向物理引擎要接觸點
		_car.max_contacts_reported = 6 if v else 0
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


func _enter_tree() -> void:
	_car = get_parent() as CarController


func _ready() -> void:
	levels.resize(Part.size())


func _physics_process(_delta: float) -> void:
	velocity = _car.linear_velocity
	spin = _car.angular_velocity


## 每個物理步由 CarController._integrate_forces 呼叫。
func read_contacts(state: PhysicsDirectBodyState3D) -> void:
	if not enabled:
		return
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
		_spread(hits, state.transform.affine_inverse() * at, speed)
	_apply(hits)


## 在車身座標的 local 位置以 speed（公尺 / 秒）撞上不會動的東西。
func hit(local: Vector3, speed: float) -> void:
	if not enabled or speed <= MIN_SPEED:
		return
	var hits := PackedFloat32Array()
	hits.resize(Part.size())
	_spread(hits, local, speed)
	_apply(hits)


## 同一次撞擊常有好幾個接觸點，每個零件只算最重的那一點。
func _spread(hits: PackedFloat32Array, local: Vector3, speed: float) -> void:
	for p in Part.size():
		var distance := Vector2(local.x, local.z).distance_to(POSITIONS[p])
		var closeness := clampf(inverse_lerp(REACH, NEAR, distance), 0.0, 1.0)
		hits[p] = maxf(hits[p], (speed - MIN_SPEED) / TOUGHNESS[p] * closeness)


func _apply(hits: PackedFloat32Array) -> void:
	if hits.count(0.0) == hits.size():
		return
	var broken: Array[Part] = []
	for p: Part in Part.values():
		var before := levels[p]
		levels[p] = minf(1.0, before + hits[p])
		if before < BROKEN_AT and levels[p] >= BROKEN_AT:
			broken.append(p)
	_update()
	for p in broken:
		part_broken.emit(p)


## 全部修好。
func repair() -> void:
	levels.fill(0.0)
	_update()


func is_damaged() -> bool:
	return levels.count(0.0) < levels.size()


## AI 過彎要放慢多少：抓地力較差的那一軸決定極限，車速和抓地力的平方根成正比。
func pace() -> float:
	# 中高速彎的抓地力約一半來自下壓力
	var front := lerpf(1.0, front_downforce, 0.5) * (1.0 - WHEEL_GRIP_LOSS * maxf(levels[Part.WHEEL_FL], levels[Part.WHEEL_FR]))
	var rear := lerpf(1.0, rear_downforce, 0.5) * (1.0 - WHEEL_GRIP_LOSS * maxf(levels[Part.WHEEL_RL], levels[Part.WHEEL_RR]))
	return sqrt(minf(front, rear))


func _update() -> void:
	var front_loss := FRONT_DOWNFORCE_LOSS * (levels[Part.WING_FL] + levels[Part.WING_FR]) + REAR_WING_FRONT_LOSS * levels[Part.WING_REAR]
	front_downforce = 1.0 - front_loss
	rear_downforce = 1.0 - REAR_DOWNFORCE_LOSS * levels[Part.WING_REAR]
	for i in 4:
		var level := levels[FIRST_WHEEL + i]
		# 被往內撞歪：左前輪指向右邊、右前輪指向左邊
		var toe := deg_to_rad(TOE_DEG) * level * (1.0 if i == 0 else -1.0) if i < 2 else 0.0
		_car.set_wheel_damage(i, 1.0 - WHEEL_GRIP_LOSS * level, toe)
