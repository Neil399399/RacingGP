extends Control
## 賽道選擇選單：清單 + 3D 賽道沙盤 + 賽道資訊。
## 鍵盤 / 手把：上下選擇，Enter / A 進入賽前設定（選車、輪胎、驅動方式），Esc / B 回首頁。

const HOME_SCENE := "res://scenes/menu/main_menu.tscn"
const CAR_SELECT_SCENE := "res://scenes/menu/car_select.tscn"

@onready var list: ItemList = %TrackList
@onready var preview: TrackModelView = %Preview
@onready var name_label: Label = %NameLabel
@onready var info_label: Label = %InfoLabel
@onready var start_button: Button = %StartButton

var _tracks: Array[TrackDefinition] = []
var back_button: Button
var lang_button: Button
var controllers_button: Button
## 線上最快圈：時間、車手、車款
var online_label: Label

## 在清單上快速移動時，停下來才讀取
const FETCH_DELAY := 0.25
## 這次開頁讀過的線上排名：TrackDefinition -> Leaderboard.fetch()
var _boards := {}
var _shown: TrackDefinition


func _ready() -> void:
	MenuMusic.play()
	theme = UiStyle.menu_theme()
	_style_static()
	var catalog := GameState.get_catalog()
	if catalog:
		_tracks = catalog.tracks
	for t in _tracks:
		list.add_item(_list_text(t))
	list.item_selected.connect(_show)
	list.item_activated.connect(func(_i): _start())
	start_button.pressed.connect(_start)
	var idx := 0
	if GameState.selected_track:
		idx = maxi(0, _tracks.find(GameState.selected_track))
	if not _tracks.is_empty():
		list.select(idx)
		list.ensure_current_is_visible()
		_show(idx)
	_apply_language()
	I18n.changed.connect(func(_l): _apply_language())
	list.grab_focus()


func _apply_language() -> void:
	($Margin/VBox/Title as Label).text = I18n.t("SELECT CIRCUIT")
	($Margin/VBox/Hint as Label).text = I18n.t("↑↓ SELECT · ENTER / A NEXT · ESC / B BACK · F2 LANGUAGE · CIRCUIT DATA: BACINGER/F1-CIRCUITS (MIT)")
	back_button.text = I18n.t("◀  BACK")
	start_button.text = I18n.t("NEXT  ▶")
	lang_button.text = "EN  ·  中文"
	controllers_button.text = I18n.t("CONTROLLERS  F3")
	controllers_button.add_theme_color_override(&"font_color", UiStyle.TEXT)
	_place_controllers_button.call_deferred()
	lang_button.add_theme_color_override(&"font_color", UiStyle.TEXT)
	for i in _tracks.size():
		list.set_item_text(i, _list_text(_tracks[i]))
	var sel := list.get_selected_items()
	if not sel.is_empty():
		_show(sel[0])


func _build_language_button() -> void:
	lang_button = Button.new()
	lang_button.focus_mode = Control.FOCUS_NONE
	lang_button.add_theme_font_override(&"font", UiStyle.body())
	lang_button.add_theme_font_size_override(&"font_size", 20)
	var sb := UiStyle.panel(20, UiStyle.PANEL_SOLID)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	for st in [&"normal", &"hover", &"pressed", &"focus"]:
		lang_button.add_theme_stylebox_override(st, sb)
	lang_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	lang_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	lang_button.position += Vector2(-64, 56)
	lang_button.tooltip_text = "F2"
	lang_button.pressed.connect(I18n.toggle)
	add_child(lang_button)
	# 控制器設定（手把 / 方向盤），放在語言按鈕左邊
	controllers_button = lang_button.duplicate(0) as Button  # 0 = 不複製訊號連線
	controllers_button.tooltip_text = "F3"
	controllers_button.pressed.connect(InputSetup.open_controller_setup)
	add_child(controllers_button)
	controllers_button.resized.connect(_place_controllers_button)


func _place_controllers_button() -> void:
	controllers_button.position = Vector2(lang_button.position.x - controllers_button.size.x - 12.0, lang_button.position.y)


