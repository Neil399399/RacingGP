extends Check
## Headless 測試：賽前音樂在首頁 → 選賽道 → 選車 → 載入之間不中斷，比賽開始時淡出，回首頁重新播放。
## 用法：godot --headless res://tests/menu_music_check.tscn

const CLIP := "res://tests/data/menu_music.ogg"  # 1 秒的測試音
const HOME := "res://scenes/menu/main_menu.tscn"
const TRACK := "res://scenes/menu/track_select.tscn"
const CAR := "res://scenes/menu/car_select.tscn"
const RACE_SETUP := "res://scenes/menu/race_setup.tscn"
const CAREER_SETUP := "res://scenes/menu/career_setup.tscn"
const SPLIT_SEATS := "res://scenes/menu/split_seats.tscn"
const LOADING := "res://scenes/loading.tscn"


func _open(path: String) -> void:
	get_tree().change_scene_to_file(path)
	await wait(0.5)


func _copy_clip(to: String) -> void:
	FileAccess.open(to, FileAccess.WRITE).store_buffer(FileAccess.get_file_as_bytes(CLIP))


func _run() -> void:
	survive_scene_changes()
	var music := DirAccess.create_temp("racinggp-music")
	var folder := music.get_current_dir()
	MenuMusic.folder = folder
	await _open(HOME)
	expect(MenuMusic.player.playing and MenuMusic.track in MenuMusic.BUILT_IN, "no player file: plays the built-in theme")
	expect(MenuMusic.player.stream.get(&"loop") == (MenuMusic.BUILT_IN.size() == 1), "a single built-in theme loops")
	MenuMusic.stop()
	await wait(MenuMusic.FADE_OUT + 0.3)

	# 壞掉的檔案要跳過，兩首好的輪流播
	FileAccess.open(folder.path_join("menu_music_0.ogg"), FileAccess.WRITE).store_string("not music")
	_copy_clip(folder.path_join("menu_music_1.ogg"))
	_copy_clip(folder.path_join("menu_music_2.ogg"))
	await _open(HOME)
	var first := MenuMusic.track.get_file()
	await wait(1.0)
	var second := MenuMusic.track.get_file()
	await wait(1.0)
	expect([first, second, MenuMusic.track.get_file()] == ["menu_music_1.ogg", "menu_music_2.ogg", "menu_music_1.ogg"]
		or [first, second, MenuMusic.track.get_file()] == ["menu_music_2.ogg", "menu_music_1.ogg", "menu_music_2.ogg"],
		"several player files take turns, a broken one is skipped")
	MenuMusic.stop()
	await wait(MenuMusic.FADE_OUT + 0.3)

	for file in ["menu_music_0.ogg", "menu_music_2.ogg"]:
		music.remove(file)
	await _open(HOME)
	expect(MenuMusic.player.playing and MenuMusic.track.get_file() == "menu_music_1.ogg", "player file replaces the built-in theme")
	var playback := MenuMusic.player.get_stream_playback()
	for path in [CAREER_SETUP, TRACK, SPLIT_SEATS, CAR, RACE_SETUP, LOADING]:
		await _open(path)
		expect(MenuMusic.player.playing and MenuMusic.player.get_stream_playback() == playback,
			"keeps playing without a restart: " + path.get_file())

	var loading := get_tree().current_scene
	for i in 600:
		if loading._phase >= loading.Phase.READY:
			break
		await wait(0.2)
	expect(loading._phase == loading.Phase.READY and MenuMusic.player.playing
		and MenuMusic.player.volume_db == MenuMusic.VOLUME_DB, "still playing at PRESS ANY KEY")
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.pressed = true
	Input.parse_input_event(ev)
	await wait(0.3)
	expect(get_tree().current_scene is Race, "race started")
	await wait(MenuMusic.FADE_OUT + 0.5)
	expect(not MenuMusic.player.playing, "faded out and stopped at the race start")

	(get_tree().current_scene as Race).restart()
	await wait(1.5)
	expect(not MenuMusic.player.playing, "restarting the race stays silent")
	(get_tree().current_scene as Race).go_to_race_setup()
	await wait(0.5)
	expect(MenuMusic.player.playing, "plays again when leaving the race for race setup")
	MenuMusic.stop()
	await wait(MenuMusic.FADE_OUT + 0.3)
	get_tree().change_scene_to_file(HOME)
	await wait(0.5)
	expect(MenuMusic.player.playing, "plays again back on the home menu")
	MenuMusic.stop()
	await wait(0.3)
	MenuMusic.play()
	await wait(MenuMusic.FADE_OUT + 0.3)
	expect(MenuMusic.player.playing and MenuMusic.player.volume_db == MenuMusic.VOLUME_DB, "play() cancels a fade")

	# 分割畫面的比賽是另一個場景，也要停
	get_tree().change_scene_to_file(SplitRace.SCENE)
	await wait(MenuMusic.FADE_OUT + 1.5)
	expect(get_tree().current_scene is SplitRace and not MenuMusic.player.playing, "stops at a split-screen race")
