extends Node
## Headless 測試：比賽中的 ESC 暫停選單（鍵盤、手把、按鈕點擊、重新開始、回主選單）。
## 用法：godot --headless res://tests/pause_menu_check.tscn

const RACE := "res://scenes/race.tscn"
const JOY := 0

var _fail := 0


func _ready() -> void:
	_start.call_deferred()


## 測試節點自己留在 root 底下，把「目前場景」換成一個空節點，
## 之後切換 / 重新載入場景時就不會把測試一起釋放掉。
func _start() -> void:
	var placeholder := Node.new()
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder
	_run()


func _check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		_fail += 1


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout


func _key(k: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame


func _joy(button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = JOY
		ev.button_index = button
		ev.pressed = pressed
		ev.pressure = 1.0 if pressed else 0.0
		Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame


func _load_race() -> Node:
	get_tree().change_scene_to_file(RACE)
	await _wait(1.0)
	return get_tree().current_scene


func _focused_text() -> String:
	var f := get_tree().root.gui_get_focus_owner()
	return (f as Button).text if f is Button else ""


func _run() -> void:
	InputSetup.set_device_kind(JOY, &"joypad")  # 假的手把
	var race := await _load_race()
	_check(race is Race, "race scene loaded")
	var menu: PauseMenu = race.hud.pause_menu
	_check(not menu.visible, "menu hidden while driving")

	# 鍵盤：ESC 開啟、↓ 移動焦點、ESC 關閉
	await _key(KEY_ESCAPE)
	_check(get_tree().paused and menu.visible, "ESC pauses and opens the menu")
	await get_tree().process_frame
	_check(menu.buttons[0].has_focus(), "RESUME is focused on open (%s)" % _focused_text())
	await _key(KEY_DOWN)
	_check(menu.buttons[1].has_focus(), "↓ moves focus to RESTART (%s)" % _focused_text())
	await _key(KEY_UP)
	await _key(KEY_UP)
	_check(menu.buttons[-1].has_focus(), "↑ wraps around to MAIN MENU (%s)" % _focused_text())
	await _key(KEY_ESCAPE)
	_check(not get_tree().paused and not menu.visible, "ESC again resumes")

	# H 隱藏 HUD 時選單仍要顯示
	race.hud.toggle_visible()
	await _key(KEY_ESCAPE)
	_check(menu.is_visible_in_tree(), "menu shows even with HUD hidden")
	await _key(KEY_ESCAPE)
	_check(not race.hud.root.visible, "HUD stays hidden after resume when it was hidden before")
	race.hud.toggle_visible()
	await _key(KEY_ESCAPE)
	_check(not race.hud.root.visible, "HUD is hidden behind the menu")
	await _key(KEY_ESCAPE)
	_check(race.hud.root.visible, "HUD comes back after resume")

	# 手把：START 開啟、B 回到比賽（不再是直接跳回選單）
	await _joy(JOY_BUTTON_START)
	_check(get_tree().paused and menu.visible, "gamepad START opens the menu")
	await _joy(JOY_BUTTON_DPAD_DOWN)
	_check(menu.buttons[1].has_focus(), "gamepad d-pad moves focus (%s)" % _focused_text())
	await _joy(JOY_BUTTON_B)
	_check(not get_tree().paused and get_tree().current_scene == race, "gamepad B resumes instead of leaving the race")

	# 按鈕：繼續
	await _key(KEY_ESCAPE)
	menu.buttons[0].pressed.emit()
	await get_tree().process_frame
	_check(not get_tree().paused and not menu.visible, "RESUME button resumes")

	# 觸控：手指點「繼續」（觸控會被模擬成滑鼠點擊）
	await _key(KEY_ESCAPE)
	await get_tree().process_frame
	var b0: Button = menu.buttons[0]
	var at := get_viewport().get_final_transform() * b0.get_global_transform_with_canvas() * (b0.size * 0.5)
	for pressed in [true, false]:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = at
		t.pressed = pressed
		Input.parse_input_event(t)
		await get_tree().process_frame
	await get_tree().process_frame
	_check(not get_tree().paused and not menu.visible, "tapping RESUME on a touch screen resumes")

		# 語言切換按鈕
	var i18n := I18n
	var lang: String = i18n.lang
	await _key(KEY_ESCAPE)
	_button(menu, &"language").pressed.emit()
	await get_tree().process_frame
	_check(i18n.lang != lang and menu.visible, "language button switches language and keeps menu open")
	var zh_title: String = menu.title.text
	i18n.set_language(lang)
	_check(menu.title.text != zh_title, "menu text follows language")

	# 按鈕：重新開始 → 新的比賽場景、未暫停、起跑燈重新開始
	_button(menu, &"restart_requested").pressed.emit()
	await _wait(1.0)
	_check(get_tree().current_scene is Race and get_tree().current_scene != race, "RESTART reloads the race scene")
	_check(not get_tree().paused, "not paused after restart")
	_check((get_tree().current_scene as Race).started, "start sequence runs again after restart")
	race = get_tree().current_scene

	# F5 在比賽中也能直接重來
	await _key(KEY_F5)
	await _wait(1.0)
	_check(get_tree().current_scene is Race and get_tree().current_scene != race, "F5 restarts the race")
	race = get_tree().current_scene

	# 重置車輛
	menu = race.hud.pause_menu
	await _key(KEY_ESCAPE)
	_button(menu, &"reset_car_requested").pressed.emit()
	await get_tree().process_frame
	_check(not get_tree().paused, "RESET CAR resumes the race")

	# 回賽前設定
	await _key(KEY_ESCAPE)
	_button(menu, &"setup_requested").pressed.emit()
	await _wait(0.5)
	_check(get_tree().current_scene and get_tree().current_scene.scene_file_path == Race.SETUP_SCENE and not get_tree().paused, "CHANGE CAR goes to pre-race setup")

	# 回主選單
	race = await _load_race()
	menu = race.hud.pause_menu
	await _key(KEY_ESCAPE)
	_button(menu, &"main_menu_requested").pressed.emit()
	await _wait(0.5)
	_check(get_tree().current_scene and get_tree().current_scene.scene_file_path == Race.MAIN_MENU_SCENE and not get_tree().paused, "MAIN MENU goes to the home menu")

	print("ALL PASS" if _fail == 0 else "%d FAILED" % _fail)
	get_tree().quit(0 if _fail == 0 else 1)


func _button(menu: PauseMenu, id: StringName) -> Button:
	for b in menu.buttons:
		if b.get_meta(&"id") == id:
			return b
	return null
