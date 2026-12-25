extends Check
## 檢查畫質設定：切換與存檔、套用到比賽場景、跑不動時自動降級、玩家自選後不再降級。
## 用法：godot --headless res://tests/graphics_check.tscn


func _run() -> void:
	expect(Graphics.supports_effects(), "forward+ supports all levels")
	GameState.selected_track = load("res://resources/tracks/sg-2008.tres")
	Graphics.user_chosen = false
	Graphics.quality = Graphics.Quality.HIGH
	var race := (load("res://scenes/race.tscn") as PackedScene).instantiate() as Race
	add_child(race)
	race.set_process(false)
	var env := (race.get_node("WorldEnvironment") as WorldEnvironment).environment
	var lamps := get_tree().get_nodes_in_group(TrackEnvironment.FLOODLIGHT_GROUP)
	expect(lamps.size() > 50 and lamps[0].visible, "night race: %d floodlights on" % lamps.size())
	expect(env.ssao_enabled and env.ssil_enabled and race._motion_blur.enabled, "HIGH: all effects on")
	_slow(race)
	expect(Graphics.quality == Graphics.Quality.HIGH, "no step down before the race starts")
	race.started = true
	_slow(race)
	expect(Graphics.quality == Graphics.Quality.MEDIUM and env.ssao_enabled and not env.ssil_enabled, "20 fps: HIGH -> BALANCED")
	_slow(race)
	expect(Graphics.quality == Graphics.Quality.LOW and not env.ssao_enabled and not race._motion_blur.enabled and not lamps[0].visible, "20 fps: BALANCED -> LOW, effects off")
	Graphics.cycle()
	Graphics.cycle()
	_slow(race)
	expect(Graphics.quality == Graphics.Quality.HIGH, "a level the player picked is kept")
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(Graphics.SAVE_FILE))
	expect(cfg.get_value("graphics", "quality") == Graphics.Quality.HIGH, "choice saved")
	race.free()
	Graphics.cycle()
	expect(Graphics.quality == Graphics.Quality.LOW, "cycle wraps after the race scene is gone")
	_check_grass_follows_quality()


func _check_grass_follows_quality() -> void:
	GameState.selected_track = load("res://resources/tracks/it-1922.tres")
	var race := (load("res://scenes/race.tscn") as PackedScene).instantiate() as Race
	add_child(race)
	race.set_process(false)
	var grass := race.track.get_node(^"Generated/Environment/Grass") as Node3D
	expect(not grass.visible, "LOW: no grass blades")
	expect(not _leaf_edges_smoothed(race.track), "LOW: leaf edges are not smoothed")
	Graphics.quality = Graphics.Quality.MEDIUM
	expect(grass.visible, "BALANCED: grass blades on")
	expect(_leaf_edges_smoothed(race.track), "BALANCED: leaf edges are smoothed")
	Graphics.quality = Graphics.Quality.LOW
	expect(not grass.visible and not _leaf_edges_smoothed(race.track), "back to LOW: both off again")
	race.free()


func _leaf_edges_smoothed(track: Track) -> bool:
	var trees := track.get_node(^"Generated/Environment").find_children("Trees*", "MultiMeshInstance3D", false, false)
	var smoothed := trees.filter(func(t: MultiMeshInstance3D) -> bool:
		return (t.multimesh.mesh.surface_get_material(1) as ShaderMaterial).shader.code.contains("alpha_to_coverage"))
	return not trees.is_empty() and smoothed.size() == trees.size()


## 模擬 4 秒多的 20 fps。
func _slow(race: Race) -> void:
	for i in 85:
		race._watch_frame_rate(0.05)
