extends "res://tests/smoke_test.gd"
## 驗證煞車參考線的顏色可信：自動駕駛完全照線開（車速壓在線的安全速度 × 倍率），
## 倍率 1.0（線剛好不紅）應該能留在賽道上；倍率調高（線一直是紅的）就應該衝出去。
## 用法同 smoke_test，最後多一個倍率：
## godot --headless --fixed-fps 120 res://tests/speed_line_check.tscn -- 200 rwd it-1922 gp1 medium 1 1.0

var pace := 1.0
var _off_events := 0
var _was_off := false
var _max_lag := 0.0  ## 線用的車速和實際車速最大差多少（km/h）


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 6:
		pace = float(args[6])
	log_every = INF
	next_log = INF
	super._ready()
	timer.lap_completed.connect(func(_t, _b, _v): _report())


func _process(delta: float) -> void:
	super._process(delta)
	if car == null or not car.controls_enabled:
		return
	var shown: Variant = track.speed_line.mesh.surface_get_material(0).get_shader_parameter(&"car_speed")
	if shown != null:  # 第一幀 Race 還沒更新過
		_max_lag = maxf(_max_lag, absf(shown - maxf(car.forward_speed, 0.0)) * 3.6)
	var off := car.wheels_off_track >= 4
	if off and not _was_off:
		_off_events += 1
		print("  OFF at prog %.0f  %d km/h (line %d km/h)" % [_ap_progress, car.speed_kmh, track.speed_line.safe_speed_at(_ap_progress, car.tyre_condition()) * 3.6])
	_was_off = off
	if elapsed > duration:
		_report()


func _report() -> void:
	print("pace x%.2f: off track %d, resets %d, line speed lag %.1f km/h" % [pace, _off_events, resets, _max_lag])


func _autopilot() -> void:
	super._autopilot()  # 轉向與卡住重置沿用；油門 / 煞車改成照線開
	var v := car.forward_speed
	# 0.05 秒的反應距離
	var target := track.speed_line.safe_speed_at(_ap_progress + v * 0.05, car.tyre_condition()) * pace
	_press(&"brake", clampf((v - target) * 0.7, 0.0, 1.0))
	_press(&"accelerate", 0.0 if v > target else clampf((target - v) * 0.5, 0.0, 0.35 if car.is_wheelspinning else 1.0))
