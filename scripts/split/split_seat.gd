class_name SplitSeat
extends Control
## 分割畫面的一格：一台車、一個攝影機、一位玩家和他的資訊。
## 沒有手把時由 AI 代開，接上手把就換人。

## 轉向 / 油門 / 煞車條的大小
const BAR := Vector2(150, 10)
## 下方那塊：大小，以及兩個模式燈（和單人的儀表共用）縮小的倍率
const DASH := Vector2(400, 92)
const RING_SCALE := 0.72
const STRAIGHT_SCALE := 0.8

var number := 0
var entry: RaceEntry
var director: RaceDirector
var view := SubViewport.new()
var camera := RaceCamera.new()
## 開這台車的人；null = AI 代開
var driver: PadDriver
## 曾經接上過手把（提示要寫「斷線」而不是「請接上」）
var lost := false
## 上一支手把的編號，切換畫面數之後才能回到自己的車
var last_pad := -1

var _ai: AiDriver
var _picture := TextureRect.new()
var _overlay := Control.new()
var _overtake := HudOvertakeLight.new()
var _straight := HudStraightLight.new()
var _reset_down := false


func setup(p_number: int, p_entry: RaceEntry, p_director: RaceDirector) -> void:
	number = p_number
	entry = p_entry
	director = p_director
	_ai = entry.ai
	name = "Seat%d" % number
	entry.driver_name = "P%d" % number
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	# 沒有自己的 World3D，所以畫的是同一個比賽場景
	view.audio_listener_enable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	camera.target = entry.car
	view.add_child(camera)
	_picture.texture = view.get_texture()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	for c: Control in [_picture, _overlay]:
		c.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		c.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(c)
	_overlay.draw.connect(_draw_overlay)
	_overtake.scale = Vector2.ONE * RING_SCALE
	_straight.scale = Vector2.ONE * STRAIGHT_SCALE
	for light: HudModeLight in [_overtake, _straight]:
		light.car = entry.car
		_overlay.add_child(light)


func pad() -> int:
	return driver.gamepad.only if driver else -1


## 把車交給這支手把；-1 = 還給 AI。
func give_to(device: int) -> void:
	if device == pad():
		return
	lost = device < 0
	if device < 0:
		driver = null
		if entry.finished:
			return
		entry.ai = _ai
		entry.car.driver = _ai
		return
	last_pad = device
	driver = PadDriver.new(device)
	if entry.finished:
		return
	entry.ai = null
	entry.car.driver = driver


## 完賽：車子交給 AI 慢慢繞場，手把留著等下一場。
func retire() -> void:
	_ai.pace = 0.8
	_ai.power = 0.7
	entry.ai = _ai
	entry.car.driver = _ai


## 名稱：有人開過就是玩家，不管後來手把有沒有斷線。
func player_name() -> String:
	return "P%d" % number if last_pad >= 0 else "P%d · AI" % number


## 藏起來的格子不能繼續畫 3D，否則減少畫面數不會變快。
func show_view(on: bool) -> void:
	visible = on
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	view.audio_listener_enable_3d = on


func _process(_delta: float) -> void:
	# 用實際像素當解析度；介面座標是 1920 寬的設計尺寸，直接拿來用在 iPad 上會糊
	var px := Vector2i((size * get_viewport().get_screen_transform().get_scale()).round())
	if px.x > 1 and px.y > 1 and view.size != px:
		view.size = px
	_overtake.position = _dash_corner() + Vector2(4, 4)
	_overtake.names_button = 1 if driver else -1
	_straight.position = _dash_corner() + Vector2(204 - HudStraightLight.W * STRAIGHT_SCALE, 60)
	_overlay.queue_redraw()
	if driver == null or entry.finished or get_tree().paused:
		return
	var down := driver.is_down(&"reset_car")
	if down and not _reset_down and director.running:
		director.rescue(entry)
		camera.snap()
	_reset_down = down


func _dash_corner() -> Vector2:
	return Vector2((size.x - DASH.x) * 0.5, size.y - DASH.y - 14.0)


func status() -> String:
	if driver:
		var pad_name := Input.get_joy_name(pad())
		return pad_name if pad_name else I18n.t("GAMEPAD")
	return I18n.t("GAMEPAD LOST · AI DRIVING" if lost else "CONNECT A GAMEPAD · AI DRIVING")


