class_name Hud
extends CanvasLayer
## 桌面版 HUD：時速、檔位、RPM、單圈 / 最佳單圈、S1-S3 分段、狀態資訊。

const PURPLE := Color(0.75, 0.35, 1.0)
const GREEN := Color(0.2, 0.95, 0.35)
const YELLOW := Color(1.0, 0.85, 0.2)
const WHITE := Color(0.95, 0.95, 0.95)

@onready var lap_label: Label = %LapLabel
@onready var time_label: Label = %TimeLabel
@onready var last_label: Label = %LastLabel
@onready var best_label: Label = %BestLabel
@onready var sector_labels: Array[Label] = [%S1Label, %S2Label, %S3Label]
@onready var speed_label: Label = %SpeedLabel
@onready var gear_label: Label = %GearLabel
@onready var rpm_bar: RpmBar = %RpmBar
@onready var drive_label: Label = %DriveLabel
@onready var gearbox_label: Label = %GearboxLabel
@onready var camera_label: Label = %CameraLabel
@onready var deadzone_label: Label = %DeadzoneLabel
@onready var fps_label: Label = %FpsLabel
@onready var surface_label: Label = %SurfaceLabel
@onready var center_label: Label = %CenterLabel
@onready var toast_label: Label = %ToastLabel
@onready var pause_panel: Control = %PausePanel
@onready var hint_label: Label = %HintLabel
@onready var minimap: TrackMap = %Minimap

var car: CarController
var timer: LapTimer
var camera: RaceCamera

var _center_time := 0.0
var _toast_time := 0.0
var _fps_accum := 0.0


func bind(p_car: CarController, p_timer: LapTimer, p_camera: RaceCamera) -> void:
	car = p_car
	timer = p_timer
	camera = p_camera
	timer.sector_completed.connect(_on_sector_completed)
	timer.lap_completed.connect(_on_lap_completed)
	timer.timing_started.connect(_on_timing_started)
	InputSetup.device_changed.connect(_update_hint)
	_update_hint(InputSetup.last_device)
	for l in sector_labels:
		l.text = "--.---"
		l.modulate = WHITE
	var track := timer.track
	minimap.set_points(track.centerline_2d(15.0))


func show_center(text: String, duration: float) -> void:
	center_label.text = text
	center_label.visible = true
	_center_time = duration


func toast(text: String) -> void:
	toast_label.text = text
	toast_label.visible = true
	_toast_time = 1.8


func set_paused(p: bool) -> void:
	pause_panel.visible = p


func _process(delta: float) -> void:
	if car == null:
		return
	_set_text(speed_label, str(int(round(car.speed_kmh))))
	_set_text(gear_label, "R" if car.gear < 0 else str(car.gear))
	rpm_bar.rpm = car.rpm
	var cp := car.global_position
	minimap.set_car(Vector2(cp.x, cp.z))

	if timer.state == LapTimer.State.RUNNING:
		_set_text(lap_label, "LAP %d%s" % [timer.lap, "" if timer.lap_valid else "  ✕ INVALID"])
		_set_text(time_label, LapTimer.format_time(timer.lap_time))
		var cs := timer.current_sector
		if cs < 3:
			_set_text(sector_labels[cs], "%.1f" % timer.current_sector_time())
	else:
		_set_text(lap_label, "OUT LAP")
		_set_text(time_label, "越過起點線開始計時")
	_set_text(last_label, "LAST  " + LapTimer.format_time(timer.last_lap))
	_set_text(best_label, "BEST  " + LapTimer.format_time(timer.best_lap))

	_set_text(drive_label, "驅動  " + car.setup.drivetrain_name())
	_set_text(gearbox_label, "變速  " + ("AUTO" if car.auto_gearbox else "MANUAL"))
	_set_text(camera_label, "視角  " + camera.mode_name())
	_set_text(deadzone_label, "死區  %.2f" % InputSetup.settings.steer_deadzone)
	_fps_accum += delta
	if _fps_accum > 0.25:
		_fps_accum = 0.0
		_set_text(fps_label, "%d FPS" % Engine.get_frames_per_second())

	var off := car.wheels_off_track >= 2
	surface_label.visible = off
	if off:
		_set_text(surface_label, "草地！抓地力下降" if car.wheels_on_grass >= 2 else "緩衝區")

	if _center_time > 0.0:
		_center_time -= delta
		if _center_time <= 0.0:
			center_label.visible = false
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			toast_label.visible = false


func _set_text(l: Label, t: String) -> void:
	if l.text != t:
		l.text = t


func _on_timing_started() -> void:
	for l in sector_labels:
		l.modulate = WHITE
		l.text = "--.---"


func _on_sector_completed(i: int, t: float, is_best: bool) -> void:
	sector_labels[i].text = "%.3f" % t
	sector_labels[i].modulate = PURPLE if is_best else YELLOW
	if i < 2:
		sector_labels[i + 1].modulate = WHITE


func _on_lap_completed(lap_time: float, is_best: bool, valid: bool) -> void:
	var msg := LapTimer.format_time(lap_time)
	if not valid:
		show_center(msg + "  (不計)", 2.0)
	elif is_best:
		show_center("最佳單圈  " + msg, 2.5)
	else:
		show_center(msg, 2.0)
	center_label.modulate = PURPLE if is_best else WHITE


func _update_hint(kind: StringName) -> void:
	if kind == InputSetup.JOYPAD:
		hint_label.text = "RT 油門  LT 煞車  左搖桿 轉向  RB/LB 換檔  Y 視角  X 驅動  Back 重置  Start 暫停"
	else:
		hint_label.text = "W/↑ 油門  S/↓ 煞車  A D 轉向  E/Q 換檔  M 自/手排  C 視角  X 驅動  R 重置  [ ] 死區  Esc 暫停"
