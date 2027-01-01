extends Control
## 線上排行榜頁：左邊選賽道，右邊是該賽道的排名，下面填車手名稱、加入或退出。
## 鍵盤 / 手把：↑↓ 選賽道，→ 到右邊的按鈕，← 回清單，Esc / B 回首頁。

const HOME_SCENE := "res://scenes/menu/main_menu.tscn"
## 在清單上快速移動時，停下來才讀取
const FETCH_DELAY := 0.25

var title: Label
var list: ItemList
var track_label: Label
var table: LeaderboardTable
var message: Label
var name_row: PlayerNameRow
var note: Label
var back_button: MenuItemButton
var join_button: MenuItemButton
var hint: Label

var _tracks: Array[TrackDefinition] = []
var _index := 0
var _board := {}
## 目前畫面在等哪一次讀取；舊的回答晚到就不理
var _request := 0
var _loading := true
var _name_missing := false


func _ready() -> void:
	MenuMusic.play()
	theme = UiStyle.menu_theme()
	_tracks = GameState.get_catalog().tracks
	_index = maxi(0, _tracks.find(GameState.selected_track))
	_build_ui()
	_apply_language()
	I18n.changed.connect(func(_l): _apply_language())
	Leaderboard.synced.connect(_on_synced)
	list.select(_index)
	list.ensure_current_is_visible()
	list.grab_focus()
	_load_board()
	Leaderboard.sync()  # 補傳沒網路時跑的圈


func _load_board() -> void:
	_request += 1
	var id := _request
	_loading = true
	_board = {}
	_refresh()
	await get_tree().create_timer(FETCH_DELAY).timeout
	if id != _request:
		return
	var board := await Leaderboard.fetch(_tracks[_index])
	if id != _request:
		return
	_board = board
	_loading = false
	_refresh()


func _on_synced() -> void:
	_load_board()


func _select(i: int) -> void:
	_index = i
	GameState.selected_track = _tracks[i]
	_load_board()


func _toggle_joined() -> void:
	if Leaderboard.is_joined():
		Leaderboard.leave()
	elif PlayerName.get_saved() == "":
		_name_missing = true
		name_row.edit.grab_focus()
		name_row.edit.edit()
	else:
		Leaderboard.join()
	_refresh()


func _refresh() -> void:
	var joined := Leaderboard.is_joined()
	var total := int(_board.get("total", 0))
	track_label.text = I18n.t(_tracks[_index].display_name)
	if total > 0:
		track_label.text += "  ·  " + I18n.f("%d DRIVERS", total)
	table.show_board(_board)
	message.visible = total == 0
	if _loading:
		message.text = I18n.t("LOADING")
	elif _board.is_empty():
		message.text = I18n.t("Could not reach the online server. Check your internet connection.")
	else:
		message.text = I18n.t("No lap times on this circuit yet.")
	join_button.text = I18n.t("LEAVE AND REMOVE MY TIMES" if joined else "JOIN THE LEADERBOARD")
	var warn := true
	if PlayerName.get_saved() == "" and (_name_missing or joined):
		note.text = I18n.t("Enter a driver name first.")
	elif joined and not Leaderboard.online and not Leaderboard.is_busy():
		note.text = I18n.t("Your latest lap times are not online yet. They are sent the next time there is a connection.")
	else:
		warn = false
		note.text = I18n.t("Your records are sent automatically. The fastest lap of each driver counts." if joined
			else "Joining sends your driver name, lap times and car setup to the game's server, where every player can see them.")
	note.add_theme_color_override(&"font_color", UiStyle.YELLOW if warn else UiStyle.TEXT_DIM)


func _apply_language() -> void:
	title.text = I18n.t("ONLINE LEADERBOARD")
	for i in _tracks.size():
		list.set_item_text(i, "%s   %s" % [_tracks[i].country_code, I18n.t(_tracks[i].display_name)])
	name_row.update_text()
	back_button.text = I18n.t("◀  BACK")
	hint.text = I18n.t("↑↓ CIRCUIT · ←→ LIST / BUTTONS · ENTER / A CONFIRM · ESC / B BACK · F2 LANGUAGE")
	_refresh()


func _back() -> void:
	if Leaderboard.is_joined():
		Leaderboard.sync()  # 名稱可能改了
	get_tree().change_scene_to_file(HOME_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_back()


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var bg := Panel.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override(&"panel", UiStyle.panel(0, UiStyle.BG, false))
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, 48)
	for side in [&"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 36)
	add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 20)
	margin.add_child(vbox)
	title = UiStyle.label("", UiStyle.display(), 48)
	vbox.add_child(title)
	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override(&"separation", 28)
	vbox.add_child(hbox)

	list = ItemList.new()
	list.custom_minimum_size = Vector2(540, 0)
	for t in _tracks:
		list.add_item("")
	list.item_selected.connect(_select)
	hbox.add_child(list)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override(&"separation", 14)
	hbox.add_child(right)
	track_label = UiStyle.label("", UiStyle.display(), 28)
	right.add_child(track_label)
	table = LeaderboardTable.new()
	right.add_child(table)
	message = UiStyle.label("", UiStyle.body(), 22, UiStyle.TEXT_DIM)
	message.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	table.add_child(message)
	name_row = PlayerNameRow.new()
	name_row.edit.text_changed.connect(func(_text): _refresh())
	name_row.edit.editing_toggled.connect(func(on: bool):
		if not on and Leaderboard.is_joined():
			Leaderboard.sync())
	right.add_child(name_row)
	note = UiStyle.label("", UiStyle.body(), 18, UiStyle.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(note)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 16)
	right.add_child(bottom)
	back_button = MenuItemButton.new()
	back_button.custom_minimum_size = Vector2(200, 64)
	back_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	back_button.pressed.connect(_back)
	bottom.add_child(back_button)
	join_button = MenuItemButton.new(true)
	join_button.custom_minimum_size = Vector2(0, 64)
	join_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	join_button.pressed.connect(_toggle_joined)
	bottom.add_child(join_button)

	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	vbox.add_child(hint)

	list.focus_neighbor_right = list.get_path_to(join_button)
	join_button.focus_neighbor_left = join_button.get_path_to(back_button)
	back_button.focus_neighbor_left = back_button.get_path_to(list)
	back_button.focus_neighbor_right = back_button.get_path_to(join_button)
	for b: Button in [back_button, join_button]:
		b.focus_neighbor_top = b.get_path_to(name_row.edit)
		b.focus_neighbor_bottom = ^"."
	name_row.edit.focus_neighbor_bottom = name_row.edit.get_path_to(join_button)
	name_row.edit.focus_neighbor_top = ^"."
