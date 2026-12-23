extends Node
## 遊戲音量（0~100%），存在 user://settings.cfg。
## 調的是 Master bus，所以車聲、對手的車聲，以及之後加入的音樂都一起變大變小。

signal changed(percent: int)

const SAVE_FILE := "settings.cfg"
const STEP := 10
const BUS := 0  # Master
const PREVIEW := "res://assets/audio/engine/shift_up_1.wav"

var percent := 100:
	set(v):
		v = clampi(v, 0, 100)
		if v == percent:
			return
		percent = v
		_apply()
		changed.emit(percent)

## 靜音前的音量，取消靜音時恢復
var _before_mute := 100
var _preview: AudioStreamPlayer


func _enter_tree() -> void:
	load_saved()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # 暫停選單裡也要能試聽
	_preview = AudioStreamPlayer.new()
	_preview.stream = load(PREVIEW)
	_preview.volume_db = -7.0  # 和比賽中的換檔聲一樣大
	add_child(_preview)


func load_saved() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	percent = int(cfg.get_value("audio", "volume", 100))
	_before_mute = percent if percent > 0 else 100


## 選單用：調整後記住，並播一聲換檔聲，讓玩家聽到現在多大聲。
func choose(value: int) -> void:
	percent = value
	save()
	_preview.play()


func toggle_mute() -> void:
	if percent > 0:
		_before_mute = percent
		choose(0)
	else:
		choose(_before_mute)


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	cfg.set_value("audio", "volume", percent)
	cfg.save(SaveFolder.file(SAVE_FILE))


## 用平方換算：耳朵聽到的大小不是線性的，這樣 50% 聽起來才像一半。
func _apply() -> void:
	AudioServer.set_bus_mute(BUS, percent == 0)
	if percent > 0:
		AudioServer.set_bus_volume_db(BUS, linear_to_db(pow(percent / 100.0, 2.0)))
