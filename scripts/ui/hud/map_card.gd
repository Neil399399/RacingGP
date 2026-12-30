class_name HudMapCard
extends Control
## 右上地圖卡：分段上色的賽道、車輛位置、目前分段、彎道編號。

var timer: LapTimer
var track: Track
var car: CarController
## 有對手時在地圖上標出其他車
var director: RaceDirector:
	set(v):
		director = v
		if track:
			_mark_modes()
var map: TrackMap

const W := 300.0
const H := 220.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE
	map = TrackMap.new()
	map.sector_colors = true
	map.line_width = 4.0
	map.padding = 10.0
	map.position = Vector2(12, 10)
	map.size = Vector2(W - 24, H - 52)
	map.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(map)


func setup(p_track: Track, p_timer: LapTimer, p_car: CarController) -> void:
	track = p_track
	timer = p_timer
	car = p_car
	map.set_points(track.geometry.centerline_2d(12.0))
	_mark_modes()


## 地圖上的直線模式區段；有對手時再加上超車模式的偵測點與啟動點。
func _mark_modes() -> void:
	var length := track.geometry.length
	var zones := PackedVector2Array()
	for z in track.def.straight_zones:
		zones.append(z / length)
	var marks := PackedFloat32Array()
	if director and director.entries.size() > 1:
		marks = [director.overtake.detection / length, director.overtake.activation / length]
	map.set_marks(zones, marks)


func _process(_d: float) -> void:
	if car:
		var p := car.global_position
		map.set_car(Vector2(p.x, p.z))
	if director:
		var others := PackedVector2Array()
		for e in director.entries:
			if not e.is_player and not e.retired:
				others.append(Vector2(e.car.global_position.x, e.car.global_position.z))
		map.set_others(others)
	queue_redraw()


func _draw() -> void:
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.PANEL, 16, UiStyle.LINE)
	if track == null:
		return
	var wide := UiStyle.mono_wide()
	var sector := track.geometry.sector_at(timer.progress)
	draw_string(wide, Vector2(18, H - 17), I18n.f("SECTOR %d", sector + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiStyle.SECTOR_COLORS[sector])
	var corner := track.geometry.corner_at(timer.progress)
	var right := I18n.f("T%d  TURN %d", [corner, corner]) if corner > 0 else I18n.t("STRAIGHT")
	draw_string(wide, Vector2(W - 18 - 170, H - 17), right, HORIZONTAL_ALIGNMENT_RIGHT, 170, 12, UiStyle.TEXT)
