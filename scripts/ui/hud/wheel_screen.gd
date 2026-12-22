class_name HudWheelScreen
extends SubViewport
## 方向盤上的螢幕（駕駛艙視角）：轉速燈條、檔位、車速。
## 畫在 SubViewport 裡，再由 CockpitRig 貼到車模的螢幕上。只有車載視角看得到，
## 其他視角不重畫。

const SIZE := Vector2i(480, 278)   ## 長寬比約等於四台車的螢幕（97 × 56 mm）
const SEGMENTS := 12

var car: CarController
var camera: RaceCamera
var _face := Control.new()


func _init() -> void:
	size = SIZE
	render_target_update_mode = SubViewport.UPDATE_ONCE
	_face.size = SIZE
	_face.draw.connect(_draw_face)
	add_child(_face)


func _process(_d: float) -> void:
	if camera == null or not camera.is_onboard():
		return
	_face.queue_redraw()
	render_target_update_mode = SubViewport.UPDATE_ONCE


func _draw_face() -> void:
	_face.draw_rect(Rect2(Vector2.ZERO, SIZE), UiStyle.BG)
	if car == null:
		return
	# 轉速燈條
	var lit := HudDash.rev_lit(car, SEGMENTS)
	var limiter := HudDash.shift_flash(car)
	var pitch := (SIZE.x - 32.0) / SEGMENTS
	for i in SEGMENTS:
		var c := HudDash.rev_color(i, lit, SEGMENTS, limiter)
		UiStyle.draw_round_rect(_face, Rect2(16.0 + i * pitch, 14, pitch - 6.0, 30), c, 6)
	# 檔位
	var g := Rect2(16, 60, 168, 202)
	UiStyle.draw_round_rect(_face, g, UiStyle.ACCENT, 22)
	_face.draw_string(UiStyle.display(), Vector2(g.position.x, 224), HudDash.gear_text(car.gear), HORIZONTAL_ALIGNMENT_CENTER, g.size.x, 176, UiStyle.ON_ACCENT)
	# 車速
	_face.draw_string(UiStyle.mono(), Vector2(192, 188), str(int(round(car.speed_kmh))), HORIZONTAL_ALIGNMENT_RIGHT, 272, 146, UiStyle.TEXT)
	_face.draw_string(UiStyle.mono_wide(), Vector2(192, 248), "KM/H", HORIZONTAL_ALIGNMENT_RIGHT, 268, 38, UiStyle.TEXT_DIM)
