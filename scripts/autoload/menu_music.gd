extends Node
## 賽前背景音樂：首頁 → 選賽道 → 選車 → 比賽設定 → 載入畫面連續播放（換場景不中斷），起跑燈程序開始時淡出。
##
## 內建曲是原創的，由 tools/make_menu_music.py 合成。玩家把檔案放在 user://menu_music.mp3（或 .ogg）
## 就會改播自己的曲子；放在使用者資料夾而不是專案裡，有版權的曲子才不會跟著公開的 repo 或 Release 散布出去。

const BUS := &"Music"
const BUILT_IN := "res://assets/audio/music/menu_theme.ogg"  # 匯入設定已開啟循環
const PATHS: Array[String] = ["user://menu_music.mp3", "user://menu_music.ogg"]
const VOLUME_DB := -8.0
const SILENT_DB := -60.0
const FADE_OUT := 1.5

var player: AudioStreamPlayer
## 測試時可以換成別的檔案
var paths := PATHS
var _fade: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if AudioServer.get_bus_index(BUS) < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, &"Master")
	player = AudioStreamPlayer.new()
	player.bus = BUS
	add_child(player)


## 每個賽前畫面都會呼叫；已經在播就接著播，不會從頭開始。
func play() -> void:
	if _fade:
		_fade.kill()
		_fade = null
	player.volume_db = VOLUME_DB
	if player.playing:
		return
	player.stream = _load_stream()
	if player.stream:
		player.play()


## 淡出後停止；下次 play() 從頭播。
func stop() -> void:
	if not player.playing or _fade:
		return
	_fade = create_tween()
	_fade.tween_property(player, ^"volume_db", SILENT_DB, FADE_OUT).set_ease(Tween.EASE_IN)
	_fade.tween_callback(func():
		player.stop()
		_fade = null)


func _load_stream() -> AudioStream:
	for path in paths:
		if not FileAccess.file_exists(path):
			continue
		var stream: AudioStream
		if path.get_extension() == "mp3":
			stream = AudioStreamMP3.load_from_file(path)
		else:
			stream = AudioStreamOggVorbis.load_from_file(path)
		if stream and stream.get_length() > 0.0:
			stream.set(&"loop", true)
			return stream
		push_warning("Cannot play menu music: %s" % path)
	return load(BUILT_IN)
