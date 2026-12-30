class_name TrackDefinition
extends Resource
## 一條賽道的資料：中心線（公尺）、寬度、環境風格。
## 真實賽道由 tools/convert_f1_circuits.py 從開放資料產生。

enum Style { PARK, CITY, DESERT }

@export var id := ""
## 原文賽道名與地名，也是翻譯的鍵：中文寫在 I18n.ZH，顯示時用 I18n.t()
@export var display_name := ""
@export var location := ""
@export var country_code := ""
## 官方公布的賽道長度（公尺），只用來顯示
@export var official_length_m := 0.0
@export var first_gp := 0

## 俯視中心線 (x 向東, y 向南)，單位公尺，依行駛方向排列，第 0 點為起終點線。
@export var points := PackedVector2Array()
## 高度剖面（公尺，相對第 0 點）：沿中心線等距取樣、閉合，第 i 個樣本在全長的 i / size() 處。
## 由 tools/add_track_elevation.py 從公開 DEM 產生；空陣列 = 平坦賽道。
@export var elevation := PackedFloat32Array()
## 真實傾斜彎的側傾角度（°，朝彎內），取樣方式同 elevation；空陣列 = 沒有。
## 遊戲另外會替所有彎道依曲率自動加小角度側傾（見 TrackGeometry.AUTO_BANK_MAX_DEG）。
@export var banking := PackedFloat32Array()
@export var road_width := 13.0
@export var style: Style = Style.PARK
## 夜賽：天空變暗、沿賽道加照明
@export var night := false
## 曲線上起終點線的位置（公尺）；轉換器已把第 0 點旋轉到起終點，一般為 0
@export var start_offset := 0.0
## 起終點移動過幾次。圈速紀錄會記下當時的值：不同就只留單圈時間，分段和 Delta 軌跡不能再比。
@export var start_revision := 0
## 圈速紀錄存檔用的名稱，空的 = id。行駛方向改了就換新名稱，因為兩個方向的圈速不能比。
@export var record_id := ""
## 直線模式區段（公尺）：每個 Vector2 是（起點, 終點），沿行駛方向從起終點線算起；起點大於終點 = 跨過起終點線。
## 由 tools/add_straight_zones.py 寫入，資料來源也在那裡。空的 = 這條賽道不開放。
@export var straight_zones := PackedVector2Array()
## 環境隨機種子（樹 / 建築位置固定）
@export var env_seed := 1


func record_key() -> String:
	return record_id if record_id != "" else id


## 進度 progress（公尺）處能不能用直線模式。
func in_straight_zone(progress: float) -> bool:
	for z in straight_zones:
		if (progress >= z.x and progress <= z.y) if z.x <= z.y else (progress >= z.x or (progress >= 0.0 and progress <= z.y)):
			return true
	return false


func style_name() -> String:
	match style:
		Style.CITY:
			return I18n.t("STREET")
		Style.DESERT:
			return I18n.t("DESERT")
	return I18n.t("PERMANENT")


## 曲線上比例位置 t（0~1，0 = 第 0 點）的高度，樣本間以 Catmull-Rom 內插。
func height_at_fraction(t: float) -> float:
	return _sample_profile(elevation, t)


## 曲線上比例位置 t 的真實側傾角度（°，朝彎內）。
func bank_deg_at_fraction(t: float) -> float:
	return _sample_profile(banking, t)


func _sample_profile(values: PackedFloat32Array, t: float) -> float:
	var n := values.size()
	if n == 0:
		return 0.0
	var x := fposmod(t, 1.0) * n
	var i := floori(x)
	var f := x - i
	var p0 := values[posmod(i - 1, n)]
	var p1 := values[i % n]
	var p2 := values[(i + 1) % n]
	var p3 := values[(i + 2) % n]
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * f + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * f * f + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * f * f * f)
