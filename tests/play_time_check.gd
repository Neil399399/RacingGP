extends Check
## Headless 測試：累計遊玩時數（累加、暫停時也算、切到背景不算、存檔與重讀、壞掉的存檔、首頁顯示）。
## 用法：godot --headless res://tests/play_time_check.tscn

const HOME := "res://scenes/menu/main_menu.tscn"


func _file() -> String:
	return SaveFolder.file(PlayTime.SAVE_FILE)


func _saved() -> float:
	var cfg := ConfigFile.new()
	cfg.load(_file())
	return cfg.get_value("play_time", "seconds", -1.0)


## 和重新開遊戲一樣：下次用到時從檔案讀。
func _restart_with(value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("play_time", "seconds", value)
	cfg.save(_file())
	PlayTime._loaded_path = ""


func _run() -> void:
	survive_scene_changes()
	expect(PlayTime.seconds < 5.0, "first run: starts from zero")

	var before: float = PlayTime.seconds
	await wait(0.5)
	expect(PlayTime.seconds - before > 0.4, "time adds up while the game is open")
	get_tree().paused = true
	before = PlayTime.seconds
	await wait(0.5)
	get_tree().paused = false
	expect(PlayTime.seconds - before > 0.4, "the pause menu counts")

	get_tree().root.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	before = PlayTime.seconds
	expect(is_equal_approx(_saved(), before), "leaving the window saves")
	await wait(0.5)
	expect(PlayTime.seconds == before, "time in the background does not count")
	# 之後視窗都留在背景，時數只會因為 add() 改變

	PlayTime.add(3600.0)
	expect(is_equal_approx(PlayTime.seconds - before, PlayTime.MAX_STEP), "waking up from sleep does not add the time asleep")
	for i in 6:
		PlayTime.add(10.0)
	expect(_saved() >= before + PlayTime.SAVE_EVERY, "saves by itself every minute")

	_restart_with(3599.0)
	expect(PlayTime.seconds == 3599.0, "continues from the saved time")
	expect(PlayTime.text() == "59 min", "under an hour: minutes only")
	PlayTime.add(1.0)
	expect(PlayTime.text() == "1 h 0 min", "one hour")
	_restart_with("broken")
	expect(PlayTime.seconds == 0.0, "a broken save starts from zero")

	_restart_with(45296.0)
	get_tree().change_scene_to_file(HOME)
	await wait(0.3)
	var label := (get_tree().current_scene as MainMenu).play_time
	expect(label.text == "PLAY TIME  12 h 34 min", "the home menu shows it")
	I18n.set_language(I18n.ZH_TW)
	await frames(2)
	expect(label.text == "遊玩時數  12 小時 34 分", "in Chinese too")
	for i in 6:
		PlayTime.add(10.0)
	await frames(2)
	expect(label.text == "遊玩時數  12 小時 35 分", "and keeps counting while the menu is open")
