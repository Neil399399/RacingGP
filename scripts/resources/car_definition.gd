class_name CarDefinition
extends Resource
## 賽前可選的一台車：名稱、塗裝顏色與物理參數（CarSetup）。
## 新增車款：複製 resources/cars/ 底下的 .tres，改參數後加進 garage_catalog.tres。

@export var id := "gp1"
@export var display_name := "APEX GP-1"
## 一句話特色（英文，也是 I18n 的 key）
@export var tagline := ""
## 方塊車身的主色（使用外部 3D 模型時不套用）
@export var livery := Color(0.86, 0.04, 0.05)
@export var setup: CarSetup
## 引擎聲；沒有設定時用 EngineAudio.DEFAULT_VOICE
@export var engine_voice: EngineVoice
## 外部 3D 模型（glTF / GLB）；空字串 = 使用方塊車身
@export_file("*.glb", "*.gltf", "*.tscn", "*.scn") var model_path := ""
## 模型車頭沒朝 -Z 時的修正角度
@export var model_yaw_degrees := 0.0
## 對手車用的精簡車模（tools/bake_rival_cars.gd 產生）；沒有時對手車也用完整車模
@export_file("*.res") var rival_path := ""
## 模型作者標示（CC BY 授權要求）
@export var model_credit := ""


## 估算極速用的「功率 / 風阻」比。
func top_speed_score() -> float:
	var s := setup
	var power := s.peak_torque_nm * s.redline_rpm * s.rwd_efficiency
	return pow(power / s.drag_coef, 1.0 / 3.0)


## 估算 200 km/h 過彎的側向加速度（μ × (重量 + 下壓力) / 質量）。
func cornering_score() -> float:
	var s := setup
	var v := 200.0 / 3.6
	var grip := s.tyre_grip * (s.front_grip_scale + s.rear_grip_scale) * 0.5
	return grip * (s.mass * 9.81 + s.downforce_coef * v * v) / s.mass


## 估算起步加速（輪上最大驅動力 / 質量）。
func acceleration_score() -> float:
	return setup.max_wheel_force / setup.mass
