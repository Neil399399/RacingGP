extends Check
## Headless 測試：首頁選單（操作、切換場景、返回）與影片背景（沒影片時輪播、有影片時循環播放並填滿畫面）。
## 用法：godot --headless res://tests/main_menu_check.tscn

const HOME := "res://scenes/menu/main_menu.tscn"
const CLIP := "res://tests/data/menu_clip.ogv"  # 1.5 秒、16:9
const CLIP_SECONDS := 1.5


func _key(k: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await frames()
	await frames()


func _scene_path() -> String:
	return get_tree().current_scene.scene_file_path if get_tree().current_scene else ""


func _focused_id() -> StringName:
	var f := get_viewport().gui_get_focus_owner()
	return f.get_meta(&"id", &"") if f else &""


func _run() -> void:
	survive_scene_changes()
	expect(ProjectSettings.get_setting("application/run/main_scene") == HOME, "the game starts on the home menu")
	get_tree().change_scene_to_file(HOME)
	await wait(0.3)
	var home := get_tree().current_scene as MainMenu
	expect(home != null and _focused_id() == &"start", "START RACE has focus")

	var mm := InputEventMouseMotion.new()
	mm.position = home.buttons[7].get_global_rect().get_center()
	mm.global_position = mm.position
	mm.relative = Vector2(5, 0)
	get_viewport().push_input(mm, true)
	await frames()
	expect(_focused_id() == &"language", "moving the mouse over a button selects it")
	home.buttons[0].grab_focus()

	await _key(KEY_DOWN)
	expect(_focused_id() == &"career", "down moves to CAREER")
	await _key(KEY_DOWN)
	expect(_focused_id() == &"split", "down again moves to SPLIT SCREEN")
	await _key(KEY_DOWN)
	expect(_focused_id() == &"online", "then to ONLINE RACE")
	await _key(KEY_DOWN)
	expect(_focused_id() == &"leaderboard", "then to ONLINE LEADERBOARD")
	await _key(KEY_DOWN)
	expect(_focused_id() == &"controllers", "and then to CONTROLLERS")
	await _key(KEY_ENTER)
	expect(InputSetup.is_controller_setup_open(), "CONTROLLERS opens the controller setup")
	await _key(KEY_ESCAPE)
	await wait(0.1)
	expect(not InputSetup.is_controller_setup_open() and _scene_path() == HOME, "Esc closes it and stays on the home menu")
	expect(_focused_id() != &"", "a menu button has focus again")

	var lang: String = I18n.lang
	I18n.set_language(I18n.ZH_TW)
	expect(home.buttons[0].text == "開始比賽", "Chinese label")
	I18n.set_language(I18n.EN)
	expect(home.buttons[0].text == "START RACE", "English label")
	I18n.set_language(lang)

	home.buttons[0].grab_focus()
	await _key(KEY_ENTER)
	await wait(0.3)
	expect(_scene_path() == MainMenu.TRACK_SELECT_SCENE, "START RACE goes to track select (one screen forward, not two)")
	await _key(KEY_ESCAPE)
	await wait(0.3)
	expect(_scene_path() == HOME, "Esc on track select returns to the home menu")

	await _check_background()


func _check_background() -> void:
	var bg := MenuBackground.new()
	bg.video_path = "res://no_such_video.ogv"
	add_child(bg)
	await wait(0.3)
	expect(not bg.is_video_showing(), "no video: shows the stills")
	bg.queue_free()

	bg = MenuBackground.new()
	bg.video_path = CLIP
	add_child(bg)
	await wait(0.6)
	expect(bg.is_video_showing(), "video: replaces the stills")
	for s in [Vector2(1600, 900), Vector2(1024, 768), Vector2(2400, 1000)]:
		bg.size = s
		await frames()
		var r := Rect2(bg.video.position, bg.video.size)
		expect(r.grow(0.5).encloses(Rect2(Vector2.ZERO, s)) and absf(r.size.aspect() - 16.0 / 9.0) < 0.01,
			"video covers %dx%d without stretching" % [s.x, s.y])
	await wait(CLIP_SECONDS + 0.5)
	expect(bg.video.is_playing(), "video loops")
	bg.queue_free()
