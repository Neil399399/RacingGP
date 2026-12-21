class_name TyreCompound
extends Resource
## 輪胎配方。grip_coef 會乘在 CarSetup.tyre_grip × 路面倍率上，得到每顆輪胎的摩擦係數 μ。

@export var id := "medium"
## 英文名稱（也是 I18n 的 key）
@export var display_name := "MEDIUM"
## 輪胎側壁上的字母
@export var letter := "M"
@export var color := Color("ffd400")
## 抓地力係數（中性胎 = 1.0）
@export_range(0.5, 1.5, 0.01) var grip_coef := 1.0
## 英文說明（也是 I18n 的 key）
@export_multiline var description := ""
