extends Check
## 檢查介面字型：遊戲裡所有文字都在內建字型裡（不靠系統字型），而且數字等寬。
## 用法：godot --headless res://tests/ui_font_check.tscn


func _run() -> void:
	var text := "0123456789:.+-%°"
	for key: String in I18n.ZH:
		text += key + I18n.ZH[key]
	for t in GameState.get_catalog().tracks:
		text += t.display_name + t.location
	var latin := load(UiStyle.LATIN_FONT_PATH) as FontFile
	var chinese := load(UiStyle.CHINESE_FONT_PATH) as FontFile
	var missing := {}
	for c in text:
		if c.unicode_at(0) >= 32 and not latin.has_char(c.unicode_at(0)) and not chinese.has_char(c.unicode_at(0)):
			missing[c] = true
	expect(missing.is_empty(), "every character is in the bundled fonts (missing: %s; run tools/make_ui_fonts.py)" % "".join(missing.keys()))
	for font: Font in [UiStyle.display(), UiStyle.mono(), UiStyle.mono_wide()]:
		var widths := {}
		for d in "0123456789":
			widths[font.get_string_size(d.repeat(20), HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x] = true
		expect(widths.size() == 1, "all digits are equally wide %s" % [widths.keys()])
	var thin := UiStyle._weighted(UiStyle.LATIN_FONT_PATH, 200).get_string_size("RACING", HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x
	expect(UiStyle.display().get_string_size("RACING", HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x > thin, "headings use the heavy weight")
