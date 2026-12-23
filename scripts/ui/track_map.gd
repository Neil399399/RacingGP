class_name TrackMap
extends Control
## 賽道俯視地圖（選單、Loading、HUD 共用）。
## 可選：依 S1/S2/S3 分段上色、外發光、起終點標記、車輛位置。

@export var line_color := UiStyle.ACCENT
@export var line_width := 5.0
@export var background := Color(0, 0, 0, 0)
@export var padding := 14.0
## 依分段上色（HUD 用）
@export var sector_colors := false
## 外發光（Loading 畫面用）
@export var glow := false
@export var show_start := true

var _points := PackedVector2Array()
var _scaled := PackedVector2Array()
var _min := Vector2.ZERO
var _scale := 1.0
var _offset := Vector2.ZERO
var _car_pos := Vector2.INF
var _others := PackedVector2Array()


## points：俯視座標（公尺），從起終點開始依行駛方向排列。
func set_points(points: PackedVector2Array) -> void:
	_points = points
	_rescale()
	queue_redraw()


## 車輛位置（俯視公尺座標，x / z）。
func set_car(pos: Vector2) -> void:
	_car_pos = pos
	queue_redraw()


## 其他車的位置（俯視公尺座標）。
func set_others(positions: PackedVector2Array) -> void:
	_others = positions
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


func _to_map(p: Vector2) -> Vector2:
	return (p - _min) * _scale + _offset


func _draw() -> void:
	if background.a > 0.0:
		UiStyle.draw_round_rect(self, Rect2(Vector2.ZERO, size), background, 14)
	if _scaled.size() < 2:
		return
	if glow:
		draw_polyline(_scaled, Color(line_color, 0.06), line_width * 6.0, true)
		draw_polyline(_scaled, Color(line_color, 0.12), line_width * 3.0, true)
	draw_polyline(_scaled, Color(0, 0, 0, 0.55), line_width + 4.0, true)
	if sector_colors:
		var n := _scaled.size()
		for s in TrackGeometry.SECTORS:
			var a := int(n * TrackGeometry.SECTOR_SPLITS[s])
			var b := mini(n, int(n * TrackGeometry.SECTOR_SPLITS[s + 1]) + 1)
			draw_polyline(_scaled.slice(a, b), UiStyle.SECTOR_COLORS[s], line_width, true)
	else:
		draw_polyline(_scaled, line_color, line_width, true)
	if show_start:
		var p0 := _scaled[0]
		var dir := (_scaled[1] - p0).normalized()
		var nrm := Vector2(-dir.y, dir.x) * (line_width * 1.8 + 4.0)
		draw_line(p0 - nrm, p0 + nrm, UiStyle.TEXT, 3.0, true)
	for p in _others:
		var o := _to_map(p)
		draw_circle(o, line_width + 1.5, UiStyle.BG)
		draw_circle(o, line_width, UiStyle.TEXT)
	if _car_pos != Vector2.INF:
		var c := _to_map(_car_pos)
		draw_circle(c, line_width + 5.0, UiStyle.BG)
		draw_circle(c, line_width + 3.0, UiStyle.ACCENT)
		draw_arc(c, line_width + 5.0, 0, TAU, 20, UiStyle.TEXT, 1.5, true)
