extends Control
## 賽道選擇選單：清單 + 俯視預覽 + 賽道資訊 + 驅動方式。
## 鍵盤 / 手把：上下選擇，Enter / A 開始。

const LOADING_SCENE := "res://scenes/loading.tscn"

@onready var list: ItemList = %TrackList
@onready var preview: TrackMap = %Preview
@onready var name_label: Label = %NameLabel
@onready var info_label: Label = %InfoLabel
@onready var drive_option: OptionButton = %DriveOption
@onready var start_button: Button = %StartButton

var _tracks: Array[TrackDefinition] = []


func _ready() -> void:
	var catalog := GameState.get_catalog()
	if catalog:
		_tracks = catalog.tracks
	for t in _tracks:
		list.add_item("%s   %s" % [t.country_code, t.display_name])
	drive_option.add_item("RWD 後驅（極速高、易甩尾）", CarSetup.Drivetrain.RWD)
	drive_option.add_item("AWD 四驅（出彎穩、草地抓地好）", CarSetup.Drivetrain.AWD)
	drive_option.select(drive_option.get_item_index(GameState.drivetrain))
	list.item_selected.connect(_show)
	list.item_activated.connect(func(_i): _start())
	start_button.pressed.connect(_start)
	var idx := 0
	if GameState.selected_track:
		idx = maxi(0, _tracks.find(GameState.selected_track))
	if not _tracks.is_empty():
		list.select(idx)
		list.ensure_current_is_visible()
		_show(idx)
	list.grab_focus()


func _show(i: int) -> void:
	var t := _tracks[i]
	preview.set_points(t.points)
	name_label.text = t.display_name
	var lines := PackedStringArray()
	lines.append("%s · %s" % [t.location, t.country_code])
	lines.append("長度  %.3f km" % (t.official_length_m / 1000.0))
	if t.first_gp > 0:
		lines.append("首場大獎賽  %d" % t.first_gp)
	lines.append("類型  %s%s" % [t.style_name(), "  ·  夜賽" if t.night else ""])
	info_label.text = "\n".join(lines)


func _start() -> void:
	var sel := list.get_selected_items()
	if sel.is_empty():
		return
	GameState.selected_track = _tracks[sel[0]]
	GameState.drivetrain = drive_option.get_selected_id() as CarSetup.Drivetrain
	get_tree().change_scene_to_file(LOADING_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_drivetrain"):
		drive_option.select(1 - drive_option.selected)
	elif event.is_action_pressed(&"ui_accept") and not start_button.has_focus():
		_start()
