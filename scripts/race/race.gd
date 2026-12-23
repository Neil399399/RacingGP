class_name Race
extends Node3D
## 比賽場景控制：發車格、倒數、視角 / 驅動切換、重置、暫停、死區調整。
## 由 Loading 場景載入並在預熱完成後呼叫 begin()；
## 若直接執行本場景（F6），會自動開始。

@onready var track: Track = $Track
@onready var car: CarController = $Car
@onready var camera: RaceCamera = $RaceCamera
@onready var timer: LapTimer = $LapTimer
@onready var hud: Hud = $Hud

## 發車格位（0 = 桿位）
@export_range(0, 21) var grid_position := 0

const MAIN_MENU_SCENE := "res://scenes/menu/main_menu.tscn"
const SETUP_SCENE := "res://scenes/menu/car_select.tscn"
const RACE_SETUP_SCENE := "res://scenes/menu/race_setup.tscn"

var started := false
## 名次、圈數與 AI 對手；單人練習時為 null
var director: RaceDirector
var settings: RaceSettings
var player_driver := PlayerDriver.new()
## 這場是生涯賽季的第幾站（0 起算）
var _career_round := 0
var _motion_blur: MotionBlur
var _slow_time := 0.0
var _slow_frames := 0
## 視窗在背景時系統會限制幀率，不列入計算
var _window_focused := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # 讓暫停鍵在暫停時仍可用
	for n in [track, car, camera, timer, hud]:
		n.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	car.freeze = true
	car.controls_enabled = false
	car.driver = player_driver
	_apply_garage_choice()
	settings = GameState.race_settings
	_apply_lighting(track.def)
	_apply_graphics()
	Graphics.changed.connect(_apply_graphics.unbind(1))
	if settings.is_race():
		_setup_race()
	_place_on_grid()
	timer.setup(track, car)
	var guard := car.get_node(^"BoundsGuard") as BoundsGuard
	guard.setup(track)
	guard.contained.connect(_on_car_contained)
	_load_lap_records()
	hud.bind(car, timer, camera)
	if director:
		hud.bind_race(director)
		director.final_lap.connect(func(): hud.toast(I18n.t("FINAL LAP")))
		director.entry_finished.connect(_on_entry_finished)
	var rumble := GamepadRumble.new(car, player_driver)
	rumble.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(rumble)
	_connect_pause_menu()
	if TouchControls.wanted():
		var touch := TouchControls.new()
		touch.name = "TouchControls"
		touch.bind(car, hud)
		player_driver.add_device(touch.device)
		add_child(touch)
	if get_tree().current_scene == self:
		begin.call_deferred()


## 套用賽前選單選到的車款、輪胎與驅動方式。
func _apply_garage_choice() -> void:
	var car_def := GameState.get_selected_car()
	if car_def:
		car.apply_setup(car_def.setup)
		car.set_livery(car_def.livery)
		var model_loader := car.get_node_or_null("ExternalModel") as CarModelLoader
		if model_loader:
			model_loader.load_model(car_def.model_path, car_def.model_yaw_degrees)
			model_loader.set_tyre(GameState.get_selected_tyre())
	car.ambient_temp_c = track_temperature(track.def)
	car.set_tyre(GameState.get_selected_tyre())
	if car.setup.drivetrain != GameState.drivetrain:
		car.toggle_drivetrain()
	if track.speed_line:
		track.speed_line.set_car(car.setup, car.tyre_grip_coef())


## 煞車參考線依目前車速與輪胎狀態變色。
func _process(delta: float) -> void:
	if track.speed_line:
		track.speed_line.update_car(car.forward_speed, car.tyre_condition())
	if _motion_blur:
		_motion_blur.car_transform = car.get_global_transform_interpolated()
		_motion_blur.frame_delta = delta
		_motion_blur.rival_transforms = _nearby_rivals()
	_watch_frame_rate(delta)


## 攝影機附近的對手車（動態模糊要知道它們的移動量），最多 MotionBlur.MAX_RIVALS 台，近的優先。
func _nearby_rivals() -> Dictionary:
	var out := {}
	if director == null:
		return out
	var from := camera.global_position
	var near: Array = []
	for e in director.entries:
		if not e.is_player:
			var d := e.car.global_position.distance_squared_to(from)
			if d < 90.0 * 90.0:
				near.append([d, e.car])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for n: Array in near.slice(0, MotionBlur.MAX_RIVALS):
		var c := n[1] as CarController
		out[c.get_instance_id()] = c.get_global_transform_interpolated()
	return out


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false


## 自動降級的門檻：連續 SLOW_WINDOW 秒平均低於 SLOW_FPS
const SLOW_FPS := 45.0
const SLOW_WINDOW := 4.0


