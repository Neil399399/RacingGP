extends Check
## Headless 測試：只用手把在賽道選擇上下選。十字鍵、搖桿、另一支裝置的軸停在底、開過 F3 之後都要選得動；切成中文時賽道名稱跟著換。
## 用法：godot --headless res://tests/track_select_check.tscn

const TRACK_SELECT := "res://scenes/menu/track_select.tscn"
const GAME_NAME := "RacingGP"  ## 測試賽道的地點，不用翻
const PAD := 0
const OTHER := 1  ## 軸停在底的另一支裝置（沒認出來的方向盤、飄移的搖桿）

var _list: ItemList


func _tap(button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = PAD
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await frames(3)


func _stick(value: float, device := PAD) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = JOY_AXIS_LEFT_Y
	ev.axis_value = value
	Input.parse_input_event(ev)
	await frames(3)


func _selected() -> int:
	return _list.get_selected_items()[0]


func _run() -> void:
	survive_scene_changes()
	InputSetup.set_device_kind(PAD, InputSetup.JOYPAD)
	InputSetup.set_device_kind(OTHER, InputSetup.JOYPAD)
	get_tree().change_scene_to_file(TRACK_SELECT)
	await wait(0.3)
	_list = get_tree().current_scene.list

	await _tap(JOY_BUTTON_DPAD_DOWN)
	await _tap(JOY_BUTTON_DPAD_DOWN)
	expect(_selected() == 2, "D-pad down selects the next track (%d)" % _selected())
	await _tap(JOY_BUTTON_DPAD_UP)
	expect(_selected() == 1, "D-pad up selects the previous one (%d)" % _selected())

	for v: float in [0.3, 0.6, 0.9, 1.0, 0.8, 1.0]:
		await _stick(v)
	expect(_selected() == 2, "one push of the stick moves one track (%d)" % _selected())
	await _stick(0.0)
	await _stick(1.0)
	expect(_selected() == 3, "pushing again moves again (%d)" % _selected())
	await _stick(0.0)

	for rest: float in [1.0, -1.0]:
		await _stick(rest, OTHER)
		_list.select(5)
		await _tap(JOY_BUTTON_DPAD_DOWN)
		await _tap(JOY_BUTTON_DPAD_DOWN)
		expect(_selected() == 7, "D-pad down works while another device rests at %+.0f (%d)" % [rest, _selected()])
		await _tap(JOY_BUTTON_DPAD_UP)
		expect(_selected() == 6, "D-pad up works too (%d)" % _selected())
		await _stick(1.0)
		await _stick(0.0)
		expect(_selected() == 7, "and so does the stick (%d)" % _selected())

	InputSetup.open_controller_setup()
	await frames(3)
	InputSetup._overlay.close()
	await frames(3)
	expect(_list.has_focus(), "closing the controller setup gives the list its focus back")
	await _tap(JOY_BUTTON_DPAD_DOWN)
	expect(_selected() == 8, "D-pad down works after F3 (%d)" % _selected())

	for i in _list.item_count:
		await _tap(JOY_BUTTON_DPAD_DOWN)
	expect(_selected() == _list.item_count - 1, "D-pad down reaches the last track")
	_check_chinese_names()


func _check_chinese_names() -> void:
	var tracks := GameState.get_catalog().tracks
	var missing := PackedStringArray()
	for t in tracks:
		for text: String in [t.display_name, t.location]:
			if text != GAME_NAME and not I18n.ZH.has(text):
				missing.append(text)
	expect(missing.is_empty(), "every circuit and place has a Chinese name (missing: %s)" % ", ".join(missing))
	var page := get_tree().current_scene
	var last := tracks[-1]
	I18n.set_language(I18n.ZH_TW)
	expect(_list.get_item_text(_list.item_count - 1).ends_with(I18n.ZH[last.display_name]), "the list shows Chinese names")
	expect(page.name_label.text == I18n.ZH[last.display_name], "so does the card")
	expect(page.info_label.text.begins_with(last.display_name), "with the original name below")
	I18n.set_language(I18n.EN)
	expect(_list.get_item_text(_list.item_count - 1).ends_with(last.display_name), "switching back shows the original names")