func _draw_overlay() -> void:
	var o := _overlay
	var color: Color = SplitPlayer.COLORS[number - 1]
	var w := o.size.x
	# 左上：哪位玩家、哪支手把
	var text := status()
	var text_w := minf(UiStyle.body().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x, w * 0.5)
	UiStyle.draw_round_rect(o, Rect2(16, 16, 84 + text_w, 44), UiStyle.PANEL, 14)
	o.draw_string(UiStyle.display(), Vector2(30, 48), "P%d" % number, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, color)
	o.draw_string(UiStyle.body(), Vector2(78, 45), text, HORIZONTAL_ALIGNMENT_LEFT, text_w + 1, 18, UiStyle.TEXT if driver else UiStyle.YELLOW)
	# 右上：名次與圈數
	UiStyle.draw_round_rect(o, Rect2(w - 156, 16, 140, 70), UiStyle.PANEL, 14)
	o.draw_string(UiStyle.display(), Vector2(w - 156, 54), "P%d/%d" % [entry.position, director.entries.size()], HORIZONTAL_ALIGNMENT_CENTER, 140, 32, UiStyle.TEXT)
	o.draw_string(UiStyle.mono(), Vector2(w - 156, 77), _lap_text(), HORIZONTAL_ALIGNMENT_CENTER, 140, 15, UiStyle.TEXT_DIM)
	# 下方：檔位（外圈是超車模式的電量）、車速、直線模式燈，以及轉向 / 油門 / 煞車（看得出哪支手把在控制哪一格）
	var car := entry.car
	var box := Rect2(_dash_corner(), DASH)
	UiStyle.draw_round_rect(o, box, UiStyle.PANEL, 14)
	var gear_at := _overtake.position + HudOvertakeLight.CENTER * RING_SCALE
	o.draw_set_transform(gear_at, 0.0, Vector2.ONE * RING_SCALE)
	HudOvertakeLight.draw_ring(o, Vector2.ZERO, 1.0, Color(1, 1, 1, 0.1))
	o.draw_set_transform(Vector2.ZERO)
	o.draw_string(UiStyle.display(), gear_at + Vector2(-40, 5), HudDash.gear_text(car.gear), HORIZONTAL_ALIGNMENT_CENTER, 80, 48, color)
	o.draw_string(UiStyle.mono(), box.position + Vector2(104, 50), str(roundi(car.speed_kmh)), HORIZONTAL_ALIGNMENT_RIGHT, 100, 40, UiStyle.TEXT)
	var at := box.position + Vector2(230, 22)
	_draw_bar(at, 0.5 + minf(car.command.steer, 0.0) * 0.5, 0.5 + maxf(car.command.steer, 0.0) * 0.5, UiStyle.TEXT)
	_draw_bar(at + Vector2(0, 19), 0.0, car.command.throttle, UiStyle.GOOD)
	_draw_bar(at + Vector2(0, 38), 0.0, car.command.brake, UiStyle.RED)
	_draw_message()


func _lap_text() -> String:
	var laps := director.settings.laps
	if laps <= 0:
		return I18n.f("LAP %d", entry.current_lap())
	return I18n.f("LAP %d/%d", [mini(entry.current_lap(), laps), laps])


## 畫面中間的大字：完賽名次、最後一圈、超出賽道（各顯示 3 秒）。
func _draw_message() -> void:
	var laps := director.settings.laps
	var text := ""
	if entry.finished:
		text = I18n.f("FINISH · P%d", entry.position)
	elif laps > 1 and entry.laps_done == laps - 1 and director.time - entry.lap_start < 3.0:
		text = I18n.t("FINAL LAP")
	if driver and not entry.finished and director.time - entry.track_limits_at < 3.0:
		var warning := entry.track_limits_text()
		var y := _overlay.size.y * 0.4 + 44.0
		var color := UiStyle.TEXT if entry.track_limits < RaceDirector.LIMITS_WARNING else (UiStyle.RED if entry.penalty > 0.0 else UiStyle.YELLOW)
		_overlay.draw_string_outline(UiStyle.body(), Vector2(0, y), warning, HORIZONTAL_ALIGNMENT_CENTER, _overlay.size.x, 24, 8, Color(0, 0, 0, 0.7))
		_overlay.draw_string(UiStyle.body(), Vector2(0, y), warning, HORIZONTAL_ALIGNMENT_CENTER, _overlay.size.x, 24, color)
	if text.is_empty():
		return
	var at := Vector2(0, _overlay.size.y * 0.4)
	_overlay.draw_string_outline(UiStyle.display(), at, text, HORIZONTAL_ALIGNMENT_CENTER, _overlay.size.x, 64, 12, Color(0, 0, 0, 0.7))
	_overlay.draw_string(UiStyle.display(), at, text, HORIZONTAL_ALIGNMENT_CENTER, _overlay.size.x, 64, SplitPlayer.COLORS[number - 1])


func _draw_bar(at: Vector2, from: float, to: float, color: Color) -> void:
	_overlay.draw_rect(Rect2(at, BAR), UiStyle.PANEL_INNER)
	_overlay.draw_rect(Rect2(at + Vector2(BAR.x * from, 0), Vector2(BAR.x * (to - from), BAR.y)), color)
