class_name DrivingDevice
extends RefCounted
## 一種駕駛輸入裝置：read() 抓原始輸入，steer() / throttle() / brake() 把它換算成指令。
## 換算只看 raw_* 和參數，所以檢查可以直接填 raw_* 驗結果，不用真的有裝置。
## 要加新裝置：繼承這個類別，再放進 PlayerDriver.devices，車子和其他裝置都不用改。

## 原始轉向超過這個才算有在打方向
var steer_rest := 0.0
## 原始轉向要動這麼多，才從別的裝置手上接過轉向（一直停在同一個位置不算）
var steer_move := 0.02

var raw_steer := 0.0     ## -1..1
var raw_throttle := 0.0  ## 0..1
var raw_brake := 0.0     ## 0..1
var overtake := false    ## 要用超車模式；鍵盤、手把、方向盤走 InputMap 動作，只有觸控填這裡

var _pedal := 0.0  ## 漸進油門目前踩到哪裡
var _still_at := 0.0


## 從硬體更新 raw_*。
func read() -> void:
	pass


func steer(_previous: float, _delta: float, _speed_kmh: float, _setup: CarSetup, _settings: InputSettings) -> float:
	return raw_steer


## 每個物理步要剛好呼叫一次（漸進油門會記住踩到哪裡）。
func throttle(_delta: float, _settings: InputSettings) -> float:
	return raw_throttle


func brake() -> float:
	return raw_brake


func let_go() -> void:
	_pedal = 0.0


## 記住目前的位置，之後要再動過才算在轉向。
func hold_still() -> void:
	_still_at = raw_steer


## 有沒有開始轉向。回到中間後，下一次離開中間就算。
func started_steering() -> bool:
	if absf(raw_steer) <= steer_rest:
		hold_still()
		return false
	return absf(raw_steer - _still_at) >= steer_move


## 只有 0 / 1 的油門：漸進踩到底（像真人踩踏板），放開時很快收油，
## 避免低檔一按就全扭力把後輪踩到打滑。
func _ramp_throttle(delta: float, settings: InputSettings) -> float:
	var rate := settings.keyboard_throttle_release_rate
	if raw_throttle > _pedal:
		rate = 1.0 / maxf(settings.keyboard_throttle_ramp_time, 0.001)
	_pedal = move_toward(_pedal, raw_throttle, rate * delta)
	return _pedal


## 反應曲線：中心區更細膩。
static func _curve(raw: float, settings: InputSettings) -> float:
	return signf(raw) * pow(absf(raw), settings.steer_linearity)


## 正在回正或換邊（目標比現在小，或在另一側）。
static func _is_returning(previous: float, target: float) -> bool:
	return absf(target) < absf(previous) or signf(target) != signf(previous)
