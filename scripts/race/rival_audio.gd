class_name RivalAudio
extends AudioStreamPlayer3D
## 對手車的引擎聲：單一迴圈、依轉速調音高，隨距離與方向變化。
## 玩家自己的車用多層的 EngineAudio。只有靠近攝影機的車才播放。

const HEAR_DISTANCE := 140.0

## 分割畫面每個畫面各有一個攝影機，不看距離，一直播放
var always := false

var _car: CarController


func _ready() -> void:
	_car = get_parent() as CarController
	EngineAudio.ensure_bus()
	bus = EngineAudio.BUS
	stream = load(EngineAudio.DIR + "engine_on_11000.wav")
	unit_size = 7.0
	max_distance = HEAR_DISTANCE
	volume_db = -9.0
	attenuation_filter_cutoff_hz = 9000.0


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var near := not _car.freeze and (always or cam != null and cam.global_position.distance_squared_to(global_position) < HEAR_DISTANCE * HEAR_DISTANCE)
	if near != playing:
		if near:
			play(randf() * stream.get_length())
		else:
			stop()
	if near:
		pitch_scale = maxf(_car.rpm * EngineAudio.PITCH / EngineAudio.NOMINAL_RPM, 0.2)
		volume_db = -9.0 if _car.command.throttle > 0.2 else -15.0
