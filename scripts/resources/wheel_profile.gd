class_name WheelProfile
extends Resource
## 方向盤 + 踏板的校正結果（軸編號、踏板放開 / 踩滿時的原始值、撥片按鍵）。
## 方向盤（例如 Logitech G923）在 Godot 裡不是標準手把，軸與按鍵編號依驅動而定，
## 所以由「控制器設定」畫面的校正精靈量測後存到 user://wheel_profile.tres。

const SAVE_FILE := "wheel_profile.tres"

## 校正時的裝置名稱（Input.get_joy_name），用來在下次開遊戲時認出同一支方向盤。
@export var device_name := ""
## 是否已完成踏板校正；未完成前只有轉向可用，油門 / 煞車仍走鍵盤。
@export var calibrated := false

@export_group("Steering")
@export var steer_axis := 0
@export var steer_invert := false
@export var steer_center := 0.0
## 方向盤硬體可轉角度（G HUB 設定，G923 預設 900°）。軸值 ±1 對應 ±一半。
@export_range(180.0, 1080.0, 10.0) var hardware_rotation_deg := 900.0
## 遊戲內轉向鎖定：方向盤轉到 ±一半這個角度時前輪打到最大。F1 實車約 360°。
@export_range(90.0, 1080.0, 10.0) var steering_lock_deg := 360.0
## 中心死區（方向盤通常不需要）。
@export_range(0.0, 0.1, 0.005) var steer_deadzone := 0.0

@export_group("Pedals")
@export var throttle_axis := -1
@export var throttle_rest := -1.0
@export var throttle_full := 1.0
@export var brake_axis := -1
@export var brake_rest := -1.0
@export var brake_full := 1.0
@export var clutch_axis := -1
@export var clutch_rest := -1.0
@export var clutch_full := 1.0
## 踏板行程前段死區（0~0.2）。
@export_range(0.0, 0.2, 0.01) var pedal_deadzone := 0.03

@export_group("Buttons")
## 依動作名稱記錄方向盤上的按鍵編號，例如 {&"gear_up": 4}。
@export var buttons := {}


## 原始轉向軸值 → -1..1 的轉向輸入（已套用硬體角度 / 遊戲轉向鎖定）。
func steer_from_raw(raw: float) -> float:
	var v := raw - steer_center
	if steer_invert:
		v = -v
	var ratio := hardware_rotation_deg / maxf(steering_lock_deg, 1.0)
	v = clampf(v * ratio, -1.0, 1.0)
	if absf(v) < steer_deadzone:
		return 0.0
	return signf(v) * (absf(v) - steer_deadzone) / (1.0 - steer_deadzone)


## 原始踏板軸值 → 0..1。
func pedal_from_raw(raw: float, rest: float, full: float) -> float:
	if is_equal_approx(rest, full):
		return 0.0
	var t := clampf((raw - rest) / (full - rest), 0.0, 1.0)
	if t < pedal_deadzone:
		return 0.0
	return (t - pedal_deadzone) / (1.0 - pedal_deadzone)


func save() -> void:
	ResourceSaver.save(self, SaveFolder.file(SAVE_FILE))


static func load_saved() -> WheelProfile:
	var path := SaveFolder.file(SAVE_FILE)
	if ResourceLoader.exists(path):
		var p := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as WheelProfile
		if p:
			return p
	return WheelProfile.new()
