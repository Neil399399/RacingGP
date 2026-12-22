class_name TyreCompound
extends Resource
## 輪胎配方。參數參考 Pirelli F1 乾胎的特性：
## - 越軟抓地力越高，但工作溫度範圍較低、升溫快、磨耗快。
## - 每個配方約有 30 °C 的工作溫度範圍；低於範圍抓地力不足，高於範圍過熱、抓地力下降且磨耗加劇。
## - 相鄰配方單圈約差 0.5~1 秒（約 1%），所以抓地力係數只差幾個百分點。
## 實際每顆輪胎的摩擦係數：μ = CarSetup.tyre_grip × grip_coef × 溫度係數 × 磨耗係數 × 路面倍率。

@export var id := "medium"
## 英文名稱（也是 I18n 的 key）
@export var display_name := "MEDIUM"
## 輪胎側壁上的字母
@export var letter := "M"
@export var color := Color("ffd400")
## 車上輪胎的胎壁貼圖（assets/tyres），由 TyreSkin 套用
@export var sidewall_texture: Texture2D
## 英文說明（也是 I18n 的 key）
@export_multiline var description := ""

@export_group("Grip")
## 抓地力係數（中性胎 = 1.0），輪胎在工作溫度內、全新時的值
@export_range(0.5, 1.5, 0.005) var grip_coef := 1.0
## 側向力峰值滑移角倍率（乘在 CarSetup.peak_slip_angle_deg 上）。
## 軟胎較小 = 反應利落、較早到極限。
@export_range(0.7, 1.3, 0.01) var peak_slip_scale := 1.0
## 滑動後剩餘抓地力的增減（加在 CarSetup.slide_grip_ratio 上）。
## 軟胎為負 = 超過極限後掉得比較突然；硬胎為正 = 比較好救。
@export_range(-0.2, 0.2, 0.01) var slide_grip_offset := 0.0

@export_group("Temperature")
## 工作溫度範圍的中心（°C，胎面溫度）
@export var optimal_temp_c := 105.0
## 工作溫度範圍的一半寬度（°C）；Pirelli 的每個配方範圍約 30 °C
@export var temp_window_c := 15.0
## 生熱倍率：軟胎遲滯損失較大，升溫較快
@export var heat_gain := 1.0

@export_group("Wear")
## 磨耗倍率（中性胎 = 1.0）
@export var wear_rate := 1.0


func working_range_text() -> String:
	return "%d–%d °C" % [int(optimal_temp_c - temp_window_c), int(optimal_temp_c + temp_window_c)]
