extends Node
## Headless 測試：賽前音樂在首頁 → 選賽道 → 選車 → 載入之間不中斷，比賽開始時淡出，回首頁重新播放。
## 用法：godot --headless res://tests/menu_music_check.tscn [-- <mp3 / ogg 路徑>]
## 沒給檔案時使用 tests/data/menu_music.ogg（1 秒的測試音）。

const HOME := "res://scenes/menu/main_menu.tscn"
const TRACK := "res://scenes/menu/track_select.tscn"
const CAR := "res://scenes/menu/car_select.tscn"
const RACE_SETUP := "res://scenes/menu/race_setup.tscn"
const LOADING := "res://scenes/loading.tscn"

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
	await get_tree().create_timer(sec, true, false, true).timeout


func _open(path: String) -> void:
	get_tree().change_scene_to_file(path)
	await _wait(0.5)


func _run() -> void:
	MenuMusic.paths = ["user://no_such_music.mp3"] as Array[String]
	await _open(HOME)
	_check(MenuMusic.player.playing and MenuMusic.player.stream.resource_path == MenuMusic.BUILT_IN
		and MenuMusic.player.stream.get(&"loop"), "no player file: loops the built-in theme")
	MenuMusic.stop()
	await _wait(MenuMusic.FADE_OUT + 0.3)

	var args := OS.get_cmdline_user_args()
	var file := args[0] if args.size() > 0 else ProjectSettings.globalize_path("res://tests/data/menu_music.ogg")
	MenuMusic.paths = [file] as Array[String]
	await _open(HOME)
	_check(MenuMusic.player.playing and MenuMusic.player.stream.resource_path != MenuMusic.BUILT_IN, "player file replaces the built-in theme")
	print("      length %.1f s" % MenuMusic.player.stream.get_length())
	var playback := MenuMusic.player.get_stream_playback()
	for path in [TRACK, CAR, RACE_SETUP, LOADING]:
		await _open(path)
		_check(MenuMusic.player.playing and MenuMusic.player.get_stream_playback() == playback,
			"keeps playing without a restart: " + path.get_file())

	var loading := get_tree().current_scene
	for i in 600:
		if loading._phase >= loading.Phase.READY:
			break
		await _wait(0.2)
	_check(loading._phase == loading.Phase.READY and MenuMusic.player.playing
		and MenuMusic.player.volume_db == MenuMusic.VOLUME_DB, "still playing at PRESS ANY KEY")
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.pressed = true
	Input.parse_input_event(ev)
	await _wait(0.3)
	_check(get_tree().current_scene is Race, "race started")
	await _wait(MenuMusic.FADE_OUT + 0.5)
	_check(not MenuMusic.player.playing, "faded out and stopped at the race start")

	(get_tree().current_scene as Race).restart()
	await _wait(1.5)
	_check(not MenuMusic.player.playing, "restarting the race stays silent")
	(get_tree().current_scene as Race).go_to_race_setup()
	await _wait(0.5)
	_check(MenuMusic.player.playing, "plays again when leaving the race for race setup")
	MenuMusic.stop()
	await _wait(MenuMusic.FADE_OUT + 0.3)
	get_tree().change_scene_to_file(HOME)
	await _wait(0.5)
	_check(MenuMusic.player.playing, "plays again back on the home menu")
	MenuMusic.stop()
	await _wait(0.3)
	MenuMusic.play()
	await _wait(MenuMusic.FADE_OUT + 0.3)
	_check(MenuMusic.player.playing and MenuMusic.player.volume_db == MenuMusic.VOLUME_DB, "play() cancels a fade")

	print("ALL PASS" if _fail == 0 else "%d FAILED" % _fail)
	get_tree().quit(0 if _fail == 0 else 1)
