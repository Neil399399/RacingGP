class_name MainMenu
extends Control
## 首頁選單：影片背景 + 開始比賽 / 生涯 / 分割畫面 / 連線 / 排行榜 / 控制器 / 音量 / 語言 / 離開遊戲。
## 滑鼠、觸控、鍵盤 ↑↓ + Enter、手把十字鍵 + A 都能操作。

const TRACK_SELECT_SCENE := "res://scenes/menu/track_select.tscn"
const LEADERBOARD_SCENE := "res://scenes/menu/leaderboard.tscn"

## [id, 英文文字（I18n 鍵）, 鍵盤快捷鍵提示]
const ITEMS := [
	[&"start", "START RACE", ""],
	[&"career", "CAREER", ""],
	[&"split", "SPLIT SCREEN (TEST)", ""],
	[&"online", "ONLINE RACE (TEST)", ""],
	[&"leaderboard", "ONLINE LEADERBOARD", ""],
	[&"controllers", "CONTROLLERS", "F3"],
	[&"volume", "VOLUME", ""],
	[&"language", "中文 / EN", "F2"],
	[&"quit", "QUIT GAME", ""],
]

var background: MenuBackground
var buttons: Array[Button] = []
var hint: Label
var play_time: Label


func _ready() -> void:
	MenuMusic.play()
	background = MenuBackground.new()
	add_child(background)
	add_child(_scrim())

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override(&"margin_left", 120)
	margin.add_theme_constant_override(&"margin_bottom", 90)
	add_child(margin)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_END
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 12)
	margin.add_child(box)

	box.add_child(UiStyle.label("RACING GP", UiStyle.display(), 120))
	play_time = UiStyle.label("", UiStyle.mono_wide(), 20)
	box.add_child(play_time)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 24)
	box.add_child(gap)
	for it in ITEMS:
		# iPad 的 App 不自己關閉（Apple 的介面規範）
		if it[0] == &"quit" and OS.has_feature("mobile"):
			continue
		var b := VolumeButton.new() if it[0] == &"volume" else MenuItemButton.new(it[0] == &"start")
		b.set_meta(&"id", it[0])
		b.set_meta(&"text_key", it[1])
		b.set_meta(&"shortcut", it[2])
		b.pressed.connect(_on_pressed.bind(it[0]))
		box.add_child(b)
		buttons.append(b)
	MenuItemButton.link_focus(buttons)
	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_DIM)
	box.add_child(hint)
	hint.visible = not TouchControls.wanted()

	_update_text()
	I18n.changed.connect(func(_l): _update_text())
	InputSetup.device_changed.connect(func(_k): _update_text())
	buttons[0].grab_focus()


## 左側壓暗的漸層，不管背景影片多亮，選單文字都看得清楚。
func _scrim() -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, Color(UiStyle.BG, 0.88))
	g.set_color(1, Color(UiStyle.BG, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_to = Vector2(0.65, 0)
	var r := TextureRect.new()
	r.texture = tex
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _update_text() -> void:
	var joy := InputSetup.is_using_joypad()
	for b: MenuItemButton in buttons:
		b.text = I18n.t(b.get_meta(&"text_key"))
		b.key_label.text = "" if joy or TouchControls.wanted() else b.get_meta(&"shortcut")
	hint.text = I18n.t("D-PAD SELECT · A CONFIRM" if joy else "↑↓ SELECT · ENTER CONFIRM")


func _on_pressed(id: StringName) -> void:
	match id:
		&"start", &"split":
			GameState.split_screen = id == &"split"
			GameState.split_players.clear()
			get_tree().change_scene_to_file(TRACK_SELECT_SCENE)
		&"career":
			GameState.split_screen = false
			get_tree().change_scene_to_file(Career.HUB_SCENE if Career.load_saved() else Career.NEW_SEASON_SCENE)
		&"online":
			GameState.split_screen = false
			get_tree().change_scene_to_file(Online.LOBBY_SCENE)
		&"leaderboard":
			get_tree().change_scene_to_file(LEADERBOARD_SCENE)
		&"controllers":
			InputSetup.open_controller_setup()
		&"volume":
			Volume.toggle_mute()
		&"language":
			I18n.toggle()
		&"quit":
			get_tree().quit()


func _process(_delta: float) -> void:
	play_time.text = "%s  %s" % [I18n.t("PLAY TIME"), PlayTime.text()]
	# 控制器設定關掉後焦點會不見，重新抓回來
	if get_viewport().gui_get_focus_owner() == null and not InputSetup.is_controller_setup_open():
		buttons[0].grab_focus()
