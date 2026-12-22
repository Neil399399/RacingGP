extends Node
## 檢查畫質設定：切換與存檔、套用到比賽場景、跑不動時自動降級、玩家自選後不再降級。
## 用法：godot --headless res://tests/graphics_check.tscn

var _ok := true


func _ready() -> void:
	# 測試會寫入設定檔，先備份、結束時還原
	var path: String = Graphics.SAVE_PATH
	var had := FileAccess.file_exists(path)
	var backup := FileAccess.get_file_as_bytes(path) if had else PackedByteArray()
	await _run()
	if had:
		FileAccess.open(path, FileAccess.WRITE).store_buffer(backup)
	else:
		DirAccess.remove_absolute(path)
	print("GRAPHICS CHECK: ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)


func _run() -> void:
	_check(Graphics.supports_effects(), "forward+ supports all levels")
	GameState.selected_track = load("res://resources/tracks/sg-2008.tres")
	Graphics.user_chosen = false
	Graphics.quality = Graphics.Quality.HIGH
	var race := (load("res://scenes/race.tscn") as PackedScene).instantiate() as Race
	add_child(race)
	race.set_process(false)
	var env := (race.get_node("WorldEnvironment") as WorldEnvironment).environment
	var lamps := get_tree().get_nodes_in_group(TrackEnvironment.FLOODLIGHT_GROUP)
	_check(lamps.size() > 50 and lamps[0].visible, "night race: %d floodlights on" % lamps.size())
	_check(env.ssao_enabled and env.ssil_enabled and race._motion_blur.enabled, "HIGH: all effects on")
	_slow(race)
	_check(Graphics.quality == Graphics.Quality.HIGH, "no step down before the race starts")
	race.started = true
	_slow(race)
	_check(Graphics.quality == Graphics.Quality.MEDIUM and env.ssao_enabled and not env.ssil_enabled, "20 fps: HIGH -> BALANCED")
	_slow(race)
	_check(Graphics.quality == Graphics.Quality.LOW and not env.ssao_enabled and not race._motion_blur.enabled and not lamps[0].visible, "20 fps: BALANCED -> LOW, effects off")
	Graphics.cycle()
	Graphics.cycle()
	_slow(race)
	_check(Graphics.quality == Graphics.Quality.HIGH, "a level the player picked is kept")
	var cfg := ConfigFile.new()
	cfg.load(Graphics.SAVE_PATH)
	_check(cfg.get_value("graphics", "quality") == Graphics.Quality.HIGH, "choice saved")
	race.free()
	Graphics.cycle()
	_check(Graphics.quality == Graphics.Quality.LOW, "cycle wraps after the race scene is gone")


## 模擬 4 秒多的 20 fps。
func _slow(race: Race) -> void:
	for i in 85:
		race._watch_frame_rate(0.05)


func _check(cond: bool, label: String) -> void:
	print(("  ok   " if cond else "  FAIL ") + label)
	_ok = _ok and cond
