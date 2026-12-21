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

## 發車位置：起終點線後方幾公尺
@export var grid_distance := 25.0

var started := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # 讓暫停鍵在暫停時仍可用
	for n in [track, car, camera, timer, hud]:
		n.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	car.freeze = true
	car.controls_enabled = false
	_apply_garage_choice()
	_apply_lighting(track.def)
	_place_on_grid()
	timer.setup(track, car)
	hud.bind(car, timer, camera)
	if get_tree().current_scene == self:
		begin.call_deferred()


## 套用賽前選單選到的車款、輪胎與驅動方式。
func _apply_garage_choice() -> void:
	var car_def := GameState.get_selected_car()
	if car_def:
		car.apply_setup(car_def.setup)
		car.set_livery(car_def.livery)
	car.ambient_temp_c = track_temperature(track.def)
	car.set_tyre(GameState.get_selected_tyre())
	if car.setup.drivetrain != GameState.drivetrain:
		car.toggle_drivetrain()


## 賽道路面溫度（°C）：夜賽較涼、沙漠較熱。
static func track_temperature(def: TrackDefinition) -> float:
	if def == null:
		return 35.0
	if def.night:
		return 28.0
	if def.style == TrackDefinition.Style.DESERT:
		return 42.0
	return 35.0


func _place_on_grid() -> void:
	car.teleport(track.transform_at_progress(track.length - grid_distance, 0.0, 0.05))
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
	hud.set_start_lights(0)
	await get_tree().create_timer(0.8, false).timeout
	for i in range(1, 6):
		hud.set_start_lights(i)
		await get_tree().create_timer(1.0, false).timeout
	await get_tree().create_timer(randf_range(0.4, 1.6), false).timeout
	hud.set_start_lights(-1)
	car.launch_hold = false
	hud.show_center(I18n.t("GO!"), 0.8, UiStyle.LIME)


## 依賽道設定日 / 夜與天空顏色。
func _apply_lighting(def: TrackDefinition) -> void:
	var we := $WorldEnvironment as WorldEnvironment
	var sun := $Sun as DirectionalLight3D
	var env := we.environment.duplicate(true) as Environment
	we.environment = env
	var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
	if def.night:
		sky_mat.sky_top_color = Color(0.02, 0.03, 0.08)
		sky_mat.sky_horizon_color = Color(0.12, 0.1, 0.16)
		sky_mat.ground_horizon_color = Color(0.08, 0.07, 0.1)
		sky_mat.ground_bottom_color = Color(0.02, 0.02, 0.03)
		sun.light_energy = 0.25
		sun.light_color = Color(0.7, 0.75, 1.0)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.55, 0.55, 0.62)
		env.ambient_light_energy = 0.9
		env.fog_light_color = Color(0.08, 0.08, 0.12)
		env.glow_intensity = 0.9
		env.glow_hdr_threshold = 0.9
	elif def.style == TrackDefinition.Style.DESERT:
		sky_mat.sky_horizon_color = Color(0.9, 0.82, 0.7)
		sky_mat.ground_horizon_color = Color(0.85, 0.75, 0.6)
		env.fog_light_color = Color(0.9, 0.82, 0.7)
		sun.light_energy = 1.4


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		get_tree().paused = not get_tree().paused
		hud.set_paused(get_tree().paused)
		return
	if get_tree().paused:
		if event.is_action_pressed(&"reset_car"):
			get_tree().paused = false
			hud.set_paused(false)
			_reset_car()
		elif event.is_action_pressed(&"back_to_menu"):
			get_tree().paused = false
			get_tree().change_scene_to_file("res://scenes/menu/track_select.tscn")
		return
	if event.is_action_pressed(&"toggle_camera"):
		camera.toggle_mode()
		hud.toast(I18n.f("Camera: %s", I18n.t(camera.mode_name())))
	elif event.is_action_pressed(&"toggle_drivetrain"):
		car.toggle_drivetrain()
		hud.toast(I18n.f("Drivetrain: %s", car.setup.drivetrain_name()))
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


func _reset_car() -> void:
	car.teleport(track.reset_transform_near(car.global_position))
	camera.snap()
	timer.invalidate_lap()
	hud.toast(I18n.t("Car reset (lap invalidated)"))
