extends Check
## Headless 測試：首頁與暫停選單的音量（鍵盤、手把、拖曳、靜音、存檔、套用到 Master bus）。
## 用法：godot --headless res://tests/volume_check.tscn

const HOME := "res://scenes/menu/main_menu.tscn"
const RACE := "res://scenes/race.tscn"
const JOY := 0


func _send(ev: InputEvent) -> void:
	for pressed in [true, false]:
		var e := ev.duplicate() as InputEvent
		e.set(&"pressed", pressed)
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await frames()
	await frames()


func _key(k: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.keycode = k
	await _send(ev)


func _joy(button: JoyButton) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = JOY
	ev.button_index = button
	await _send(ev)


## 在音量條的某個比例按下 / 拖曳 / 放開。
func _mouse(row: VolumeButton, ratio: float, type: StringName) -> void:
	var at := row.bar.get_global_rect().position + Vector2(VolumeButton.BAR_MARGIN + VolumeButton.BAR_WIDTH * ratio, row.bar.size.y * 0.5)
	var ev: InputEventMouse
	if type == &"drag":
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(5, 0)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		ev = motion
	else:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = type == &"press"
		ev = click
	ev.position = at
	ev.global_position = at
	get_viewport().push_input(ev, true)
	await frames()


func _saved() -> int:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(Volume.SAVE_FILE))
	return cfg.get_value("audio", "volume", -1)


func _row(buttons: Array[Button]) -> VolumeButton:
	for b in buttons:
		if b is VolumeButton:
			return b
	return null


func _run() -> void:
	survive_scene_changes()
	InputSetup.set_device_kind(JOY, &"joypad")  # 假的手把
	expect(Volume.percent == 100 and is_zero_approx(AudioServer.get_bus_volume_db(0)), "first run: full volume")

	get_tree().change_scene_to_file(HOME)
	await wait(0.3)
	var row := _row((get_tree().current_scene as MainMenu).buttons)
	if not expect(row != null, "the home menu has a volume row"):
		return
	row.grab_focus()
	await _key(KEY_LEFT)
	expect(Volume.percent == 90 and row.value.text == "90%", "left lowers it by a step")
	expect(row.has_focus(), "the row keeps focus")
	expect(_saved() == 90, "saved")
	expect(Volume._preview.playing, "plays a sound at the new level")
	var db := AudioServer.get_bus_volume_db(0)
	await _joy(JOY_BUTTON_DPAD_LEFT)
	expect(Volume.percent == 80 and AudioServer.get_bus_volume_db(0) < db, "gamepad d-pad lowers it too, and the Master bus follows")
	await _key(KEY_RIGHT)
	await _key(KEY_RIGHT)
	await _key(KEY_RIGHT)
	expect(Volume.percent == 100, "right stops at 100%")

	await _mouse(row, 0.7, &"press")
	expect(Volume.percent == 70, "clicking the bar sets it (%d)" % Volume.percent)
	await _mouse(row, 0.3, &"drag")
	expect(Volume.percent == 30 and _saved() == 100, "dragging changes it without saving yet (%d)" % Volume.percent)
	await _mouse(row, 0.3, &"release")
	expect(Volume.percent == 30 and _saved() == 30, "letting go saves it and does not mute")

	await _key(KEY_ENTER)
	expect(Volume.percent == 0 and AudioServer.is_bus_mute(0), "Enter mutes")
	await _key(KEY_ENTER)
	expect(Volume.percent == 30 and not AudioServer.is_bus_mute(0), "Enter again brings the old level back")

	Volume.percent = 100
	Volume.load_saved()
	expect(Volume.percent == 30, "the next start reads the saved level")

	get_tree().change_scene_to_file(RACE)
	await wait(1.0)
	var menu: PauseMenu = (get_tree().current_scene as Race).hud.pause_menu
	await _key(KEY_ESCAPE)
	row = _row(menu.buttons)
	if not expect(menu.visible and row != null, "the pause menu has a volume row"):
		return
	expect(row.value.text == "30%", "showing the same level")
	row.grab_focus()
	await _key(KEY_RIGHT)
	expect(Volume.percent == 40 and get_tree().paused, "right raises it while paused")
	await _joy(JOY_BUTTON_A)
	expect(Volume.percent == 0 and menu.visible, "gamepad A mutes and the menu stays open")
	get_tree().paused = false
