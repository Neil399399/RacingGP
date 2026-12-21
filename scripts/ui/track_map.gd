class_name TrackMap
extends Control
## 賽道俯視小地圖（選單預覽與 HUD 共用）。可選擇顯示車輛位置。

@export var line_color := Color(1, 1, 1, 0.9)
@export var line_width := 4.0
@export var background := Color(0, 0, 0, 0.35)
@export var padding := 14.0

var _points := PackedVector2Array()
var _scaled := PackedVector2Array()
var _min := Vector2.ZERO
var _scale := 1.0
var _offset := Vector2.ZERO
var _car_pos := Vector2.INF
var _start := Vector2.INF


## points：俯視座標（公尺）。第 0 點是起終點。
func set_points(points: PackedVector2Array) -> void:
	_points = points
	_rescale()
	queue_redraw()


## 車輛位置（俯視公尺座標，x / z）。
func set_car(pos: Vector2) -> void:
	_car_pos = pos
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_rescale()


func _rescale() -> void:
	_scaled.clear()
	if _points.size() < 2:
		return
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for p in _points:
		mn = mn.min(p)
		mx = mx.max(p)
	var avail := size - Vector2.ONE * padding * 2.0
	var ext := mx - mn
	_scale = minf(avail.x / maxf(ext.x, 1.0), avail.y / maxf(ext.y, 1.0))
	_min = mn
	_offset = Vector2.ONE * padding + (avail - ext * _scale) * 0.5
	for p in _points:
		_scaled.append(_to_map(p))
	_scaled.append(_scaled[0])
	_start = _scaled[0]


func _to_map(p: Vector2) -> Vector2:
	return (p - _min) * _scale + _offset


func _draw() -> void:
	if background.a > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), background)
	if _scaled.size() < 2:
		return
	draw_polyline(_scaled, Color(0, 0, 0, 0.6), line_width + 3.0, true)
	draw_polyline(_scaled, line_color, line_width, true)
	if _start != Vector2.INF:
		draw_circle(_start, line_width + 2.0, Color(1, 0.2, 0.2))
	if _car_pos != Vector2.INF:
		draw_circle(_to_map(_car_pos), line_width + 3.0, Color(1, 0.85, 0.1))
		draw_arc(_to_map(_car_pos), line_width + 3.0, 0, TAU, 16, Color.BLACK, 1.5)
