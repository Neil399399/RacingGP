class_name SplitSeatCard
extends Control
## 玩家入座頁的一格：大車模、性能條、輪胎與準備狀態。只負責顯示，按鍵由 SplitSeats 處理。

const STRIP := 158.0   ## 下方資訊區的高度
const PAD := 26.0
const TYRE_RADIUS := 27.0

var number := 0
var player: SplitPlayer
var cars: Array[CarDefinition] = []
var tyres: Array[TyreCompound] = []

var _frame := Control.new()
var _preview := CarPreview.new()
var _stats := StatBars.new()
var _overlay := Control.new()


func _init(p_number: int) -> void:
	number = p_number
	mouse_filter = MOUSE_FILTER_IGNORE


func _ready() -> void:
	_preview.fit_width = 6.3
	_stats.color = SplitPlayer.COLORS[number - 1]
	_stats.row_height = 29.0
	_stats.label_width = 178.0
	_stats.font_size = 17
	_frame.draw.connect(_draw_frame)
	_overlay.draw.connect(_draw_overlay)
	for c: Control in [_frame, _preview, _stats, _overlay]:
		add_child(c)
		c.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for c: Control in [_frame, _overlay]:
		c.mouse_filter = MOUSE_FILTER_IGNORE
	_preview.offset_left = 6
	_preview.offset_right = -6
	_preview.offset_top = 40
	_preview.offset_bottom = -STRIP
	_stats.anchor_top = 1.0
	_stats.anchor_right = 0.5
	_stats.offset_left = PAD
	_stats.offset_right = -PAD
	_stats.offset_top = -STRIP + 4
	_stats.offset_bottom = -STRIP + 96
	refresh()


func refresh() -> void:
	_preview.visible = player != null
	_stats.visible = player != null
	if player:
		_preview.show_tyre(player.tyre)
		_preview.show_car(player.car)
		_stats.set_car(player.car, player.tyre, cars, tyres)
	_frame.queue_redraw()
	_overlay.queue_redraw()


func _color() -> Color:
	return SplitPlayer.COLORS[number - 1]


func _draw_frame() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if player == null:
		UiStyle.draw_round_rect(_frame, r, Color(1, 1, 1, 0.03), 22, UiStyle.LINE)
		return
	# 準備好的人外框加粗
	UiStyle.draw_round_rect(_frame, r, _color(), 22)
	UiStyle.draw_round_rect(_frame, r.grow(-5.0 if player.ready else -2.0), UiStyle.PANEL_SOLID, 18)


func _draw_overlay() -> void:
	var o := _overlay
	var w := size.x
	var h := size.y
	var body := UiStyle.body()
	if player == null:
		o.draw_string(UiStyle.display(), Vector2(PAD, 62), "P%d" % number, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, UiStyle.TEXT_FAINT)
		var waiting := InputSetup.gamepads()
		var text := I18n.t("CONNECT A GAMEPAD TO JOIN")
		if not waiting.is_empty():
			text = I18n.f("PRESS  %s  TO JOIN", GamepadBindings.code_label("b0", waiting[-1]))
		o.draw_string(body, Vector2(0, h * 0.5), text, HORIZONTAL_ALIGNMENT_CENTER, w, 42, UiStyle.TEXT)
		o.draw_string(body, Vector2(0, h * 0.5 + 48), I18n.t("EMPTY SEATS ARE DRIVEN BY THE AI"), HORIZONTAL_ALIGNMENT_CENTER, w, 21, UiStyle.TEXT_DIM)
		return
	# 上方：玩家、車名、手把
	var c := _color()
	o.draw_string(UiStyle.display(), Vector2(PAD, 62), "P%d" % number, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, c)
	o.draw_string(UiStyle.display(), Vector2(PAD + 92, 58), player.car.display_name, HORIZONTAL_ALIGNMENT_LEFT, w * 0.55, 34, UiStyle.TEXT)
	o.draw_string(body, Vector2(w * 0.6, 52), Input.get_joy_name(player.device), HORIZONTAL_ALIGNMENT_RIGHT, w * 0.4 - PAD, 18, UiStyle.TEXT_DIM)
	if not player.ready:
		var mid := (h - STRIP + 40.0) * 0.5
		for side: float in [-1.0, 1.0]:
			var tip := Vector2(w * 0.5 + side * (w * 0.5 - 22.0), mid)
			o.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-side * 26, -20), tip + Vector2(-side * 26, 20)]), c)
	# 右下：三種輪胎
	var cell := (w * 0.5 - PAD) / maxi(tyres.size(), 1)
	for i in tyres.size():
		var t := tyres[i]
		var on := t == player.tyre
		var cx := w * 0.5 + cell * (i + 0.5)
		var top := h - STRIP + 4.0
		if on:
			UiStyle.draw_round_rect(o, Rect2(cx - cell * 0.5 + 5, top - 4, cell - 10, 98), Color(1, 1, 1, 0.1), 14, c)
		var ring := Color(t.color, 1.0 if on else 0.4)
		var at := Vector2(cx, top + 32)
		o.draw_circle(at, TYRE_RADIUS, Color(0.07, 0.07, 0.08))
		o.draw_arc(at, TYRE_RADIUS - 4, 0, TAU, 40, ring, 5.0, true)
		o.draw_string(UiStyle.display(), at + Vector2(-30, 8), t.letter, HORIZONTAL_ALIGNMENT_CENTER, 60, 22, ring)
		o.draw_string(body, Vector2(cx - cell * 0.5, top + 84), I18n.t(t.display_name), HORIZONTAL_ALIGNMENT_CENTER, cell, 18, UiStyle.TEXT if on else UiStyle.TEXT_DIM)
	# 最下面：按鍵提示或「準備好了」；按鍵名稱照這支手把（PS 是 × ○）
	var ok := GamepadBindings.code_label("b0", player.device)
	var back := GamepadBindings.code_label("b1", player.device)
	if player.ready:
		UiStyle.draw_round_rect(o, Rect2(w * 0.5 - 100, h - 48, 200, 36), c, 12)
		o.draw_string(body, Vector2(w * 0.5 - 100, h - 22), I18n.t("READY"), HORIZONTAL_ALIGNMENT_CENTER, 200, 22, UiStyle.ON_ACCENT)
		o.draw_string(body, Vector2(w * 0.5 + 120, h - 23), I18n.f("%s  CHANGE", back), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiStyle.TEXT_DIM)
	else:
		o.draw_string(body, Vector2(0, h - 23), I18n.f("←→ CAR  ·  ↑↓ TYRES  ·  %s READY  ·  %s LEAVE", [ok, back]), HORIZONTAL_ALIGNMENT_CENTER, w, 19, UiStyle.TEXT_DIM)
