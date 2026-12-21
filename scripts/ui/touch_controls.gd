class_name TouchControls
extends CanvasLayer
## iPad / 觸控螢幕的駕駛介面（多點觸控）：
## - 左半邊：浮動轉向搖桿，手指按下的位置就是中心，左右拖曳 = 類比轉向
## - 右下：煞車、油門踏板（可同時按著轉向）
## - 右側：暫停、視角、重置；手排時多出升 / 降檔
## - 暫停時：中央大按鈕「繼續 / 重置賽車 / 回選單 / 語言」
## 按鈕以 InputEventAction 送出，跟鍵盤 / 手把走同一套 InputMap 動作，Race 不用另外處理。
## 只在有觸控螢幕（iPad）或用 `-- --touch` 啟動時出現；改用手把 / 方向盤時自動隱藏，再摸螢幕就回來。

## 轉向搖桿：手指離中心這麼多（畫面單位）就是打滿。
const STEER_RANGE := 170.0
const KNOB_R := 64.0
const BASE_R := 190.0
const BTN := 104.0
const MARGIN := 28.0

var car: CarController
var hud: Hud

var _root: Control
## 觸控編號 -> 目前控制的東西（&"steer"、&"accelerate"、&"brake" 或按鈕名）
var _touches := {}
var _steer_origin := Vector2.ZERO
var _steer_pos := Vector2.ZERO
var _steer_index := -1
var _shown := true
var _paused := false


static func wanted() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") \
		or OS.get_cmdline_user_args().has("--touch")


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.draw.connect(_draw_controls)
	add_child(_root)
	InputSetup.device_changed.connect(_on_device_changed)
	I18n.changed.connect(func(_l): _root.queue_redraw())
	if hud:
		hud.set_touch_layout(true)


func bind(p_car: CarController, p_hud: Hud) -> void:
	car = p_car
	hud = p_hud


func _exit_tree() -> void:
	_release_all()


# --- 版面（隨畫面比例變動：iPad 4:3 時畫布會比 1920x1080 高） ---------------

func _size() -> Vector2:
	return _root.get_rect().size if _root else Vector2(1920, 1080)


func _pedal_rects() -> Dictionary:
	var s := _size()
	var thr := Rect2(s.x - MARGIN - 210.0, s.y - MARGIN - 400.0, 210.0, 400.0)
	var brk := Rect2(thr.position.x - 24.0 - 230.0, s.y - MARGIN - 290.0, 230.0, 290.0)
	return {&"accelerate": thr, &"brake": brk}


## 右側一排小按鈕（地圖卡下方）。
func _side_buttons() -> Array:
	var s := _size()
	var items := [[&"pause", "II"], [&"toggle_camera", "CAM"], [&"reset_car", "RESET"]]
	if car and not car.auto_gearbox:
		items.append([&"gear_down", "−"])
		items.append([&"gear_up", "+"])
	var out := []
	var y := 28.0 + HudMapCard.H + 10.0 + 54.0 + 18.0
	var x := s.x - MARGIN - BTN
	for it in items:
		out.append([it[0], it[1], Rect2(x, y, BTN, BTN)])
		x -= BTN + 14.0
	return out


## 暫停選單的大按鈕（畫面中央偏下）。
func _pause_buttons() -> Array:
	var s := _size()
	var items := [[&"pause", "RESUME"], [&"reset_car", "RESET CAR"], [&"back_to_menu", "MENU"], [&"toggle_language", "中文 / EN"]]
	var w := 300.0
	var h := 96.0
	var gap := 24.0
	var total := items.size() * w + (items.size() - 1) * gap
	var x := (s.x - total) * 0.5
	var y := s.y * 0.5 + 110.0
	var out := []
	for it in items:
		out.append([it[0], it[1], Rect2(x, y, w, h)])
		x += w + gap
	return out


func _steer_zone() -> Rect2:
	var s := _size()
	return Rect2(0, s.y * 0.3, s.x * 0.45, s.y * 0.7)


# --- 輸入 -------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
	elif event is InputEventScreenDrag:
		if _touches.get(event.index) == &"steer":
			_steer_pos = event.position
			_apply_steer()
			_root.queue_redraw()


func _touch_down(index: int, pos: Vector2) -> void:
	if not _shown:
		_shown = true
		visible = true
		if hud:
			hud.set_touch_layout(true)
	var buttons := _pause_buttons() if _paused else _side_buttons()
	for b in buttons:
		if (b[2] as Rect2).grow(10.0).has_point(pos):
			_touches[index] = b[0]
			_send_action(b[0])
			_root.queue_redraw()
			return
	if _paused:
		return
	var pedals := _pedal_rects()
	for action in pedals:
		if (pedals[action] as Rect2).grow(14.0).has_point(pos):
			_touches[index] = action
			Input.action_press(action, 1.0)
			_root.queue_redraw()
			return
	if _steer_index < 0 and _steer_zone().has_point(pos):
		_touches[index] = &"steer"
		_steer_index = index
		_steer_origin = pos
		_steer_pos = pos
		_apply_steer()
		_root.queue_redraw()


