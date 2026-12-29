extends Node
## 拍比賽畫面的對照圖：車子沿賽道等速移動（不跑物理），在指定進度用指定視角存 PNG。
## 需要真的渲染器：
##   xvfb-run -s "-screen 0 1600x900x24" godot --fixed-fps 60 --rendering-driver vulkan --rendering-method forward_plus \
##     --resolution 1600x900 res://tests/visual_shots.tscn -- 輸出資料夾 賽道檔名 [畫質 0-2 或 -1] 視角:進度比例:km/h ...
## 例：-- /tmp/shots it-1922 -1 chase:0.98:0 chase:0.12:280 tcam:0.4:250

const MODES := {"chase": RaceCamera.Mode.CHASE, "cockpit": RaceCamera.Mode.COCKPIT, "tcam": RaceCamera.Mode.TCAM}
## 每張照片先跑幾幀，讓自動曝光、動態模糊與陰影穩定
const SETTLE := 6

var race: Race
var _progress := 0.0
var _speed := 0.0


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 4:
		push_error("用法：-- 輸出資料夾 賽道檔名 畫質 視角:進度:km/h ...")
		get_tree().quit(2)
		return
	GameState.selected_track = load("res://resources/tracks/%s.tres" % a[1])
	if has_node(^"/root/Graphics") and int(a[2]) >= 0:
		get_node(^"/root/Graphics").set("quality", int(a[2]))
	# 環境變數 LOOK：樣品外觀（見 scene_look.gd）；CLEAN=1：不顯示介面與煞車線
	var look := OS.get_environment("LOOK") if OS.has_environment("LOOK") else "now"
	SceneLook.before_race(look)
	race = (load("res://scenes/race.tscn") as PackedScene).instantiate()
	add_child(race)
	SceneLook.after_race(look, race)
	if OS.has_environment("CLEAN"):
		race.hud.toggle_visible()
		race.track.speed_line.visible = false
	race.car.set_physics_process(false)
	race.car.freeze = true
	DirAccess.make_dir_recursive_absolute(a[0])
	for i in range(3, a.size()):
		var s := a[i].split(":")
		_progress = float(s[1]) * race.track.geometry.length
		_speed = float(s[2]) / 3.6
		race.car.speed_kmh = float(s[2])
		race.car.forward_speed = _speed
		race.camera.mode = MODES[s[0]]
		_place()
		race.car.reset_physics_interpolation()
		race.camera.snap()
		var t0 := Time.get_ticks_msec()
		for k in SETTLE:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var file := "%s/%s_%s_%d.png" % [a[0], a[1], s[0], i - 2]
		get_viewport().get_texture().get_image().save_png(file)
		print("%s  %d ms/幀  %d 個物件  %d 萬個三角形" % [file, (Time.get_ticks_msec() - t0) / SETTLE,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 10000])
	get_tree().quit()


func _physics_process(delta: float) -> void:
	if race:
		_progress += _speed * delta
		_place()


func _place() -> void:
	race.car.global_transform = race.track.geometry.transform_at_progress(_progress, 0.0, 0.05)
