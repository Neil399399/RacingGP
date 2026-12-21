extends Control
## 賽道選擇選單：清單 + 俯視預覽 + 賽道資訊 + 驅動方式。
## 鍵盤 / 手把：上下選擇，Enter / A 開始。

const LOADING_SCENE := "res://scenes/loading.tscn"

@onready var list: ItemList = %TrackList
@onready var preview: TrackMap = %Preview
@onready var name_label: Label = %NameLabel
@onready var info_label: Label = %InfoLabel
@onready var drive_option: OptionButton = %DriveOption
@onready var start_button: Button = %StartButton

var _tracks: Array[TrackDefinition] = []
var lang_button: Button


func _ready() -> void:
	theme = UiStyle.menu_theme()
	_style_static()
	var catalog := GameState.get_catalog()
	if catalog:
		_tracks = catalog.tracks
	for t in _tracks:
		list.add_item("%s   %s" % [t.country_code, t.display_name])
	drive_option.add_item("", CarSetup.Drivetrain.RWD)
	drive_option.add_item("", CarSetup.Drivetrain.AWD)
	drive_option.select(drive_option.get_item_index(GameState.drivetrain))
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
	($Margin/VBox/Hint as Label).text = I18n.t("↑↓ SELECT · ENTER / A START · X DRIVETRAIN · F2 LANGUAGE · CIRCUIT DATA: BACINGER/F1-CIRCUITS (MIT)")
	start_button.text = I18n.t("START  ▶")
	drive_option.set_item_text(0, I18n.t("RWD · rear-wheel drive (higher top speed, easier to spin)"))
	drive_option.set_item_text(1, I18n.t("AWD · all-wheel drive (stable on exit, more grip on grass)"))
	lang_button.text = "EN  ·  中文"
	lang_button.add_theme_color_override(&"font_color", UiStyle.TEXT)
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
	var hint := $Margin/VBox/Hint as Label
	hint.add_theme_font_override(&"font", UiStyle.mono_wide())
	hint.add_theme_font_size_override(&"font_size", 13)
	hint.add_theme_color_override(&"font_color", UiStyle.TEXT_FAINT)
	start_button.add_theme_font_size_override(&"font_size", 28)
	preview.glow = true
	preview.line_width = 7.0
	_build_language_button()


func _card_style() -> StyleBoxFlat:
	var sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	sb.content_margin_left = 32
	sb.content_margin_right = 32
	sb.content_margin_top = 28
	sb.content_margin_bottom = 28
	return sb


func _show(i: int) -> void:
	var t := _tracks[i]
	preview.set_points(t.points)
	name_label.text = t.display_name
	var lines := PackedStringArray()
	lines.append("%s · %s" % [t.location.to_upper(), t.country_code])
	lines.append(I18n.f("LENGTH  %.3f KM", t.official_length_m / 1000.0))
	if t.first_gp > 0:
		lines.append(I18n.f("FIRST GP  %d", t.first_gp))
	var style_txt: String = I18n.t(["PERMANENT", "STREET", "DESERT"][t.style])
	lines.append(I18n.f("TYPE  %s%s", [style_txt, I18n.t("  ·  NIGHT RACE") if t.night else ""]))
	info_label.text = "\n".join(lines)


func _start() -> void:
	var sel := list.get_selected_items()
	if sel.is_empty():
		return
	GameState.selected_track = _tracks[sel[0]]
	GameState.drivetrain = drive_option.get_selected_id() as CarSetup.Drivetrain
	get_tree().change_scene_to_file(LOADING_SCENE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_drivetrain"):
		drive_option.select(1 - drive_option.selected)
	elif event.is_action_pressed(&"ui_accept") and not start_button.has_focus():
		_start()
