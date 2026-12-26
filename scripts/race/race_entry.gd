class_name RaceEntry
extends RefCounted
## 一位參賽者（玩家或 AI）的比賽狀態，由 RaceDirector 每個物理步更新。

## 每隔幾公尺記一次通過時間，用來算和別台車的時間差
const MARK := 40.0

var car: CarController
var driver_name := ""
var is_player := false
var career_driver := -1    ## 在生涯賽季裡是第幾位車手；一般比賽是 -1
var car_def: CarDefinition
var tyre: TyreCompound
var ai: AiDriver           ## 玩家為 null（完賽後交給 AI 開回場時才有）

## 在賽道上的位置：進度（公尺）、橫向位置、車速（m/s）
var progress := -1.0
var lateral := 0.0
var speed := 0.0
## 已通過起終點線幾次再減一：發車時在線後面，所以是 -1
var line_count := -1
## 從起終點線起算的總里程（公尺）；發車時是負的
var distance := 0.0

var position := 1
var laps_done := 0
var lap_start := 0.0
var last_lap := INF
var best_lap := INF
var finished := false
var finish_time := INF     ## 通過終點的時間，不含罰時
## 四輪都超出賽道幾次，和因此加罰的秒數（規則在 RaceDirector）
var track_limits := 0
var penalty := 0.0
## 上次超出賽道的比賽時間（秒）
var track_limits_at := -INF

var _marks := PackedFloat32Array()
var _mark_origin := 0.0


## 目前在第幾圈（1 起算）。
func current_lap() -> int:
	return laps_done + 1


## 比賽成績：完賽時間加上罰時。
func total_time() -> float:
	return finish_time + penalty


## 超出賽道的提示文字：第幾次、警告或罰時。
func track_limits_text() -> String:
	if penalty > 0.0:
		return I18n.f("Track limits: +%d s penalty (total +%d s)", [int(RaceDirector.LIMITS_PENALTY), int(penalty)])
	if track_limits == RaceDirector.LIMITS_WARNING:
		return I18n.f("WARNING · Track limits %d/%d · next time +%d s", [track_limits, RaceDirector.LIMITS_WARNING, int(RaceDirector.LIMITS_PENALTY)])
	return I18n.f("Track limits %d/%d (lap invalidated)", [track_limits, RaceDirector.LIMITS_WARNING])


## 發車前呼叫：從哪個里程開始記通過時間（所有車要一樣）。
func reset_marks(origin: float) -> void:
	_mark_origin = origin
	_marks.clear()


func record_marks(time: float) -> void:
	while distance >= _mark_origin + _marks.size() * MARK:
		_marks.append(time)


## 落後 ahead 多少秒（同一地點的通過時間差）；資料還不夠時回傳 NAN。
func gap_to(ahead: RaceEntry) -> float:
	var i := _marks.size() - 1
	if i < 0 or i >= ahead._marks.size():
		return NAN
	return _marks[i] - ahead._marks[i]
