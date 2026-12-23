class_name InputSettings
extends Resource
## 玩家可調整的輸入設定。InputSetup 會在啟動時把這些值套用到 InputMap。

@export_group("Deadzone")
## 方向（左搖桿 X 軸 / 方向盤）死區，0~0.5。
@export_range(0.0, 0.5, 0.01) var steer_deadzone := 0.08
## 油門 / 煞車（RT / LT 扳機、踏板）死區。
@export_range(0.0, 0.5, 0.01) var pedal_deadzone := 0.04

@export_group("Steering feel")
## 類比轉向的反應曲線指數：1 = 線性，>1 = 中心區更細膩。
@export_range(0.5, 3.0, 0.05) var steer_linearity := 1.4
## 類比裝置的轉向速率倍率（相對於 CarSetup 的轉向速率）。
## 設為 0 代表直通（方向盤玩家建議設 0，避免和實體方向盤不同步）。
@export_range(0.0, 10.0, 0.1) var analog_steer_rate_multiplier := 2.5
## 鍵盤放開方向鍵時回正速度的倍率。
@export_range(1.0, 5.0, 0.1) var keyboard_return_multiplier := 2.0
## 鍵盤油門從 0 踩到全開所需時間（秒）。0 = 立即全開。
@export_range(0.0, 1.0, 0.05) var keyboard_throttle_ramp_time := 0.3
## 鍵盤放開油門時的收油速度（每秒），10 = 0.1 秒收完。
@export_range(1.0, 50.0, 0.5) var keyboard_throttle_release_rate := 10.0

@export_group("Touch")
## 觸控轉向的速率倍率（相對於 CarSetup 的轉向速率）。
@export_range(0.1, 10.0, 0.1) var touch_steer_rate_multiplier := 1.0
## 觸控搖桿往回拉或放開時，回正速度再乘上的倍率。
@export_range(1.0, 5.0, 0.1) var touch_return_multiplier := 2.0

@export_group("Rumble")
## 手把震動強度（0 = 關閉）。路肩、草地、輪胎打滑 / 鎖死時震動。
@export_range(0.0, 1.0, 0.05) var rumble_strength := 0.8
