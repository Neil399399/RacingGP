class_name DriveCommand
extends RefCounted
## 駕駛指令：車子唯一收的輸入。誰產生的（玩家、AI、自動駕駛）車子都不知道，見 Driver。

var steer := 0.0     ## -1（左）..1（右），已經過速率限制
var throttle := 0.0  ## 0..1
var brake := 0.0     ## 0..1
var shift := 0       ## 這一步要手動升（+）/ 降（-）幾檔；車子換完就歸零
var straight_mode := false  ## 這一步按下了直線模式鍵；車子處理完就清掉
var overtake := false       ## 按著超車模式鍵


## 沒有人在開：放開踏板，方向慢慢回正。
func release(delta: float) -> void:
	steer = move_toward(steer, 0.0, delta * 4.0)
	throttle = 0.0
	brake = 0.0
	shift = 0
	straight_mode = false
	overtake = false
