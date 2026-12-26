extends Node
## 賽前背景音樂：首頁 → 選賽道 → 選車 → 比賽設定 → 載入畫面連續播放（換場景不中斷），起跑燈程序開始時淡出。
##
## 內建曲是原創的，由 tools/make_menu_music.py 合成。玩家在 user:// 放 menu_music 開頭的 mp3 / ogg
## （menu_music.mp3、menu_music_2.mp3 …）就會改播自己的曲子；放在使用者資料夾而不是專案裡，
## 有版權的曲子才不會跟著公開的 repo 或 Release 散布出去。
## 只有一首就循環；有好幾首就依檔名輪流，每次從比賽回到選單會接著換下一首。

const BUS := &"Music"
const BUILT_IN: Array[String] = [
	"res://assets/audio/music/menu_redline.ogg",
	"res://assets/audio/music/menu_podium.ogg",
]
const FILE_PREFIX := "menu_music"
const VOLUME_DB := -8.0
const SILENT_DB := -60.0
const FADE_OUT := 1.5

var player: AudioStreamPlayer
## 玩家放音樂的資料夾；測試時換成別的
var folder := "user://"
## 正在播的檔案
var track := ""
var _next := 0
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
	player.finished.connect(_play_next)
	add_child(player)


## 每個賽前畫面都會呼叫；已經在播就接著播，不會從頭開始。
func play() -> void:
	if _fade:
		_fade.kill()
		_fade = null
	player.volume_db = VOLUME_DB
	if player.playing:
		return
	_play_next()


## 淡出後停止；下次 play() 從下一首的開頭播。
func stop() -> void:
	if not player.playing or _fade:
		return
	_fade = create_tween()
	_fade.tween_property(player, ^"volume_db", SILENT_DB, FADE_OUT).set_ease(Tween.EASE_IN)
	_fade.tween_callback(func():
		player.stop()
		_fade = null)


func _play_next() -> void:
	var tracks := _player_tracks()
	if not _play_first_working(tracks):
		_play_first_working(BUILT_IN)


## 從輪到的那首開始找，跳過壞掉的檔案。
func _play_first_working(tracks: Array[String]) -> bool:
	for i in tracks.size():
		var index := (_next + i) % tracks.size()
		var stream := _load_stream(tracks[index])
		if stream == null or stream.get_length() <= 0.0:
			push_warning("Cannot play menu music: %s" % tracks[index])
			continue
		stream.set(&"loop", tracks.size() == 1)
		_next = index + 1
		track = tracks[index]
		player.stream = stream
		player.play()
		return true
	return false


func _player_tracks() -> Array[String]:
	var found: Array[String] = []
	for file in DirAccess.get_files_at(folder):
		if file.begins_with(FILE_PREFIX) and file.get_extension().to_lower() in ["mp3", "ogg"]:
			found.append(folder.path_join(file))
	found.sort()
	return found


func _load_stream(path: String) -> AudioStream:
	if path.begins_with("res://"):
		return load(path)
	if path.get_extension().to_lower() == "mp3":
		return AudioStreamMP3.load_from_file(path)
	return AudioStreamOggVorbis.load_from_file(path)
