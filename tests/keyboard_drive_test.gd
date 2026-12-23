extends "res://tests/smoke_test.gd"
## 模擬「鍵盤玩家」跑一圈：方向 / 油門 / 煞車都只有 0 或 1（像按鍵），
## 不會因為打滑自動收油（smoke_test 的自動駕駛會），用來驗證手動駕駛不會一直打轉。
## 用法同 smoke_test：godot --headless --fixed-fps 120 res://tests/keyboard_drive_test.tscn -- 150 rwd it-1922 gp1 medium 1
## 輸出 SPIN 事件（車身側滑角 > 30°）；結束時印出 spins / resets。
## 結束碼 0 = 通過：時間內跑完，打滑與重置不超過下面的上限。

## 上限依 2026-12 的 master（25 條賽道、gp1、中性胎、RWD）：打滑最多 2 次，多留 1 次。重置上限同 smoke_test。
const MAX_SPINS_PER_LAP := 3

var spins := 0
var _spinning := false
var _steer_hold := 0.0
var _steer_dir := 0.0
var _max_body_slip := 0.0


func _ready() -> void:
	super._ready()
	timer.lap_completed.connect(func(_t, _b, _v): print("  spins %d  max body slip %.0f°" % [spins, _max_body_slip]))


func _process(delta: float) -> void:
	super._process(delta)
	if _finished or car == null or not car.controls_enabled:
		return
	var v := car.linear_velocity
	var fwd := -car.global_basis.z
	if v.length() > 8.0 and car.gear >= 1:
		var slip := rad_to_deg(v.normalized().angle_to(fwd))
		_max_body_slip = maxf(_max_body_slip, slip)
		if slip > 30.0 and not _spinning:
			_spinning = true
			spins += 1
			print("  SPIN #%d at prog %.0f  %d km/h  gear %d  steer %.2f thr %.0f brk %.0f  temps %s" % [spins, track.get_progress(car.global_position), car.speed_kmh, car.gear, car.input.steer, car.input.throttle, car.input.brake, _fmt(car.tyre_temps(), 1.0, "%.0f")])
		elif slip < 10.0:
			_spinning = false


func _problems() -> PackedStringArray:
	print("spins %d  max body slip %.0f°" % [spins, _max_body_slip])
	var out := PackedStringArray()
	_check_laps_finished(out)
	if spins > MAX_SPINS_PER_LAP * max_laps:
		out.append("%d spins, at most %d allowed" % [spins, MAX_SPINS_PER_LAP * max_laps])
	if resets > MAX_RESETS_PER_LAP * max_laps:
		out.append("reset %d times, at most %d allowed" % [resets, MAX_RESETS_PER_LAP * max_laps])
	return out


func _autopilot() -> void:
	var p := track.get_progress_near(car.global_position, _ap_progress)
	_ap_progress = p
	if _is_stuck():
		resets += 1
		print("  RESET at prog %.0f" % p)
		car.teleport(track.reset_transform_near(car.global_position))
	var look := clampf(car.speed_kmh * 0.12, 8.0, 30.0)
	var aim := track.transform_at_progress(p + look).origin
	var local := car.global_transform.affine_inverse() * aim
	# 人會預判：車頭已經在轉了就先放開（減去偏航角速度），不然會一直左右蛇行
	var want := clampf(atan2(local.x, -local.z) * 3.0 + car.angular_velocity.dot(car.global_basis.y) * 0.6, -1.0, 1.0)
	# 鍵盤：按住或放開。誤差大於門檻就按，至少按 0.08 秒（人的手指不會更快）
	_steer_hold -= get_process_delta_time()
	if _steer_hold <= 0.0:
		_steer_dir = signf(want) if absf(want) > 0.2 else 0.0
		_steer_hold = 0.08
	_press(&"steer_right", 1.0 if _steer_dir > 0.0 else 0.0)
	_press(&"steer_left", 1.0 if _steer_dir < 0.0 else 0.0)
	var max_curv := 0.0
	for d in [20.0, 50.0, 80.0, 120.0, 160.0]:
		var a: Vector3 = -track.transform_at_progress(p + d).basis.z
		var b: Vector3 = -track.transform_at_progress(p + d + 10.0).basis.z
		var reach: float = d / maxf(car.speed_kmh / 3.6, 1.0)
		max_curv = maxf(max_curv, a.angle_to(b) / 10.0 / clampf(reach, 0.6, 3.0))
	var target_kmh := clampf(sqrt(1.5 * 9.81 / maxf(max_curv, 0.0001)) * 3.6, 60.0, 360.0)
	if car.speed_kmh > target_kmh + 5.0:
		_press(&"accelerate", 0.0)
		_press(&"brake", 1.0)
	else:
		_press(&"brake", 0.0)
		# 鍵盤玩家：彎中也是全油門（不會自己收一半）
		_press(&"accelerate", 1.0 if car.speed_kmh < target_kmh else 0.0)