func _touch_up(index: int) -> void:
	var what: Variant = _touches.get(index)
	_touches.erase(index)
	if what == null:
		return
	if what == &"steer":
		_steer_index = -1
		Input.action_release(&"steer_left")
		Input.action_release(&"steer_right")
	elif what == &"accelerate" or what == &"brake":
		Input.action_release(what)
	_root.queue_redraw()


func _apply_steer() -> void:
	var v := clampf((_steer_pos.x - _steer_origin.x) / STEER_RANGE, -1.0, 1.0)
	if v < 0.0:
		Input.action_press(&"steer_left", -v)
		Input.action_release(&"steer_right")
	elif v > 0.0:
		Input.action_press(&"steer_right", v)
		Input.action_release(&"steer_left")
	else:
		Input.action_release(&"steer_left")
		Input.action_release(&"steer_right")


## 送出一次「按下 + 放開」，Race / I18n 照一般按鍵處理。
func _send_action(action: StringName) -> void:
	if action == &"toggle_language":
		I18n.toggle()
		return
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)


func _release_all() -> void:
	for a in [&"steer_left", &"steer_right", &"accelerate", &"brake"]:
		Input.action_release(a)
	_touches.clear()
	_steer_index = -1


func _on_device_changed(kind: StringName) -> void:
	# 拿起手把 / 方向盤就把觸控介面收起來，避免擋畫面
	if kind != InputSetup.KEYBOARD and _shown:
		_shown = false
		visible = false
		_release_all()
		if hud:
			hud.set_touch_layout(false)


func _process(_delta: float) -> void:
	var p := get_tree().paused
	if p != _paused:
		_paused = p
		_release_all()
		_root.queue_redraw()
	if car and _shown and not _paused:
		_root.queue_redraw()  # 手排 / 自排切換、踏板亮度


# --- 繪製 -------------------------------------------------------------------

func _draw_controls() -> void:
	var font := UiStyle.mono_wide()
	if _paused:
		for b in _pause_buttons():
			_draw_button(b[2], I18n.t(b[1]), _touches.values().has(b[0]), 22, 20)
		return
	# 轉向
	var zone := _steer_zone()
	var center := _steer_origin if _steer_index >= 0 else Vector2(zone.position.x + 300.0, zone.end.y - 260.0)
	var alpha := 1.0 if _steer_index >= 0 else 0.45
	_root.draw_circle(center, BASE_R, Color(0.075, 0.08, 0.1, 0.45 * alpha))
	_root.draw_arc(center, BASE_R, 0, TAU, 64, Color(1, 1, 1, 0.18 * alpha), 3.0, true)
	var knob := center
	if _steer_index >= 0:
		knob.x += clampf(_steer_pos.x - _steer_origin.x, -STEER_RANGE, STEER_RANGE)
	_root.draw_circle(knob, KNOB_R, Color(UiStyle.CYAN, 0.55 * alpha))
	_root.draw_string(font, center + Vector2(-BASE_R, BASE_R + 34.0), I18n.t("◀  STEER  ▶"),
		HORIZONTAL_ALIGNMENT_CENTER, BASE_R * 2.0, 18, Color(1, 1, 1, 0.5 * alpha))
	# 踏板
	var pedals := _pedal_rects()
	var held: Array = _touches.values()
	_draw_pedal(pedals[&"brake"], I18n.t("BRAKE"), UiStyle.RED, held.has(&"brake"))
	_draw_pedal(pedals[&"accelerate"], I18n.t("THROTTLE"), UiStyle.GREEN, held.has(&"accelerate"))
	# 右側按鈕
	for b in _side_buttons():
		_draw_button(b[2], I18n.t(b[1]), held.has(b[0]), BTN * 0.5, 18)


func _draw_pedal(r: Rect2, text: String, color: Color, pressed: bool) -> void:
	UiStyle.draw_round_rect(_root, r, Color(color, 0.55 if pressed else 0.22), 28, Color(color, 0.9 if pressed else 0.5))
	_root.draw_string(UiStyle.mono_wide(), Vector2(r.position.x, r.get_center().y + 8.0), text,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 22, UiStyle.TEXT)


func _draw_button(r: Rect2, text: String, pressed: bool, radius: float, font_size: int) -> void:
	UiStyle.draw_round_rect(_root, r, Color(1, 1, 1, 0.22) if pressed else UiStyle.PANEL, int(radius), UiStyle.LINE)
	_root.draw_string(UiStyle.mono_wide(), Vector2(r.position.x, r.get_center().y + font_size * 0.38), text,
		HORIZONTAL_ALIGNMENT_CENTER, r.size.x, font_size, UiStyle.TEXT)
