class_name HudKeyHints
extends Control
## 左下按鍵提示列（依目前輸入裝置切換）。

const KEYBOARD := [["ESC", "Pause"], ["C", "Camera"], ["L", "Line"], ["R", "Reset"]]
const JOYPAD := [["START", "Pause"], ["Y", "Camera"], ["BACK", "Reset"]]
const WHEEL := [["PADDLES", "Shift"], ["F3", "Controllers"], ["ESC", "Pause"], ["R", "Reset"]]


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(440, 52)
	size = custom_minimum_size


func _ready() -> void:
	InputSetup.device_changed.connect(func(_k): queue_redraw())
	I18n.changed.connect(func(_l): queue_redraw())


func _draw() -> void:
	var wide := UiStyle.mono_wide()
	var body := UiStyle.body()
	var items: Array = KEYBOARD
	if InputSetup.is_using_joypad():
		items = JOYPAD
	elif InputSetup.is_using_wheel():
		items = WHEEL
	# 先量寬度
	var x := 14.0
	var parts := []
	for it in items:
		var kw := wide.get_string_size(I18n.t(it[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 18.0
		var lw := body.get_string_size(I18n.t(it[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		parts.append([x, kw, lw])
		x += kw + 8.0 + lw + 14.0
	UiStyle.draw_round_rect(self, Rect2(0, 0, x, 52), UiStyle.PANEL, 26, UiStyle.LINE)
	for i in items.size():
		var p: Array = parts[i]
		var kr := Rect2(p[0], 12, p[1], 28)
		UiStyle.draw_round_rect(self, kr, Color(1, 1, 1, 0.08), 14, UiStyle.LINE)
		draw_string(wide, Vector2(kr.position.x, 31), I18n.t(items[i][0]), HORIZONTAL_ALIGNMENT_CENTER, kr.size.x, 12, UiStyle.TEXT)
		draw_string(body, Vector2(kr.end.x + 8.0, 32), I18n.t(items[i][1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiStyle.TEXT)
