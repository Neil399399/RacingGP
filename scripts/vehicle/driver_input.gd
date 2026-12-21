class_name DriverInput
extends RefCounted
## 把原始輸入轉成駕駛指令：
## - 類比扳機 = 線性油門 / 煞車，鍵盤 = 0 或 1
## - 轉向輸入經過反應曲線與「隨車速變化的轉向速率」處理
## - 最大轉角隨車速遞減（低速靈活、高速沉穩）
## - 方向盤（G923 等）：轉向直通、踏板線性，依校正結果換算（見 WheelProfile）

var steer := 0.0     ## -1..1，已經過速率限制
var throttle := 0.0  ## 0..1
var brake := 0.0     ## 0..1
var enabled := true


func update(delta: float, speed_kmh: float, setup: CarSetup, settings: InputSettings) -> void:
	if not enabled:
		steer = move_toward(steer, 0.0, delta * 4.0)
		throttle = 0.0
		brake = 0.0
		return

	# 死區已由 InputMap 套用並重新縮放（0 從死區邊緣開始）
	throttle = Input.get_action_strength(&"accelerate")
	brake = Input.get_action_strength(&"brake")

	if InputSetup.has_wheel():
		# 踏板與鍵盤取大者：踏板沒校正前還能用鍵盤油門 / 煞車
		throttle = maxf(throttle, InputSetup.wheel_throttle())
		brake = maxf(brake, InputSetup.wheel_brake())
		if InputSetup.is_using_wheel():
			# 方向盤直通：不加反應曲線與轉向速率，前輪和實體方向盤同步
			steer = InputSetup.wheel_steer()
			return

	var raw := Input.get_axis(&"steer_left", &"steer_right")
	raw = signf(raw) * pow(absf(raw), settings.steer_linearity)

	var speed_t := clampf(absf(speed_kmh) / setup.steer_speed_ref_kmh, 0.0, 1.0)
	var rate := lerpf(setup.steer_rate_low_speed, setup.steer_rate_high_speed, ease(speed_t, 0.6))

	var analog := InputSetup.is_using_joypad()
	if analog:
		if settings.analog_steer_rate_multiplier <= 0.0:
			steer = raw  # 方向盤直通
			return
		rate *= settings.analog_steer_rate_multiplier
	elif absf(raw) < absf(steer) or signf(raw) != signf(steer):
		rate *= settings.keyboard_return_multiplier  # 鍵盤放開時較快回正

	steer = move_toward(steer, raw, rate * delta)


## 依車速計算目前最大轉角（弧度），乘上 steer 即為前輪轉角。
static func max_steer_angle(speed_kmh: float, setup: CarSetup) -> float:
	var t := clampf(absf(speed_kmh) / setup.steer_speed_ref_kmh, 0.0, 1.0)
	return deg_to_rad(lerpf(setup.max_steer_low_speed_deg, setup.max_steer_high_speed_deg, ease(t, 0.5)))
