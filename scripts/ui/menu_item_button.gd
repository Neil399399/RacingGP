class_name MenuItemButton
extends Button
## 選單的大按鈕（首頁選單、暫停選單共用）：左邊文字、右邊快捷鍵提示。
## 滑鼠移上去就取得焦點，滑鼠 / 鍵盤 / 手把選到的樣子一致（整顆變主色）。

const MIN_SIZE := Vector2(520, 64)

var key_label: Label

var _normal: StyleBoxFlat
var _hover: StyleBoxFlat
var _active: StyleBoxFlat


## primary：主要動作（沒選到時也有主色外框）。
func _init(primary := false) -> void:
	custom_minimum_size = MIN_SIZE
	focus_mode = Control.FOCUS_ALL
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_theme_font_override(&"font", UiStyle.body())
	add_theme_font_size_override(&"font_size", 24)
	add_theme_color_override(&"font_focus_color", UiStyle.ON_ACCENT)
	add_theme_color_override(&"font_hover_pressed_color", UiStyle.ON_ACCENT)
	add_theme_color_override(&"font_pressed_color", UiStyle.ON_ACCENT)
	_normal = _box(Color(1, 1, 1, 0.1) if primary else UiStyle.PANEL, UiStyle.ACCENT if primary else UiStyle.LINE)
	_hover = _box(Color(1, 1, 1, 0.16), UiStyle.ACCENT)
	_active = _box(UiStyle.ACCENT, UiStyle.ACCENT)
	add_theme_stylebox_override(&"pressed", _active)
	add_theme_stylebox_override(&"hover_pressed", _active)
	add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())

	key_label = UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.TEXT_DIM)
	key_label.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	key_label.offset_left = -220
	key_label.offset_right = -26
	key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	key_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(key_label)

	_set_look(false)
	# 鍵盤 / 手把選到的按鈕整顆變主色（focus 樣式只是疊一層外框，不夠明顯）
	focus_entered.connect(_set_look.bind(true))
	focus_exited.connect(_set_look.bind(false))
	gui_input.connect(_on_gui_input)


## 滑鼠真的在按鈕上移動才搶焦點。不用 mouse_entered：選單剛出現、按鈕還沒排好位置時，
## 靜止的游標也會觸發它，首頁一打開就可能選到「離開遊戲」。
func _on_gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion and motion.relative != Vector2.ZERO and not has_focus():
		grab_focus()


## 讓一組按鈕的上下焦點循環移動。
static func link_focus(buttons: Array[Button]) -> void:
	for i in buttons.size():
		var b := buttons[i]
		var prev := b.get_path_to(buttons[wrapi(i - 1, 0, buttons.size())])
		var next := b.get_path_to(buttons[wrapi(i + 1, 0, buttons.size())])
		b.focus_neighbor_top = prev
		b.focus_neighbor_bottom = next
		b.focus_previous = prev
		b.focus_next = next


func _set_look(focused: bool) -> void:
	add_theme_stylebox_override(&"normal", _active if focused else _normal)
	add_theme_stylebox_override(&"hover", _active if focused else _hover)
	var fc := UiStyle.ON_ACCENT if focused else UiStyle.TEXT
	add_theme_color_override(&"font_color", fc)
	add_theme_color_override(&"font_hover_color", fc)
	key_label.add_theme_color_override(&"font_color", Color(UiStyle.ON_ACCENT, 0.7) if focused else UiStyle.TEXT_DIM)


func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := UiStyle.panel(16, bg)
	sb.border_color = border
	sb.shadow_size = 0
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	return sb
