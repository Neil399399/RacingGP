class_name Driver
extends RefCounted
## 開車的人。車子每個物理步呼叫 drive() 要一次指令。這個基底什麼都不做 = 沒有人在開。
## 玩家是 PlayerDriver，對手是 AiDriver，檢查用的在 tests/。


## 填好這一步的指令。command 裡是上一步的值，轉向速率要從那裡接著算。
func drive(command: DriveCommand, delta: float, _speed_kmh: float, _setup: CarSetup) -> void:
	command.release(delta)


## 車子不再聽駕駛的（controls_enabled 關掉）時呼叫，清掉踩到一半的踏板之類的狀態。
func let_go() -> void:
	pass