## 玩家沒自己選過畫質、而電腦跑不動時，自動降一級並提示。
func _watch_frame_rate(delta: float) -> void:
	if not started or get_tree().paused or Graphics.user_chosen or Graphics.quality == Graphics.Quality.LOW or not _window_focused:
		_slow_time = 0.0
		_slow_frames = 0
		return
	_slow_time += delta
	_slow_frames += 1
	if _slow_time < SLOW_WINDOW:
		return
	var fps := _slow_frames / _slow_time
	_slow_time = 0.0
	_slow_frames = 0
	if fps < SLOW_FPS:
		Graphics.quality -= 1
		hud.toast(I18n.f("Graphics lowered to %s for a smoother frame rate", I18n.t(Graphics.quality_name())))


## 依畫質設定開關陰影、SSAO、逐盞照明與動態模糊。
func _apply_graphics() -> void:
	var env := ($WorldEnvironment as WorldEnvironment).environment
	var sun := $Sun as DirectionalLight3D
	Graphics.apply(get_viewport(), env, sun)
	var effects := Graphics.quality > Graphics.Quality.LOW
	if track.def.night:
		for l: Node3D in get_tree().get_nodes_in_group(TrackEnvironment.FLOODLIGHT_GROUP):
			l.visible = effects
		# 有逐盞照明時，整片的補光只留一點
		sun.light_energy = 0.22 if effects else 0.9
		env.ambient_light_energy = 0.4 if effects else 0.8
	if effects and _motion_blur == null:
		_motion_blur = MotionBlur.new()
		camera.compositor = Compositor.new()
		camera.compositor.compositor_effects = [_motion_blur]
	if _motion_blur:
		_motion_blur.enabled = effects
		_motion_blur.samples = 14 if Graphics.quality == Graphics.Quality.HIGH else 8


## 賽道路面溫度（°C）：夜賽較涼、沙漠較熱。
static func track_temperature(def: TrackDefinition) -> float:
	if def == null:
		return 35.0
	if def.night:
		return 28.0
	if def.style == TrackDefinition.Style.DESERT:
		return 42.0
	return 35.0


## 有對手或限制圈數：建立對手車並排上發車格。
func _setup_race() -> void:
	grid_position = settings.player_slot()
	director = RaceDirector.new()
	director.name = "RaceDirector"
	add_child(director)
	director.process_mode = Node.PROCESS_MODE_PAUSABLE
	if settings.career:
		_career_round = settings.career.round_index()
	director.setup(track, car, settings, grid_position, self)


func _place_on_grid() -> void:
	if director == null:
		var slot := track.grid_slot(grid_position)
		car.teleport(track.geometry.transform_at_progress(slot.x, slot.y, 0.05))
	camera.snap()


## 起跑燈：五組紅燈每秒亮一組，全亮後隨機 0.4~1.6 秒熄滅即起跑。
## 亮燈期間可以踩油門拉轉速，但車子不會前進。
func begin() -> void:
	if started:
		return
	started = true
	car.freeze = false
	car.launch_hold = true
	car.controls_enabled = true
	if director:
		director.arm()
	hud.set_start_lights(0)
	if InputSetup.has_wheel() and not InputSetup.wheel_profile.calibrated:
		hud.toast(I18n.t("Wheel detected · press F3 to calibrate pedals"))
	await get_tree().create_timer(0.8, false).timeout
	for i in range(1, 6):
		hud.set_start_lights(i)
		await get_tree().create_timer(1.0, false).timeout
	await get_tree().create_timer(randf_range(0.4, 1.6), false).timeout
	hud.set_start_lights(-1)
	car.launch_hold = false
	if director:
		director.start()
	hud.show_center(I18n.t("GO!"), 0.8, UiStyle.ACCENT)


## HDRI 天空（Poly Haven，CC0）。sun_uv = 全景圖中太陽（夜晚為月亮）的位置，
## 用 tools 量出來；執行時把天空轉到場景太陽的方位，並把 Sun 的仰角改成和 HDRI 一致，
## 讓陰影方向 / 長度和天空裡看到的太陽吻合。
const SKIES := {
	"day": {"path": "res://assets/sky/kloofendal_48d_partly_cloudy_puresky_4k.hdr", "sun_uv": Vector2(0.5952, 0.2340), "exposure": 1.05},
	"night": {"path": "res://assets/sky/qwantani_night_puresky_2k.hdr", "sun_uv": Vector2(0.7207, 0.0845), "exposure": 0.02},
}


