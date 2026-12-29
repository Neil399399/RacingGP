extends Node
## 比較各種外觀（scene_look.gd）的每幀時間：車子停在幾個固定位置，座艙視角，不顯示介面。
## 用法：LOOK=now|dry|wet|wet_ssr godot ... res://tests/look_bench.tscn -- 賽道檔名 畫質 每處幀數
const SPOTS: Array[float] = [0.05, 0.47, 0.75]


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var look := OS.get_environment("LOOK")
	GameState.selected_track = load("res://resources/tracks/%s.tres" % a[0])
	Graphics.quality = int(a[1])
	SceneLook.before_race(look)
	var race := (load("res://scenes/race.tscn") as PackedScene).instantiate() as Race
	add_child(race)
	SceneLook.after_race(look, race)
	race.car.set_physics_process(false)
	race.car.freeze = true
	race.hud.visible = false
	race.camera.mode = RaceCamera.Mode.COCKPIT
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var out: Array[String] = []
	var frames := int(a[2])
	for s in SPOTS:
		race.car.global_transform = race.track.geometry.transform_at_progress(s * race.track.geometry.length, 0.0, 0.05)
		race.car.reset_physics_interpolation()
		race.camera.snap()
		for k in 5:
			await RenderingServer.frame_post_draw
		var times: Array[float] = []
		for k in frames:
			var t := Time.get_ticks_usec()
			await RenderingServer.frame_post_draw
			times.append((Time.get_ticks_usec() - t) / 1000.0)
		times.sort()
		out.append("%.1f ms (gpu %.2f, draw %d)" % [times[frames / 2], RenderingServer.viewport_get_measured_render_time_gpu(vp),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	print("BENCH %s q%s  %s" % [look, a[1], "  |  ".join(out)])
	get_tree().quit()
