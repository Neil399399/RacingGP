extends Check
## Headless 測試：手把震動強度（F3）與轉向死區（電控面板 DZ）會存檔，重開後還在，開車時用的也是新值。
## 用法：godot --headless res://tests/input_settings_check.tscn

const JOY := 0
const FILE := "settings.cfg"


func _saved(key: String) -> Variant:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(FILE))
	return cfg.get_value("input", key) if cfg.has_section_key("input", key) else null


func _write(deadzone: Variant, rumble: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(FILE))
	cfg.set_value("input", "steer_deadzone", deadzone)
	cfg.set_value("input", "rumble_strength", rumble)
	cfg.save(SaveFolder.file(FILE))


## 關掉遊戲再打開：記憶體裡的值換掉，再從檔案讀。
func _restart() -> void:
	InputSetup.settings.steer_deadzone = 0.33
	InputSetup.settings.rumble_strength = 0.33
	InputSetup.load_saved()


func _values_are(deadzone: float, rumble: float) -> bool:
	var s := InputSetup.settings
	print("  now  deadzone %.3f, rumble %.3f" % [s.steer_deadzone, s.rumble_strength])
	return is_equal_approx(s.steer_deadzone, deadzone) and is_equal_approx(s.rumble_strength, rumble)


func _run() -> void:
	InputSetup.set_device_kind(JOY, &"joypad")  # 假的手把
	var defaults := load("res://resources/input/input_settings.tres") as InputSettings
	var deadzone := defaults.steer_deadzone
	var rumble := defaults.rumble_strength
	expect(_values_are(deadzone, rumble), "no save file: the defaults")

	Volume.percent = 60
	Volume.save()

	# 用玩家會用的兩個畫面調整
	var panel := HudElecPanel.new()
	panel.tab = HudElecPanel.TABS.find("DZ")
	for i in 12:
		panel.adjust(1)
	panel.free()
	InputSetup.open_controller_setup()
	await frames(3)
	InputSetup._overlay._adjust_rumble(-1)
	InputSetup._overlay._adjust_rumble(-1)
	InputSetup._overlay.queue_free()
	expect(_values_are(deadzone + 0.12, rumble - 0.4), "both can be changed in game")
	expect(_saved("steer_deadzone") == null, "not written on every press")
	get_tree().paused = true
	await wait(1.5)
	get_tree().paused = false
	expect(_saved("steer_deadzone") != null and _saved("rumble_strength") != null, "written shortly after the last press, also while paused")

	_restart()
	expect(_values_are(deadzone + 0.12, rumble - 0.4), "both survive a restart")
	expect(is_equal_approx(defaults.steer_deadzone, deadzone) and is_equal_approx(defaults.rumble_strength, rumble), "the defaults themselves are untouched")
	Volume.load_saved()
	expect(Volume.percent == 60, "other settings in the file are kept")

	# 開車時用的死區：搖桿推到新死區以內不轉向，超過才轉
	expect(is_equal_approx(InputMap.action_get_deadzone(&"steer_left"), deadzone + 0.12), "the steering actions start with the saved deadzone")
	InputSetup.set_device_kind(JOY, &"joypad")  # 重讀時會重新掃描，假的手把要再接一次
	var pad := GamepadDevice.new()
	for push: float in [0.15, 0.6]:
		var ev := InputEventJoypadMotion.new()
		ev.device = JOY
		ev.axis = JOY_AXIS_LEFT_X
		ev.axis_value = push
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await frames(2)
		pad.read()
		var want := clampf(inverse_lerp(deadzone + 0.12, 1.0, push), 0.0, 1.0)
		expect(absf(pad.raw_steer - want) < 0.01, "stick at %.2f steers %.2f with the saved deadzone (%.2f)" % [push, want, pad.raw_steer])

	_write(3.0, 7)
	_restart()
	expect(_values_are(0.5, 1.0), "saved values above the range are clamped")
	_write(-1.0, -0.5)
	_restart()
	expect(_values_are(0.0, 0.0), "saved values below the range are clamped")
	_write("abc", null)
	_restart()
	expect(_values_are(deadzone, rumble), "unusable saved values fall back to the defaults")

	# 剛調完就切到背景或離開遊戲。離開時 autoload 會真的從樹上移除，所以放在最後
	InputSetup.set_steer_deadzone(0.2)
	InputSetup.notification(NOTIFICATION_APPLICATION_PAUSED)
	expect(_saved("steer_deadzone") == 0.2, "going to the background right after a change saves it")
	InputSetup.set_steer_deadzone(0.25)
	InputSetup.set_rumble_strength(0.0)
	get_tree().root.remove_child(InputSetup)
	expect(_saved("steer_deadzone") == 0.25 and _saved("rumble_strength") == 0.0, "quitting right after a change saves it")
	InputSetup.queue_free()
