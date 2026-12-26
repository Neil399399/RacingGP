class_name OvertakeMode
extends RefCounted
## 超車模式：一台車手上的額外電力。取得條件由 OvertakeDetection 判定，按住按鍵才會用。
## 效果在高速：一般電力從 290 km/h 開始遞減，超車模式到約 337 km/h 才開始（見 CarSetup.electric_loss_kw）。
## 只有真的多輸出的電力才扣電量，所以 290 km/h 以下按著不會浪費。

## 每次取得的額外電能（焦耳）；2026 規則是 0.5 MJ
const ENERGY := 500000.0

## 在偵測點取得了，到下一次偵測為止有效
var granted := false
## 過了啟動點，可以用了
var usable := false
## 正在用（按著而且還有電）
var active := false
var energy := 0.0


func grant() -> void:
	granted = true
	usable = false
	energy = ENERGY


## 過啟動點。
func enable() -> void:
	usable = granted


func revoke() -> void:
	granted = false
	usable = false
	active = false
	energy = 0.0


## 剩下的電量 0~1。
func charge() -> float:
	return energy / ENERGY


## 車子每個物理步呼叫：held = 按著超車鍵。
func hold(held: bool) -> void:
	active = held and usable and energy > 0.0


## 這一步多輸出了多少（焦耳）。
func spend(joules: float) -> void:
	energy = maxf(0.0, energy - joules)
