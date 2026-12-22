extends Node
## Headless 測試：首頁選單（操作、切換場景、返回）與影片背景（沒影片時輪播、有影片時循環播放並填滿畫面）。
## 用法：godot --headless res://tests/main_menu_check.tscn

const HOME := "res://scenes/menu/main_menu.tscn"
const CLIP := "res://tests/data/menu_clip.ogv"  # 1.5 秒、16:9
const CLIP_SECONDS := 1.5

var _fail := 0


func _ready() -> void:
	_start.call_deferred()


## 測試節點留在 root 底下，切換場景時才不會被釋放（同 pause_menu_check）。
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
	await get_tree().create_timer(sec).timeout


func _key(k: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await get_tree().process_frame
	await get_tree().process_frame


func _scene_path() -> String:
	return get_tree().current_scene.scene_file_path if get_tree().current_scene else ""


func _focused_id() -> StringName:
	var f := get_viewport().gui_get_focus_owner()
	return f.get_meta(&"id", &"") if f else &""


func _run() -> void:
	_check(ProjectSettings.get_setting("application/run/main_scene") == HOME, "the game starts on the home menu")
	get_tree().change_scene_to_file(HOME)
	await _wait(0.3)
	var home := get_tree().current_scene as MainMenu
	_check(home != null and _focused_id() == &"start", "START RACE has focus")

	var mm := InputEventMouseMotion.new()
	mm.position = home.buttons[2].get_global_rect().get_center()
	mm.global_position = mm.position
	mm.relative = Vector2(5, 0)
	get_viewport().push_input(mm, true)
	await get_tree().process_frame
	_check(_focused_id() == &"language", "moving the mouse over a button selects it")
	home.buttons[0].grab_focus()

	await _key(KEY_DOWN)
	_check(_focused_id() == &"controllers", "down moves to CONTROLLERS")
	await _key(KEY_ENTER)
	_check(InputSetup.is_controller_setup_open(), "CONTROLLERS opens the controller setup")
	await _key(KEY_ESCAPE)
	await _wait(0.1)
	_check(not InputSetup.is_controller_setup_open() and _scene_path() == HOME, "Esc closes it and stays on the home menu")
	_check(_focused_id() != &"", "a menu button has focus again")

	var lang: String = I18n.lang
	I18n.set_language(I18n.ZH_TW)
	_check(home.buttons[0].text == "開始比賽", "Chinese label")
	I18n.set_language(I18n.EN)
	_check(home.buttons[0].text == "START RACE", "English label")
	I18n.set_language(lang)

	home.buttons[0].grab_focus()
	await _key(KEY_ENTER)
	await _wait(0.3)
	_check(_scene_path() == MainMenu.TRACK_SELECT_SCENE, "START RACE goes to track select (one screen forward, not two)")
	await _key(KEY_ESCAPE)
	await _wait(0.3)
	_check(_scene_path() == HOME, "Esc on track select returns to the home menu")

	await _check_background()

	print("ALL PASS" if _fail == 0 else "%d FAILED" % _fail)
	get_tree().quit(0 if _fail == 0 else 1)


func _check_background() -> void:
	var bg := MenuBackground.new()
	bg.video_path = "res://no_such_video.ogv"
	add_child(bg)
	await _wait(0.3)
	_check(not bg.is_video_showing(), "no video: shows the stills")
	bg.queue_free()

	bg = MenuBackground.new()
	bg.video_path = CLIP
	add_child(bg)
	await _wait(0.6)
	_check(bg.is_video_showing(), "video: replaces the stills")
	for s in [Vector2(1600, 900), Vector2(1024, 768), Vector2(2400, 1000)]:
		bg.size = s
		await get_tree().process_frame
		var r := Rect2(bg.video.position, bg.video.size)
		_check(r.grow(0.5).encloses(Rect2(Vector2.ZERO, s)) and absf(r.size.aspect() - 16.0 / 9.0) < 0.01,
			"video covers %dx%d without stretching" % [s.x, s.y])
	await _wait(CLIP_SECONDS + 0.5)
	_check(bg.video.is_playing(), "video loops")
	bg.queue_free()
