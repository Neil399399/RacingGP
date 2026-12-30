class_name RemoteCar
extends Node
## 別台電腦上的玩家開的車，掛在那台車底下。這裡不跑物理，只照收到的 CarState 擺位置。
## 封包一秒只來 20 到 30 次，又晚了一點點，所以從最新的一筆往「現在的比賽時間」推算，兩台電腦上看到的前後關係才會一樣；
## 新的一筆和推算的位置有出入時，在零點幾秒內慢慢補過去，不會一跳一跳。

## 最多往前 / 往回推算幾秒；網路斷斷續續時車子停在推算的終點，不會一直飛出去
const MAX_AHEAD := 0.3
const MAX_BACK := 0.1
## 誤差每秒縮小的速率
const CATCH_UP := 10.0
## 差這麼遠（公尺）就是對方把車重置了，直接移過去
const JUMP := 10.0
## 這麼久（秒）沒有消息就把車藏起來
const SILENCE := 2.0

var director: RaceDirector
var _car: CarController
var _state: CarState
var _silent := 0.0
var _offset := Vector3.ZERO
var _turn := Quaternion.IDENTITY


func _ready() -> void:
	_car = get_parent() as CarController


func receive(s: CarState) -> void:
	# 比賽還沒開始時時間都是 0，那時照收到的順序
	if _state and s.time < _state.time:
		return
	_silent = 0.0
	_state = s
	var target := _target()
	var here := _car.global_transform
	_offset = here.origin - target.origin
	_turn = here.basis.get_rotation_quaternion() * target.basis.get_rotation_quaternion().inverse()
	if _offset.length() > JUMP or not _car.visible:
		_offset = Vector3.ZERO
		_turn = Quaternion.IDENTITY
		_car.global_transform = target
		_car.reset_physics_interpolation()
	_car.visible = true
	_car.show_state(s)


## 離開比賽的人：車子從賽道上消失。
func remove() -> void:
	_state = null
	_car.visible = false
	_car.set_silent()


func _physics_process(delta: float) -> void:
	if _state == null:
		return
	_silent += delta
	if _silent > SILENCE:
		remove()
		return
	var left := exp(-CATCH_UP * delta)
	_offset *= left
	_turn = Quaternion.IDENTITY.slerp(_turn, left)
	var target := _target()
	_car.global_transform = Transform3D(Basis(_turn * target.basis.get_rotation_quaternion()), target.origin + _offset)


## 由最新的一筆推算出來，車子現在應該在的位置。
func _target() -> Transform3D:
	var dt := clampf(director.time - _state.time, -MAX_BACK, MAX_AHEAD) if director.running else 0.0
	var angle := _state.spin * dt
	var turned := _state.rotation
	var velocity := _state.velocity
	if angle.length() > 0.0001:
		turned = Quaternion(angle.normalized(), angle.length()) * turned
		velocity = velocity.rotated(angle.normalized(), angle.length() * 0.5)
	return Transform3D(Basis(turned), _state.position + velocity * dt)
