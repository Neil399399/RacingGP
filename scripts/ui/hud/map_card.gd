class_name HudMapCard
extends Control
## 右上地圖卡：分段上色的賽道、車輛位置、目前分段、彎道編號。

var timer: LapTimer
var track: Track
var car: CarController
var map: TrackMap

const W := 440.0
const H := 330.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE
	map = TrackMap.new()
	map.sector_colors = true
	map.line_width = 5.0
	map.padding = 12.0
	map.position = Vector2(16, 16)
	map.size = Vector2(W - 32, H - 76)
	map.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(map)


func setup(p_track: Track, p_timer: LapTimer, p_car: CarController) -> void:
	track = p_track
	timer = p_timer
	car = p_car
	map.set_points(track.centerline_2d(12.0))


func _process(_d: float) -> void:
	if car:
		var p := car.global_position
		map.set_car(Vector2(p.x, p.z))
	queue_redraw()


func _draw() -> void:
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.PANEL, 20, UiStyle.LINE)
	if track == null:
		return
	var wide := UiStyle.mono_wide()
	var sector := clampi(int(timer.progress / (track.length / 3.0)), 0, 2)
	draw_string(wide, Vector2(24, H - 26), I18n.f("SECTOR %d", sector + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiStyle.SECTOR_COLORS[sector])
	var corner := track.corner_at(timer.progress)
	var right := I18n.f("T%d  TURN %d", [corner, corner]) if corner > 0 else I18n.t("STRAIGHT")
	draw_string(wide, Vector2(W - 24 - (260), H - 26), right, HORIZONTAL_ALIGNMENT_RIGHT, 260, 14, UiStyle.TEXT)
