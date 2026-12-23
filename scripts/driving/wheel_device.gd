class_name WheelDevice
extends DrivingDevice
## 方向盤（G923 等）：轉向直通，不加反應曲線與轉向速率，前輪和實體方向盤同步；踏板線性。
## 原始軸值已由 WheelProfile 依校正結果換算；踏板還沒校正時是 0，可以先用鍵盤踩。


func _init() -> void:
	steer_rest = 0.05
	steer_move = 0.01


func read() -> void:
	raw_steer = InputSetup.wheel_steer()
	raw_throttle = InputSetup.wheel_throttle()
	raw_brake = InputSetup.wheel_brake()
