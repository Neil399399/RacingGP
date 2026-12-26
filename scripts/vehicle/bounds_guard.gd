class_name BoundsGuard
extends Node
## 最後一道防線：實體護牆萬一沒擋住（極速撞擊、翻車、從牆頂飛過去），把車留在賽道內。
## 掛在每台車底下（玩家與 AI 車都一樣），由 Race 呼叫 setup(track) 啟用。
## - 車身中心越過護牆：移回牆內側，去掉往外的速度，感覺就像撞到牆
## - 車頭或車尾的角插進牆裡太深（斜著撞牆又打轉時，物理引擎來不及推回來）：移到剛好碰到牆
## - 掉到地面以下、從高架掉下去、位置變成無效值：放回最後所在路段的賽道中央

## reset = true：整台車被放回賽道中央；false：只是被擋在牆邊
signal contained(reset: bool)

## 移回牆內側後，車身中心離牆多遠（公尺，約半個車寬）
const MARGIN := 1.2
## 飛得比碰撞牆還高時，改在車身中心離牆這麼遠就擋下（約半個車長），車頭才不會越過牆頂
const FLYING_MARGIN := 3.0
## 車身中心（車身本地座標；車的原點在車底，側翻時會貼在牆上）
const BODY_CENTER := Vector3(0.0, 0.4, 0.0)
## 車身外框的半寬與半長、四角的高度（車身本地座標，從 BODY_CENTER 算起）；車角插進牆裡超過 CORNER_DEPTH 公尺就推回來
const BODY_HALF := Vector2(1.0, 2.8)
const CORNER_HEIGHT := 0.3
const CORNER_DEPTH := 0.2
## 車身傾斜超過這個程度（車頂方向的 y）時，四角的平面位置沒有意義
const UPRIGHT := 0.8
## 低於地面 / 高架路面多少公尺算掉下去
const FALL_DEPTH := 1.0
const BRIDGE_FALL := 3.0
## 兩個物理步之間移動超過這個距離 = 被傳送，重新找所在路段
const JUMP := 10.0
const WINDOW := 15.0

var track: Track
var _car: CarController
var _env: TrackEnvironment
## 車子在賽道上的位置（公尺），-1 = 還不知道；同一台車的其他元件也用這個
var progress := -1.0
var _last := Vector3.INF


func _ready() -> void:
	_car = get_parent() as CarController


func setup(p_track: Track) -> void:
	track = p_track
	_env = track.environment
	progress = -1.0


func _physics_process(_delta: float) -> void:
	if track == null or _car == null or _car.freeze:
		return
	var p := _car.global_transform * BODY_CENTER
	if not p.is_finite() or not _car.linear_velocity.is_finite():
		_reset()
		return
	if _last.is_finite() and _last.distance_squared_to(p) > JUMP * JUMP:
		progress = -1.0
	_last = p
	progress = track.geometry.progress_near(p, progress, WINDOW)
	var center := track.geometry.transform_at_progress(progress).origin
	var flat := Vector2(p.x, p.z)
	var bridge := track.bounds.on_bridge(progress)
	var ground := center.y if bridge else _env.ground_height(flat)
	if p.y < ground - (BRIDGE_FALL if bridge else FALL_DEPTH) and (bridge or not has_ground_below(_car, p)):
		_reset()
		return
	var flying := p.y - ground > _env.collision_height(progress) - 1.5
	var limit := -FLYING_MARGIN if flying else 0.0
	# 大多數時候離中心線很近，不必查鄰近路段
	var to_wall := track.bounds.wall_offset_at(progress) - flat.distance_to(Vector2(center.x, center.z))
	if to_wall > maxf(BODY_HALF.length(), -limit) + 0.5:
		return
	var over := track.bounds.overshoot(flat, progress)
	if over > limit:
		_push_back(flat, over + (FLYING_MARGIN if flying else MARGIN))
		return
	var depth := corner_depth(_car, track.bounds, progress)
	if depth > CORNER_DEPTH:
		_car.global_position += _inward(flat) * depth


## 車身四角插進牆裡最深多少公尺（<= 0 = 沒有碰到）。
static func corner_depth(car: CarController, bounds: TrackBounds, at: float) -> float:
	var xf := car.global_transform
	if xf.basis.y.y < UPRIGHT:
		return 0.0
	var depth := -INF
	for x: float in [-BODY_HALF.x, BODY_HALF.x]:
		for z: float in [-BODY_HALF.y, BODY_HALF.y]:
			var c := xf * (BODY_CENTER + Vector3(x, CORNER_HEIGHT, z))
			depth = maxf(depth, bounds.overshoot(Vector2(c.x, c.z), at))
	return depth


func _inward(flat: Vector2) -> Vector3:
	var dir := track.bounds.inward(flat, progress)
	return Vector3(dir.x, 0.0, dir.y)


## 腳下還有沒有地面。ground_height() 是雙線性內插，和碰撞地形的三角面在陡坡上可差到 1 m，
## 所以只拿它當初步判斷，真的掉到地形下面要以射線為準。
static func has_ground_below(car: CarController, from: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 100.0, 0xFFFFFFFF, [car.get_rid()])
	return not car.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


## 往賽道內移動 distance 公尺，並去掉往外的速度。
func _push_back(flat: Vector2, distance: float) -> void:
	var inward := _inward(flat)
	_car.global_position += inward * distance
	_last = Vector3.INF
	var out := _car.linear_velocity.dot(inward)
	if out < 0.0:
		_car.damage.hit(_car.global_transform.affine_inverse() * (_car.global_position - inward * BODY_HALF.y), -out)
		_car.linear_velocity -= inward * out
	contained.emit(false)


func _reset() -> void:
	_car.teleport(track.geometry.transform_at_progress(maxf(progress, 0.0), 0.0, 0.4))
	_last = Vector3.INF
	contained.emit(true)
