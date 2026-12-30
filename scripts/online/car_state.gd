class_name CarState
extends RefCounted
## 一台車某一刻的樣子，壓成約 50 個位元組在網路上傳。
## 只有位置和看得到、聽得到的東西；抓地力、胎溫這些只有開那台車的電腦需要知道。

const SIZE := 51
## 懸吊壓縮量用一個位元組存，最大表示到這麼多公尺
const MAX_COMPRESSION := 0.5

var time := 0.0            ## 送出的人的比賽時間（秒）
var position := Vector3.ZERO
var rotation := Quaternion.IDENTITY
var velocity := Vector3.ZERO
var spin := Vector3.ZERO   ## 角速度（弧度 / 秒）
var forward_speed := 0.0
var steer_angle := 0.0
var rpm := 0.0
var throttle := 0.0
var brake := 0.0
var gear := 1
var flaps := 0.0           ## 直線模式翼片打開多少
var compression := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var smoke := 0             ## 哪幾個輪胎煙特效開著（位元）


func pack() -> PackedByteArray:
	var b := StreamPeerBuffer.new()
	b.put_float(time)
	for v in [position.x, position.y, position.z]:
		b.put_float(v)
	for v in [rotation.x, rotation.y, rotation.z, rotation.w]:
		b.put_16(int(roundf(v * 32767.0)))
	for v in [velocity.x, velocity.y, velocity.z, spin.x, spin.y, spin.z, forward_speed, steer_angle]:
		b.put_half(v)
	b.put_u16(clampi(int(rpm), 0, 65535))
	for v in [throttle, brake, flaps]:
		b.put_u8(_to_byte(v))
	b.put_8(gear)
	for c in compression:
		b.put_u8(_to_byte(c / MAX_COMPRESSION))
	b.put_u8(smoke)
	return b.data_array


## 長度不對或有無效數字時回傳 null。
static func unpack(data: PackedByteArray) -> CarState:
	if data.size() != SIZE:
		return null
	var b := StreamPeerBuffer.new()
	b.data_array = data
	var s := CarState.new()
	s.time = b.get_float()
	s.position = Vector3(b.get_float(), b.get_float(), b.get_float())
	var q := Quaternion(b.get_16() / 32767.0, b.get_16() / 32767.0, b.get_16() / 32767.0, b.get_16() / 32767.0)
	s.velocity = Vector3(b.get_half(), b.get_half(), b.get_half())
	s.spin = Vector3(b.get_half(), b.get_half(), b.get_half())
	s.forward_speed = b.get_half()
	s.steer_angle = b.get_half()
	if q.length_squared() < 0.5 or not (is_finite(s.time) and s.position.is_finite() and s.velocity.is_finite() and s.spin.is_finite()
			and is_finite(s.forward_speed) and is_finite(s.steer_angle)):
		return null
	s.rotation = q.normalized()
	s.rpm = b.get_u16()
	s.throttle = b.get_u8() / 255.0
	s.brake = b.get_u8() / 255.0
	s.flaps = b.get_u8() / 255.0
	s.gear = b.get_8()
	for i in 4:
		s.compression[i] = b.get_u8() / 255.0 * MAX_COMPRESSION
	s.smoke = b.get_u8()
	return s


static func _to_byte(v: float) -> int:
	return clampi(int(roundf(v * 255.0)), 0, 255)
