class_name ActiveAero
extends Node
## 主動空力：前後翼片在「直線模式」打開（阻力、下壓力都變小），其他時候是「彎道模式」。
## 掛在每台車底下，由 Race / RaceDirector 呼叫 setup(track) 啟用；沒有啟用時翼片一直關著。
## - 只有在賽道指定的直線區段（TrackDefinition.straight_zones）才打得開，每台車、每圈都能用
## - 煞車、收油或離開區段就自動關上
## - auto = true 時進區段自動打開；false 時由車手按鍵，提早一點按也算
## 翼片對車子的影響在 CarController，倍率在 CarSetup。

## 翼片從全關到全開的時間（秒）；規則上限是 0.4 秒
const TRAVEL_TIME := 0.35
## 煞車踩超過這個、或油門低於這個就關上
const CLOSE_BRAKE := 0.05
const CLOSE_THROTTLE := 0.2
## 自動模式要油門踩到這個程度、車速夠快才打開，免得跟車時一直開開關關
const AUTO_THROTTLE := 0.6
const AUTO_KMH := 100.0
## 還沒進區段就按下時，記住這麼久（秒）
const EARLY_PRESS := 1.0

var auto := true
## 翼片打開的程度：0 = 彎道模式，1 = 直線模式
var amount := 0.0
var is_open := false
## 目前的位置可不可以打開
var in_zone := false

var _car: CarController
var _guard: BoundsGuard
var _track: Track
var _early := 0.0


func _ready() -> void:
	_car = get_parent() as CarController
	_guard = _car.get_node_or_null(^"BoundsGuard") as BoundsGuard


func setup(track: Track) -> void:
	_track = track


## 車手按下直線模式鍵：開著就關上，關著就打開（還沒到區段就先記著）。
func press() -> void:
	if is_open:
		is_open = false
	else:
		_early = EARLY_PRESS


func _physics_process(delta: float) -> void:
	if _track == null or _car.freeze:
		return
	in_zone = _track.def != null and _track.def.in_straight_zone(_guard.progress)
	var command := _car.command
	_early = maxf(0.0, _early - delta)
	if not in_zone or command.brake > CLOSE_BRAKE or command.throttle < CLOSE_THROTTLE or _car.gear < 1:
		is_open = false
	elif _early > 0.0 or (auto and command.throttle >= AUTO_THROTTLE and _car.speed_kmh > AUTO_KMH):
		is_open = true
		_early = 0.0
	amount = move_toward(amount, 1.0 if is_open else 0.0, delta / TRAVEL_TIME)
