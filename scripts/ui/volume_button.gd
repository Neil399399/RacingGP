class_name VolumeButton
extends MenuItemButton
## 選單裡的音量：左邊名稱，右邊音量條與百分比。
## ←→（手把十字鍵 / 搖桿）調整，也可以在音量條上點或拖曳；按下按鈕是靜音 / 取消靜音（由選單接 pressed）。

const BAR_WIDTH := 210.0
const BAR_HEIGHT := 8.0
## 音量條左右多留一點可以點的範圍，手指才容易拖到 0% 和 100%
const BAR_MARGIN := 16.0

var bar: Control
var value: Label


func _init() -> void:
	super()
	bar = Control.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	bar.offset_right = -98
	bar.offset_left = bar.offset_right - BAR_WIDTH - BAR_MARGIN * 2.0
	bar.draw.connect(_draw_bar)
	bar.gui_input.connect(_on_bar_input)
	add_child(bar)
	value = UiStyle.label("", UiStyle.mono(), 18)
	value.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	value.offset_left = -98
	value.offset_right = -26
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(value)
	focus_entered.connect(_update)
	focus_exited.connect(_update)


func _ready() -> void:
	Volume.changed.connect(func(_p): _update())
	_update()


func _update() -> void:
	value.text = "%d%%" % Volume.percent
	value.add_theme_color_override(&"font_color", UiStyle.ON_ACCENT if has_focus() else UiStyle.TEXT)
	bar.queue_redraw()


func _draw_bar() -> void:
	var front := UiStyle.ON_ACCENT if has_focus() else UiStyle.ACCENT
	var y := bar.size.y * 0.5
	var filled := BAR_WIDTH * Volume.percent / 100.0
	bar.draw_rect(Rect2(BAR_MARGIN, y - BAR_HEIGHT * 0.5, BAR_WIDTH, BAR_HEIGHT), Color(front, 0.25))
	bar.draw_rect(Rect2(BAR_MARGIN, y - BAR_HEIGHT * 0.5, filled, BAR_HEIGHT), front)
	bar.draw_circle(Vector2(BAR_MARGIN + filled, y), 9.0, front, true, -1.0, true)


func _gui_input(event: InputEvent) -> void:
	for it: Array in [[&"ui_left", -1], [&"ui_right", 1]]:
		if event.is_action_pressed(it[0], true):
			Volume.choose(Volume.percent + it[1] * Volume.STEP)
			accept_event()


## 拖曳時即時變更，放開才存檔與試聽。
func _on_bar_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	var motion := event as InputEventMouseMotion
	if click and click.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
		_set_from_x(click.position.x)
		if not click.pressed:
			Volume.choose(Volume.percent)
		bar.accept_event()
	elif motion and motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_set_from_x(motion.position.x)
		bar.accept_event()
	elif motion:
		_on_gui_input(motion)  # 滑過音量條和滑過按鈕其他地方一樣會選到


func _set_from_x(x: float) -> void:
	Volume.percent = roundi((x - BAR_MARGIN) / BAR_WIDTH * 100.0)
