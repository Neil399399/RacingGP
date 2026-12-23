class_name StepperRow
extends PanelContainer
## 一列設定：左邊名稱，右邊「◀ 數值 ▶」。取得焦點時整列亮起。

signal changed(step: int)

var id: StringName
var key := ""
var label: Label
var value: Label
var _prev: Button
var _next: Button


func _init(p_id: StringName, p_key: String) -> void:
	id = p_id
	key = p_key
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(0, 84)
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(box)
	label = UiStyle.label("", UiStyle.body(), 24)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_FILL
	box.add_child(label)
	_prev = _arrow("◀", -1)
	box.add_child(_prev)
	value = UiStyle.label("", UiStyle.display(), 30)
	value.custom_minimum_size = Vector2(330, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.size_flags_vertical = Control.SIZE_FILL
	box.add_child(value)
	_next = _arrow("▶", 1)
	box.add_child(_next)
	focus_entered.connect(_set_look.bind(true))
	focus_exited.connect(_set_look.bind(false))
	_set_look(false)


func _arrow(text: String, step: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(72, 60)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UiStyle.make_secondary(b)
	b.pressed.connect(func():
		grab_focus()
		changed.emit(step))
	return b


func show_value(text: String, can_prev: bool, can_next: bool) -> void:
	value.text = text
	_prev.modulate.a = 1.0 if can_prev else 0.25
	_next.modulate.a = 1.0 if can_next else 0.25


## 一列設定的外框；取得焦點時亮起。
static func look(focused: bool) -> StyleBoxFlat:
	var sb := UiStyle.panel(18, Color(1, 1, 1, 0.1) if focused else UiStyle.PANEL_SOLID)
	sb.shadow_size = 0
	sb.border_color = UiStyle.ACCENT if focused else UiStyle.LINE
	sb.set_border_width_all(2 if focused else 1)
	sb.content_margin_left = 28
	sb.content_margin_right = 14
	return sb


func _set_look(focused: bool) -> void:
	add_theme_stylebox_override(&"panel", look(focused))
	value.add_theme_color_override(&"font_color", UiStyle.ACCENT if focused else UiStyle.TEXT)


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_left", true):
		changed.emit(-1)
		accept_event()
	elif event.is_action_pressed(&"ui_right", true):
		changed.emit(1)
		accept_event()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		grab_focus()
		accept_event()
