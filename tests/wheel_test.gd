extends Check
## Headless 測試：模擬一支方向盤（像 G923：軸 0 = 轉向、踏板放開 = +1、踩到底 = -1），
## 跑完 F3 控制器設定裡的校正精靈，再確認轉向 / 踏板換算、按鍵綁定、手把綁定不受方向盤影響。
## 用法：godot --headless res://tests/wheel_test.tscn

const DEV := 7          ## 假的方向盤裝置編號
const THROTTLE_AXIS := 2
const BRAKE_AXIS := 5   ## 刻意用到手把的 TRIGGER_RIGHT 編號，驗證不會被當成油門扳機

var _setup: Node = InputSetup


## 送出輸入並立刻處理，不等下一幀：電腦忙時一幀可能比後面等待的時間還長，踏板的初始值會來不及記下。
func _send(ev: InputEvent) -> void:
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _axis(axis: int, v: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = DEV
	ev.axis = axis
	ev.axis_value = v
	_send(ev)


func _button(idx: int) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = DEV
		ev.button_index = idx
		ev.pressed = pressed
		_send(ev)


func _key(k: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.keycode = k
	ev.pressed = true
	_send(ev)


## 執行 act，等校正精靈前進到下一步。電腦忙時精靈的時鐘比實際時間慢，所以不能等固定的秒數。
func _advance(overlay: Node, act: Callable) -> void:
	var before := [overlay._step, overlay._pedal_idx]
	act.call()
	var give_up := Time.get_ticks_msec() + 15000
	while [overlay._step, overlay._pedal_idx] == before and Time.get_ticks_msec() < give_up:
		await frames()


func _run() -> void:
	# 方向盤剛接上：踏板放開 = +1
	_axis(0, 0.0)
	_axis(THROTTLE_AXIS, 1.0)
	_axis(BRAKE_AXIS, 1.0)
	_setup.set_device_kind(DEV, &"wheel")
	expect(_setup.has_wheel(), "fake device registered as wheel")
	expect(Input.get_action_strength(&"accelerate") == 0.0, "resting pedal on axis 5 does not trigger accelerate")
	expect(not Input.is_action_pressed(&"ui_up") and not Input.is_action_pressed(&"ui_down"), "resting pedals do not drive menu navigation")

	_setup.open_controller_setup()
	await wait(0.1)
	var overlay: Node = _setup._overlay
	expect(get_tree().paused, "controller setup pauses the game")
	overlay._start_wizard()
	# 1. 右轉約 90°（900° 方向盤 → 0.2）
	for i in 4:
		_axis(0, 0.04 * (i + 1))
		await frames()
	await _advance(overlay, _axis.bind(0, 0.2))
	# 2. 回正
	await _advance(overlay, _axis.bind(0, 0.01))
	# 3. 油門：踩到底、放開
	await _advance(overlay, _axis.bind(THROTTLE_AXIS, -1.0))
	await _advance(overlay, _axis.bind(THROTTLE_AXIS, 1.0))
	# 煞車
	await _advance(overlay, _axis.bind(BRAKE_AXIS, -1.0))
	await _advance(overlay, _axis.bind(BRAKE_AXIS, 1.0))
	# 離合器：略過
	_key(KEY_ENTER)
	await wait(0.1)
	# 4. 撥片 + 按鍵：右撥片 4、左撥片 5、直線模式 6、超車模式 7、視角 略過、重置 略過、暫停 9
	_button(4)
	await wait(0.05)
	_button(5)
	await wait(0.05)
	_button(6)
	await wait(0.05)
	_button(7)
	await wait(0.05)
	_key(KEY_ENTER)
	await wait(0.05)
	_key(KEY_ENTER)
	await wait(0.05)
	_button(9)
	await wait(0.1)

	var p: WheelProfile = _setup.wheel_profile
	expect(p.calibrated, "calibration finished (step=%d)" % overlay._step)
	expect(p.steer_axis == 0 and not p.steer_invert, "steer axis 0, not inverted (got %d, %s)" % [p.steer_axis, p.steer_invert])
	expect(p.throttle_axis == THROTTLE_AXIS and is_equal_approx(p.throttle_rest, 1.0) and is_equal_approx(p.throttle_full, -1.0), "throttle axis/range (got %d %.2f→%.2f)" % [p.throttle_axis, p.throttle_rest, p.throttle_full])
	expect(p.brake_axis == BRAKE_AXIS and is_equal_approx(p.brake_rest, 1.0), "brake axis/range (got %d %.2f)" % [p.brake_axis, p.brake_rest])
	expect(p.clutch_axis == -1, "clutch skipped")
	expect(p.buttons.get(&"gear_up", -1) == 4 and p.buttons.get(&"gear_down", -1) == 5 and p.buttons.get(&"straight_mode", -1) == 6 and p.buttons.get(&"overtake", -1) == 7 and p.buttons.get(&"pause", -1) == 9, "paddles + straight mode + overtake + pause bound (%s)" % str(p.buttons))
	expect(FileAccess.file_exists(SaveFolder.file(WheelProfile.SAVE_FILE)), "profile saved")

	# 換算：G923 900°，遊戲轉向角度 360° → 方向盤轉 90° (= 0.2) 時 steer = 0.5
	p.hardware_rotation_deg = 900.0
	p.steering_lock_deg = 360.0
	p.steer_center = 0.0
	_axis(0, 0.2)
	await wait(0.05)
	expect(absf(_setup.wheel_steer() - 0.5) < 0.01, "steer 90° of 360° lock = 0.5 (got %.3f)" % _setup.wheel_steer())
	expect(_setup.is_using_wheel(), "active input switched to wheel")
	_axis(THROTTLE_AXIS, 0.0)  # 半踩
	_axis(BRAKE_AXIS, -1.0)    # 踩到底
	await wait(0.05)
	expect(absf(_setup.wheel_throttle() - 0.48) < 0.03, "half throttle ≈ 0.5 (got %.3f)" % _setup.wheel_throttle())
	expect(_setup.wheel_brake() > 0.99, "full brake = 1 (got %.3f)" % _setup.wheel_brake())
	expect(Input.get_action_strength(&"accelerate") == 0.0, "wheel pedals never leak into gamepad trigger actions")

	# 整條路：方向盤 → PlayerDriver → 指令
	var driver := PlayerDriver.new()
	var command := DriveCommand.new()
	var setup_res: CarSetup = load("res://resources/cars/f1_car_setup.tres")
	_axis(0, 0.1)
	driver.drive(command, 0.016, 100.0, setup_res)
	_axis(0, 0.2)
	driver.drive(command, 0.016, 100.0, setup_res)
	expect(absf(command.steer - 0.5) < 0.01 and command.brake > 0.99, "driving with the wheel (steer %.2f brake %.2f)" % [command.steer, command.brake])

	# 撥片 → gear_up 動作
	var ev := InputEventJoypadButton.new()
	ev.device = DEV
	ev.button_index = 4
	ev.pressed = true
	expect(ev.is_action(&"gear_up"), "right paddle maps to gear_up")
	ev.device = 3
	expect(not ev.is_action(&"gear_up"), "same button on another device does not")

	_key(KEY_ESCAPE)
	await wait(0.1)
	expect(not _setup.is_controller_setup_open() and not get_tree().paused, "ESC closes setup and unpauses")
