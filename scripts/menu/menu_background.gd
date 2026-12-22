class_name MenuBackground
extends Control
## 首頁背景：有影片就循環播放影片，沒有影片（或影片還沒出現第一格畫面）就輪播遊戲畫面。
## 換影片：把 Ogg Theora 檔放到 VIDEO_PATH 即可，不用改程式（轉檔指令見 README 的 Home menu）。

const VIDEO_PATH := "res://assets/video/menu_background.ogv"
const STILLS: Array[String] = [
	"res://assets/menu/home_monza.jpg",
	"res://assets/menu/home_singapore.jpg",
	"res://assets/menu/home_monaco.jpg",
]
const SLIDE_SECONDS := 8.0
const FADE_SECONDS := 1.5
const SLIDE_ZOOM := 0.08  ## 每張畫面在顯示期間慢慢放大的比例

@export_file("*.ogv") var video_path := VIDEO_PATH
## 影片音量（dB）。預設靜音；影片有配樂時改成 0。
@export var video_volume_db := -80.0

var video: VideoStreamPlayer

var _stills: Array[Texture2D] = []
var _time := 0.0


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func _ready() -> void:
	for path in STILLS:
		_stills.append(load(path) as Texture2D)
	resized.connect(_fit_video)
	if ResourceLoader.exists(video_path):
		_play_video(load(video_path) as VideoStream)


func is_video_showing() -> bool:
	return video != null and video.visible


func _play_video(stream: VideoStream) -> void:
	if stream == null:
		return
	video = VideoStreamPlayer.new()
	video.stream = stream
	video.expand = true
	video.loop = true
	video.volume_db = video_volume_db
	video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	video.visible = false
	add_child(video)
	video.play()


func _process(delta: float) -> void:
	if is_video_showing():
		return
	if video and video.stream_position > 0.0 and _video_size().x > 0.0:
		video.visible = true
		_fit_video()
	_time += delta
	queue_redraw()


func _video_size() -> Vector2:
	var tex := video.get_video_texture()
	return tex.get_size() if tex else Vector2.ZERO


func _fit_video() -> void:
	if is_video_showing():
		var r := _cover(_video_size(), 1.0)
		video.position = r.position
		video.size = r.size


## 維持比例填滿整個畫面、置中（超出的部分裁掉）。
func _cover(content: Vector2, zoom: float) -> Rect2:
	var s := maxf(size.x / content.x, size.y / content.y) * zoom
	return Rect2((size - content * s) * 0.5, content * s)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UiStyle.BG)
	if is_video_showing():
		return
	var i := int(_time / SLIDE_SECONDS)
	var t := fmod(_time, SLIDE_SECONDS)
	# 先畫完全不透明的這一張，最後 FADE_SECONDS 秒把下一張疊上來
	_draw_slide(i, t, 1.0)
	var fade := (t - (SLIDE_SECONDS - FADE_SECONDS)) / FADE_SECONDS
	if fade > 0.0:
		_draw_slide(i + 1, t - SLIDE_SECONDS, fade)


## age：這張從「成為主畫面」起算的秒數（淡入期間是負的），縮放才會連續。
func _draw_slide(i: int, age: float, alpha: float) -> void:
	var tex := _stills[i % _stills.size()]
	var zoom := 1.0 + SLIDE_ZOOM * (age + FADE_SECONDS) / (SLIDE_SECONDS + FADE_SECONDS)
	draw_texture_rect(tex, _cover(tex.get_size(), zoom), false, Color(1, 1, 1, alpha))
