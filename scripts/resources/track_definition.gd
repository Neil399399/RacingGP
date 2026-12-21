class_name TrackDefinition
extends Resource
## 一條賽道的資料：中心線（公尺）、寬度、環境風格。
## 真實賽道由 tools/convert_f1_circuits.py 從開放資料產生。

enum Style { PARK, CITY, DESERT }

@export var id := ""
@export var display_name := ""
@export var location := ""
@export var country_code := ""
## 官方公布的賽道長度（公尺），只用來顯示
@export var official_length_m := 0.0
@export var first_gp := 0

## 俯視中心線 (x 向東, y 向南)，單位公尺，依行駛方向排列，第 0 點為起終點線。
@export var points := PackedVector2Array()
@export var road_width := 13.0
@export var style: Style = Style.PARK
## 夜賽：天空變暗、沿賽道加照明
@export var night := false
## 曲線上起終點線的位置（公尺）；轉換器已把第 0 點旋轉到起終點，一般為 0
@export var start_offset := 0.0
## 環境隨機種子（樹 / 建築位置固定）
@export var env_seed := 1


func style_name() -> String:
	match style:
		Style.CITY:
			return I18n.t("STREET")
		Style.DESERT:
			return I18n.t("DESERT")
	return I18n.t("PERMANENT")