## 依賽道設定日 / 夜、天空與太陽。
func _apply_lighting(def: TrackDefinition) -> void:
	var we := $WorldEnvironment as WorldEnvironment
	var sun := $Sun as DirectionalLight3D
	var env := we.environment.duplicate(true) as Environment
	we.environment = env
	var cfg: Dictionary = SKIES["night" if def.night else "day"]
	var sky_mat := env.sky.sky_material as ShaderMaterial
	if sky_mat:
		sky_mat.set_shader_parameter(&"panorama", load(cfg.path))
		sky_mat.set_shader_parameter(&"exposure", cfg.exposure)
		_align_sun(sun, sky_mat, cfg.sun_uv)
	if def.night:
		sky_mat.set_shader_parameter(&"ground_color", Color(0.02, 0.02, 0.03))
		# 夜賽都是有大型照明的賽道：從月亮方向（接近正上方）照下的偏暖白光當補光，
		# 亮度依畫質在 _apply_graphics() 決定（低畫質沒有逐盞照明，全靠它）
		sun.light_color = Color(1.0, 0.94, 0.86)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.55, 0.55, 0.62)
		env.fog_light_color = Color(0.08, 0.08, 0.12)
		env.fog_aerial_perspective = 0.0
		env.glow_intensity = 0.9
		env.glow_hdr_threshold = 0.9
	elif def.style == TrackDefinition.Style.DESERT:
		sky_mat.set_shader_parameter(&"ground_color", Color(0.55, 0.45, 0.32))
		env.fog_light_color = Color(0.9, 0.82, 0.7)
		sun.light_energy = 2.9


## 太陽方位沿用場景中 Sun 的方位（調好的陰影角度），仰角改用 HDRI 中的太陽仰角，
## 再旋轉天空讓 HDRI 的太陽剛好在這個方向。
func _align_sun(sun: DirectionalLight3D, sky_mat: ShaderMaterial, sun_uv: Vector2) -> void:
	# hdri_sky.gdshader 的投影：u = atan(x, -z) / TAU + 0.5，v = acos(y) / PI
	var phi := (sun_uv.x - 0.5) * TAU
	var elev := (0.5 - sun_uv.y) * PI
	var tex_dir := Vector3(sin(phi) * cos(elev), sin(elev), -cos(phi) * cos(elev))
	var to_sun := sun.global_transform.basis.z.normalized()  # 光沿 -Z 照射
	var flat := Vector2(to_sun.x, to_sun.z)
	if flat.length() < 0.01:
		flat = Vector2(0.0, -1.0)
	flat = flat.normalized()
	var sun_dir := Vector3(flat.x * cos(elev), sin(elev), flat.y * cos(elev))
	sun.global_transform.basis = Basis.looking_at(-sun_dir)
	# 著色器把視線在 xz 平面上旋轉 rotation 後才查表
	var rot := Vector2(tex_dir.x, tex_dir.z).angle() - flat.angle()
	sky_mat.set_shader_parameter(&"rotation", rot)


## 玩家完賽：停止計時、車子交給 AI 繞場，稍後顯示成績表。
func _on_entry_finished(e: RaceEntry) -> void:
	_save_career_result()
	if not e.is_player:
		return
	hud.show_center(I18n.f("FINISH · P%d", e.position), 2.5, UiStyle.ACCENT)
	await get_tree().create_timer(0.1, false).timeout  # 讓 LapTimer 先記下最後一圈
	timer.process_mode = Node.PROCESS_MODE_DISABLED
	director.take_over_player()
	await get_tree().create_timer(2.0, false).timeout
	hud.show_results(director)


## 生涯：玩家完賽就存成績，之後中斷也不會遺失。還在跑的車先照目前名次算，
## 有車完賽或離開比賽時再更新一次，存下來的會和成績表最後顯示的一樣。
func _save_career_result() -> void:
	if settings.career and director.player.finished:
		settings.career.record(_career_round, director.order.map(func(e: RaceEntry) -> int: return e.career_driver))


