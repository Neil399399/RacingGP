extends "res://tests/smoke_test.gd"
## 模擬「鍵盤玩家」跑一圈：方向 / 油門 / 煞車都只有 0 或 1（像按鍵），
## 不會因為打滑自動收油（smoke_test 的自動駕駛會），用來驗證手動駕駛不會一直打轉。
## 用法同 smoke_test：godot --headless --fixed-fps 120 res://tests/keyboard_drive_test.tscn -- 150 rwd it-1922 gp1 medium 1
## 輸出 SPIN 事件（車身側滑角 > 30°）。
## 通過條件：時間內跑完，打滑與重置不超過下面的上限。

## 上限依 2026-12 的 master（25 條賽道、gp1、中性胎、RWD）：打滑最多 2 次，多留 1 次。重置上限同 smoke_test。
const MAX_SPINS_PER_LAP := 3

var spins := 0
var _spinning := false
var _max_body_slip := 0.0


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
			print("  SPIN #%d at prog %.0f  %d km/h  gear %d  steer %.2f thr %.0f brk %.0f  temps %s" % [spins, pilot.progress, car.speed_kmh, car.gear, car.command.steer, car.command.throttle, car.command.brake, _fmt(car.tyre_temps(), 1.0, "%.0f")])
		elif slip < 10.0:
			_spinning = false


func _judge() -> void:
	_expect_laps_finished()
	expect(spins <= MAX_SPINS_PER_LAP * max_laps, "%d spin(s), at most %d allowed (max body slip %.0f°)" % [spins, MAX_SPINS_PER_LAP * max_laps, _max_body_slip])
	_expect_few_resets()


func _make_pilot() -> Autopilot:
	return KeyboardPilot.new(car, track.geometry, KeyboardDevice.new())


class KeyboardPilot extends Autopilot:
	var _steer_hold := 0.0

	func _steer(delta: float) -> void:
		# 人會預判：車頭已經在轉了就先放開（減去偏航角速度），不然會一直左右蛇行
		var want := clampf(wanted_steer() + car.angular_velocity.dot(car.global_basis.y) * 0.6, -1.0, 1.0)
		# 按住或放開。誤差大於門檻就按，至少按 0.08 秒（人的手指不會更快）
		_steer_hold -= delta
		if _steer_hold <= 0.0:
			device.raw_steer = signf(want) if absf(want) > 0.2 else 0.0
			_steer_hold = 0.08

	func _pedals() -> void:
		corner_g = 1.5
		var target := corner_kmh()
		device.raw_brake = 1.0 if car.speed_kmh > target + 5.0 else 0.0
		# 彎中也是全油門（不會自己收一半）
		device.raw_throttle = 1.0 if car.speed_kmh < target else 0.0
