extends Check
## Headless 測試：比賽中的 ESC 暫停選單（鍵盤、手把、按鈕點擊、重新開始、回主選單）。
## 用法：godot --headless res://tests/pause_menu_check.tscn

const RACE := "res://scenes/race.tscn"
const JOY := 0


func _key(k: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
	await frames(2)


func _joy(button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = JOY
		ev.button_index = button
		ev.pressed = pressed
		ev.pressure = 1.0 if pressed else 0.0
		Input.parse_input_event(ev)
	await frames(2)


func _load_race() -> Node:
	get_tree().change_scene_to_file(RACE)
	await wait(1.0)
	return get_tree().current_scene


func _focused_text() -> String:
	var f := get_tree().root.gui_get_focus_owner()
	return (f as Button).text if f is Button else ""


func _run() -> void:
	survive_scene_changes()
	InputSetup.set_device_kind(JOY, &"joypad")  # 假的手把
	var race := await _load_race()
	expect(race is Race, "race scene loaded")
	var menu: PauseMenu = race.hud.pause_menu
	expect(not menu.visible, "menu hidden while driving")

	# 鍵盤：ESC 開啟、↓ 移動焦點、ESC 關閉
	await _key(KEY_ESCAPE)
	expect(get_tree().paused and menu.visible, "ESC pauses and opens the menu")
	await frames()
	expect(menu.buttons[0].has_focus(), "RESUME is focused on open (%s)" % _focused_text())
	await _key(KEY_DOWN)
	expect(menu.buttons[1].has_focus(), "↓ moves focus to RESTART (%s)" % _focused_text())
	await _key(KEY_UP)
	await _key(KEY_UP)
	expect(menu.buttons[-1].has_focus(), "↑ wraps around to MAIN MENU (%s)" % _focused_text())
	await _key(KEY_ESCAPE)
	expect(not get_tree().paused and not menu.visible, "ESC again resumes")

	# H 隱藏 HUD 時選單仍要顯示
	race.hud.toggle_visible()
	await _key(KEY_ESCAPE)
	expect(menu.is_visible_in_tree(), "menu shows even with HUD hidden")
	await _key(KEY_ESCAPE)
	expect(not race.hud.root.visible, "HUD stays hidden after resume when it was hidden before")
	race.hud.toggle_visible()
	await _key(KEY_ESCAPE)
	expect(not race.hud.root.visible, "HUD is hidden behind the menu")
	await _key(KEY_ESCAPE)
	expect(race.hud.root.visible, "HUD comes back after resume")

	# 手把：START 開啟、B 回到比賽（不再是直接跳回選單）
	await _joy(JOY_BUTTON_START)
	expect(get_tree().paused and menu.visible, "gamepad START opens the menu")
	await _joy(JOY_BUTTON_DPAD_DOWN)
	expect(menu.buttons[1].has_focus(), "gamepad d-pad moves focus (%s)" % _focused_text())
	await _joy(JOY_BUTTON_B)
	expect(not get_tree().paused and get_tree().current_scene == race, "gamepad B resumes instead of leaving the race")

	# 按鈕：繼續
	await _key(KEY_ESCAPE)
	menu.buttons[0].pressed.emit()
	await frames()
	expect(not get_tree().paused and not menu.visible, "RESUME button resumes")

	# 觸控：手指點「繼續」（觸控會被模擬成滑鼠點擊）
	await _key(KEY_ESCAPE)
	await frames()
	var b0: Button = menu.buttons[0]
	var at := get_viewport().get_final_transform() * b0.get_global_transform_with_canvas() * (b0.size * 0.5)
	for pressed in [true, false]:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = at
		t.pressed = pressed
		Input.parse_input_event(t)
		await frames()
	await frames()
	expect(not get_tree().paused and not menu.visible, "tapping RESUME on a touch screen resumes")

		# 語言切換按鈕
	var i18n := I18n
	var lang: String = i18n.lang
	await _key(KEY_ESCAPE)
	_button(menu, &"language").pressed.emit()
	await frames()
	expect(i18n.lang != lang and menu.visible, "language button switches language and keeps menu open")
	var zh_title: String = menu.title.text
	i18n.set_language(lang)
	expect(menu.title.text != zh_title, "menu text follows language")

	# 按鈕：重新開始 → 新的比賽場景、未暫停、起跑燈重新開始
	_button(menu, &"restart_requested").pressed.emit()
	await wait(1.0)
	expect(get_tree().current_scene is Race and get_tree().current_scene != race, "RESTART reloads the race scene")
	expect(not get_tree().paused, "not paused after restart")
	expect((get_tree().current_scene as Race).started, "start sequence runs again after restart")
	race = get_tree().current_scene

	# F5 在比賽中也能直接重來
	await _key(KEY_F5)
	await wait(1.0)
	expect(get_tree().current_scene is Race and get_tree().current_scene != race, "F5 restarts the race")
	race = get_tree().current_scene

	# 重置車輛
	menu = race.hud.pause_menu
	await _key(KEY_ESCAPE)
	_button(menu, &"reset_car_requested").pressed.emit()
	await frames()
	expect(not get_tree().paused, "RESET CAR resumes the race")

	# 回賽前設定
	await _key(KEY_ESCAPE)
	_button(menu, &"setup_requested").pressed.emit()
	await wait(0.5)
	expect(get_tree().current_scene and get_tree().current_scene.scene_file_path == Race.SETUP_SCENE and not get_tree().paused, "CHANGE CAR goes to pre-race setup")

	# 回主選單
	race = await _load_race()
	menu = race.hud.pause_menu
	await _key(KEY_ESCAPE)
	_button(menu, &"main_menu_requested").pressed.emit()
	await wait(0.5)
	expect(get_tree().current_scene and get_tree().current_scene.scene_file_path == Race.MAIN_MENU_SCENE and not get_tree().paused, "MAIN MENU goes to the home menu")


func _button(menu: PauseMenu, id: StringName) -> Button:
	for b in menu.buttons:
		if b.get_meta(&"id") == id:
			return b
	return null