func _unhandled_input(event: InputEvent) -> void:
	if InputSetup.is_controller_setup_open():
		return  # 控制器設定開著時（它會暫停遊戲）不處理比賽按鍵
	if director and director.player.finished:
		# 成績表自己處理選單鍵；這裡只留重新開始與換視角
		if event.is_action_pressed(&"restart_race") and settings.career == null:
			restart()
		elif event.is_action_pressed(&"toggle_camera") and not _is_menu_key(event):
			camera.toggle_mode()
		return
	if event.is_action_pressed(&"pause"):
		set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()
		return
	if get_tree().paused:
		# 手把的選單鍵固定（十字鍵 / A / B），優先於玩家改過的按鍵對應
		if event is InputEventJoypadButton and event.is_action_pressed(&"ui_cancel"):
			set_paused(false)
		elif _is_menu_key(event):
			pass
		elif event.is_action_pressed(&"reset_car"):
			_reset_car_from_menu()
		elif event.is_action_pressed(&"restart_race"):
			restart()
		elif event.is_action_pressed(&"back_to_menu"):
			go_to_main_menu()  # 鍵盤 Backspace
		elif event.is_action_pressed(&"ui_cancel"):
			set_paused(false)
		return
	if event.is_action_pressed(&"restart_race"):
		restart()
		return
	if car.controls_enabled and event.is_action_pressed(&"gear_up"):
		player_driver.shift(1)
	elif car.controls_enabled and event.is_action_pressed(&"gear_down"):
		player_driver.shift(-1)
	elif event.is_action_pressed(&"toggle_camera"):
		camera.toggle_mode()
		hud.toast(I18n.f("Camera: %s", I18n.t(camera.mode_name())))
	elif event.is_action_pressed(&"toggle_drivetrain"):
		_switch_drivetrain()
	elif event.is_action_pressed(&"toggle_gearbox"):
		car.toggle_gearbox()
		hud.toast(I18n.f("Gearbox: %s", I18n.t("AUTO" if car.auto_gearbox else "MANUAL")))
	elif event.is_action_pressed(&"reset_car"):
		_reset_car()
	elif event.is_action_pressed(&"toggle_line"):
		if track.speed_line:
			track.speed_line.visible = not track.speed_line.visible
			hud.toast(I18n.f("Braking line: %s", I18n.t("ON" if track.speed_line.visible else "OFF")))
	elif event.is_action_pressed(&"toggle_hud"):
		hud.toggle_visible()
	elif event.is_action_pressed(&"elec_next_tab"):
		hud.elec.next_tab()
	elif event.is_action_pressed(&"elec_decrease"):
		hud.elec.adjust(-1)
	elif event.is_action_pressed(&"elec_increase"):
		hud.elec.adjust(1)


func _is_menu_key(event: InputEvent) -> bool:
	if not event is InputEventJoypadButton:
		return false
	return [&"ui_accept", &"ui_up", &"ui_down", &"ui_left", &"ui_right"].any(
		func(a: StringName): return event.is_action(a))


func set_paused(p: bool) -> void:
	get_tree().paused = p
	hud.set_paused(p)


func _connect_pause_menu() -> void:
	var menu := hud.pause_menu
	menu.resume_requested.connect(set_paused.bind(false))
	menu.restart_requested.connect(restart)
	menu.reset_car_requested.connect(_reset_car_from_menu)
	if settings.career:
		menu.setup_text = "BACK TO CAREER"
		menu.setup_requested.connect(go_to_career)
	else:
		menu.setup_requested.connect(go_to_setup)
	menu.main_menu_requested.connect(go_to_main_menu)
	hud.results.again_requested.connect(restart)
	hud.results.settings_requested.connect(go_to_race_setup)
	hud.results.career_requested.connect(go_to_career)
	hud.results.main_menu_requested.connect(go_to_main_menu)


## 重新開始：重新載入比賽場景（資源與著色器都已快取，很快），
## 重新排上發車格、輪胎回到初始胎溫 / 磨耗、重新亮起跑燈。
func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func go_to_setup() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(SETUP_SCENE)


func go_to_race_setup() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(RACE_SETUP_SCENE)


func go_to_career() -> void:
	_save_career_result()
	get_tree().paused = false
	get_tree().change_scene_to_file(Career.HUB_SCENE)


func go_to_main_menu() -> void:
	_save_career_result()
	get_tree().paused = false
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func _reset_car_from_menu() -> void:
	set_paused(false)
	_reset_car()


func _reset_car() -> void:
	if director:
		director.rescue(director.player)  # 避開其他車
	else:
		# 計時器一路跟著車，知道車在哪一段；只看位置找最近的賽道，會落到旁邊的對向路段（巴庫）
		car.teleport(track.geometry.transform_at_progress(timer.progress, 0.0, 0.4))
	camera.snap()
	timer.invalidate_lap()
	hud.toast(I18n.t("Car reset (lap invalidated)"))


## 每個「車款＋輪胎＋驅動方式」各有紀錄，計時器要用車子目前的驅動方式。
func _load_lap_records() -> void:
	timer.load_records(track.def.id if track.def else "", LapRecords.current_combo(car.setup.drivetrain))


## 比賽中換驅動方式：這一圈混了兩種驅動方式，不計；之後的圈算在新組合。
func _switch_drivetrain() -> void:
	car.toggle_drivetrain()
	_load_lap_records()
	if timer.state == LapTimer.State.RUNNING:
		timer.invalidate_lap()
		hud.toast(I18n.f("Drivetrain: %s (lap invalidated)", car.setup.drivetrain_name()))
	else:
		hud.toast(I18n.f("Drivetrain: %s", car.setup.drivetrain_name()))


## 車子掉出賽道、被 BoundsGuard 放回來（只是被擋在牆邊時不用處理）。
func _on_car_contained(reset: bool) -> void:
	if reset:
		camera.snap()
		timer.invalidate_lap()
		hud.toast(I18n.t("Car reset (lap invalidated)"))
