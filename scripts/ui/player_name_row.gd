class_name PlayerNameRow
extends PanelContainer
## 一列設定：左邊「車手名稱」，右邊可以打字。外觀同 StepperRow，打字時就存檔。
## 選到後按 Enter 或點一下開始打字，再按 Enter / Esc 結束；↑↓ 移到其他項目。

var label: Label
## 取得焦點的是輸入框，不是整列
var edit: LineEdit


func _init() -> void:
	custom_minimum_size = Vector2(0, 84)
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(box)
	label = UiStyle.label("", UiStyle.body(), 24)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_FILL
	box.add_child(label)
	edit = LineEdit.new()
	edit.max_length = PlayerName.MAX_LENGTH
	edit.text = PlayerName.get_saved()
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.custom_minimum_size = Vector2(490, 60)
	edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	edit.add_theme_font_override(&"font", UiStyle.body())
	edit.add_theme_font_size_override(&"font_size", 28)
	edit.add_theme_color_override(&"font_color", UiStyle.TEXT)
	edit.add_theme_color_override(&"font_placeholder_color", UiStyle.TEXT_FAINT)
	edit.add_theme_color_override(&"caret_color", UiStyle.ACCENT)
	edit.add_theme_stylebox_override(&"normal", UiStyle.panel(14, UiStyle.PANEL_INNER))
	edit.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
	edit.text_changed.connect(PlayerName.save)
	edit.focus_entered.connect(_set_look.bind(true))
	edit.editing_toggled.connect(func(on: bool):
		if on:
			edit.caret_column = edit.text.length())  # 接在原本的名稱後面打
	edit.focus_exited.connect(_set_look.bind(false))
	box.add_child(edit)
	_set_look(false)


func _ready() -> void:
	# 左右沒有別的項目，焦點留在原地
	edit.focus_neighbor_left = ^"."
	edit.focus_neighbor_right = ^"."


func update_text() -> void:
	label.text = I18n.t("DRIVER NAME")
	edit.placeholder_text = I18n.t("ENTER A NAME")


func _set_look(focused: bool) -> void:
	add_theme_stylebox_override(&"panel", StepperRow.look(focused))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		edit.grab_focus()
		edit.edit()
		accept_event()