func _style_static() -> void:
	($Background as Panel).add_theme_stylebox_override(&"panel", UiStyle.panel(0, UiStyle.BG, false))
	($Margin/VBox/HBox/Card as PanelContainer).add_theme_stylebox_override(&"panel", _card_style())
	var title := $Margin/VBox/Title as Label
	title.add_theme_font_override(&"font", UiStyle.display())
	title.add_theme_color_override(&"font_color", UiStyle.TEXT)
	name_label.add_theme_font_override(&"font", UiStyle.display())
	name_label.add_theme_font_size_override(&"font_size", 44)
	info_label.add_theme_font_override(&"font", UiStyle.mono_wide())
	info_label.add_theme_font_size_override(&"font_size", 15)
	info_label.add_theme_color_override(&"font_color", UiStyle.TEXT_DIM)
	online_label = UiStyle.label("", UiStyle.mono_wide(), 15, UiStyle.ACCENT)
	info_label.add_sibling(online_label)
	var hint := $Margin/VBox/Hint as Label
	hint.add_theme_font_override(&"font", UiStyle.mono_wide())
	hint.add_theme_font_size_override(&"font_size", 13)
	hint.add_theme_color_override(&"font_color", UiStyle.TEXT_FAINT)
	start_button.add_theme_font_size_override(&"font_size", 28)
	back_button = Button.new()
	back_button.custom_minimum_size = Vector2(160, 56)
	back_button.add_theme_font_size_override(&"font_size", 22)
	UiStyle.make_secondary(back_button)
	back_button.pressed.connect(_back)
	start_button.add_sibling(back_button)
	start_button.get_parent().move_child(back_button, start_button.get_index())
	_build_language_button()


func _card_style() -> StyleBoxFlat:
	var sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	sb.set_content_margin_all(1)  # 3D 預覽鋪滿整張卡，只留邊框
	return sb


func _list_text(t: TrackDefinition) -> String:
	return "%s   %s" % [t.country_code, I18n.t(t.display_name)]


func _show(i: int) -> void:
	var t := _tracks[i]
	preview.set_track(t)
	name_label.text = I18n.t(t.display_name)
	var lines := PackedStringArray()
	if name_label.text != t.display_name:
		lines.append(t.display_name)  # 中文介面仍附上原名，方便對照
	lines.append("%s · %s" % [I18n.t(t.location).to_upper(), t.country_code])
	lines.append(I18n.f("LENGTH  %.3f KM", t.official_length_m / 1000.0))
	if t.first_gp > 0:
		lines.append(I18n.f("FIRST GP  %d", t.first_gp))
	var style_txt: String = I18n.t(["PERMANENT", "STREET", "DESERT"][t.style])
	lines.append(I18n.f("TYPE  %s%s", [style_txt, I18n.t("  ·  NIGHT RACE") if t.night else ""]))
	var rec: Dictionary = LapRecords.get_track_record(t.record_key())
	lines.append("")
	if rec.is_empty():
		lines.append(I18n.t("FASTEST LAP  NO RECORD YET"))
	else:
		lines.append(I18n.f("FASTEST LAP  %s", UiStyle.fmt_time(rec.time)))
		lines.append("  %s" % LapRecords.describe(rec))
	info_label.text = "\n".join(lines)
	_show_online(t)


func _show_online(t: TrackDefinition) -> void:
	var moved := _shown != t
	_shown = t
	_refresh_online()
	if not moved or _boards.has(t) or not Leaderboard.is_available():
		return
	await get_tree().create_timer(FETCH_DELAY).timeout
	if _shown != t:
		return
	_boards[t] = await Leaderboard.fetch(t)
	_refresh_online()
	if _boards[t].is_empty():
		_boards.erase(t)  # 沒連上，下次選到再試


## 沒連上就不顯示，選賽道不受影響。
func _refresh_online() -> void:
	online_label.visible = Leaderboard.is_available() and _boards.get(_shown) != {}
	if not _boards.has(_shown):
		online_label.text = I18n.f("ONLINE FASTEST LAP  %s", I18n.t("LOADING"))
		return
	var top: Array = _boards[_shown].get("top", [])
	if top.is_empty():
		online_label.text = I18n.f("ONLINE FASTEST LAP  %s", I18n.t("NO RECORD YET"))
		return
	var best: Dictionary = top[0]
	var setup := LapRecords.describe({"car": best.car, "tyre": best.tyre, "drivetrain": best.drive})
	online_label.text = "%s\n  %s\n  %s" % [I18n.f("ONLINE FASTEST LAP  %s", UiStyle.fmt_time(best.time)), PlayerName.clean(best.name), setup]


func _start() -> void:
	var sel := list.get_selected_items()
	if sel.is_empty():
		return
	GameState.selected_track = _tracks[sel[0]]
	get_tree().change_scene_to_file(SplitSeats.SCENE if GameState.split_screen else CAR_SELECT_SCENE)


func _back() -> void:
	get_tree().change_scene_to_file(HOME_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		_back()
	elif event.is_action_pressed(&"ui_accept") and not start_button.has_focus() and not back_button.has_focus():
		_start()
