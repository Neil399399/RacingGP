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
	_place_on_grid()
	timer.setup(track, car)
	hud.bind(car, timer, camera)
	if get_tree().current_scene == self:
		begin.call_deferred()


func _place_on_grid() -> void:
	car.teleport(track.transform_at_progress(track.length - grid_distance, 0.0, 0.05))
	camera.snap()


## 倒數後開跑。
func begin() -> void:
	if started:
		return
	started = true
	car.freeze = false
	for i in [3, 2, 1]:
		hud.show_center(str(i), 0.9)
		await get_tree().create_timer(1.0, false).timeout
	hud.show_center("GO!", 0.8)
	car.controls_enabled = true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		get_tree().paused = not get_tree().paused
		hud.set_paused(get_tree().paused)
		return
	if get_tree().paused:
		return
	if event.is_action_pressed(&"toggle_camera"):
		camera.toggle_mode()
		hud.toast("視角：" + camera.mode_name())
	elif event.is_action_pressed(&"toggle_drivetrain"):
		car.toggle_drivetrain()
		hud.toast("驅動：" + car.setup.drivetrain_name())
	elif event.is_action_pressed(&"toggle_gearbox"):
		car.toggle_gearbox()
		hud.toast("變速箱：" + ("自排" if car.auto_gearbox else "手排"))
	elif event.is_action_pressed(&"reset_car"):
		car.teleport(track.reset_transform_near(car.global_position))
		camera.snap()
		timer.invalidate_lap()
		hud.toast("車輛已重置（本圈不計）")
	elif event.is_action_pressed(&"deadzone_down"):
		InputSetup.set_steer_deadzone(InputSetup.settings.steer_deadzone - 0.01)
		hud.toast("轉向死區 %.2f" % InputSetup.settings.steer_deadzone)
	elif event.is_action_pressed(&"deadzone_up"):
		InputSetup.set_steer_deadzone(InputSetup.settings.steer_deadzone + 0.01)
		hud.toast("轉向死區 %.2f" % InputSetup.settings.steer_deadzone)
