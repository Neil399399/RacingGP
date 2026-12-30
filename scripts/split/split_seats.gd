class_name SplitSeats
extends Control
## 分割畫面的玩家入座頁：每人用自己的手把加入、選車、選輪胎、準備，全部準備好就倒數開始。圈數大家共用，任何一支手把都能改。
## 手把：A 加入 / 準備，←→ 選車，↑↓ 輪胎，LB / RB 圈數，B 取消準備 / 退出（沒有人入座時回選賽道）。

const SCENE := "res://scenes/menu/split_seats.tscn"
const TRACK_SELECT_SCENE := "res://scenes/menu/track_select.tscn"
const LOADING_SCENE := "res://scenes/loading.tscn"
## 全部準備好之後等幾秒，讓還沒加入或想改的人來得及按
const COUNTDOWN := 3.0
## 搖桿推超過 PRESS 算按一下，回到 RELEASE 以內才能再按
const STICK_PRESS := 0.6
const STICK_RELEASE := 0.35
const DPAD := {
	JOY_BUTTON_DPAD_LEFT: Vector2i.LEFT, JOY_BUTTON_DPAD_RIGHT: Vector2i.RIGHT,
	JOY_BUTTON_DPAD_UP: Vector2i.UP, JOY_BUTTON_DPAD_DOWN: Vector2i.DOWN,
}

## P1 ~ P4；空位是 null
var players: Array[SplitPlayer] = [null, null, null, null]
var cards: Array[SplitSeatCard] = []
## 剩幾秒開始；< 0 = 還沒全部準備好
var countdown := -1.0
var start_button := Button.new()
var back_button := Button.new()

var _title := UiStyle.label("", UiStyle.display(), 48)
var _track := UiStyle.label("", UiStyle.body(), 22, UiStyle.TEXT_DIM)
var _laps := UiStyle.label("", UiStyle.display(), 28)
var _lap_buttons: Array[Button] = []
var _status := UiStyle.label("", UiStyle.display(), 30)
var _stick_down := {}  # [手把, 軸] -> true
var _garage := GameState.get_garage()
var _leaving := false


func _ready() -> void:
	MenuMusic.play()
	theme = UiStyle.menu_theme()
	_build_ui()
	_refresh()
	I18n.changed.connect(func(_l): _refresh())
	InputSetup.joypads_changed.connect(_on_joypads_changed)


func _process(delta: float) -> void:
	if countdown < 0.0 or InputSetup.is_controller_setup_open():
		return
	countdown -= delta
	if countdown <= 0.0:
		_start()
	else:
		_show_status()


# ---------------------------------------------------------------- 手把

## 在 _input 處理並吃掉：選單的共用按鍵不分是哪支手把，這裡一定要分。
func _input(event: InputEvent) -> void:
	if InputSetup.is_controller_setup_open() or _leaving:
		return
	var button := event as InputEventJoypadButton
	var motion := event as InputEventJoypadMotion
	if button == null and motion == null or InputSetup.joypad_kind(event.device) != InputSetup.JOYPAD:
		return
	get_viewport().set_input_as_handled()
	if motion:
		_on_stick(motion)
	elif button.pressed:
		if button.button_index == JOY_BUTTON_A:
			_confirm(button.device)
		elif button.button_index == JOY_BUTTON_B:
			_cancel(button.device)
		elif button.button_index == JOY_BUTTON_LEFT_SHOULDER:
			_change_laps(-1)
		elif button.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			_change_laps(1)
		elif DPAD.has(button.button_index):
			_choose(button.device, DPAD[button.button_index])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not InputSetup.is_controller_setup_open():
		_back()


func _on_stick(m: InputEventJoypadMotion) -> void:
	if m.axis != JOY_AXIS_LEFT_X and m.axis != JOY_AXIS_LEFT_Y:
		return
	var key := [m.device, m.axis]
	if absf(m.axis_value) < STICK_RELEASE:
		_stick_down.erase(key)
	elif absf(m.axis_value) > STICK_PRESS and not _stick_down.has(key):
		_stick_down[key] = true
		var dir := int(signf(m.axis_value))
		_choose(m.device, Vector2i(dir, 0) if m.axis == JOY_AXIS_LEFT_X else Vector2i(0, dir))


func seat_of(device: int) -> int:
	for i in players.size():
		if players[i] and players[i].device == device:
			return i
	return -1


func _confirm(device: int) -> void:
	var i := seat_of(device)
	if i < 0:
		i = players.find(null)
		if i < 0:
			return
		var p := SplitPlayer.new()
		p.device = device
		p.car = _garage.cars[i % _garage.cars.size()]
		p.tyre = GameState.get_selected_tyre()
		players[i] = p
	else:
		players[i].ready = true
	_refresh()


func _cancel(device: int) -> void:
	var i := seat_of(device)
	if i >= 0:
		if players[i].ready:
			players[i].ready = false
		else:
			players[i] = null
		_refresh()
	elif _joined().is_empty():
		_back()


## x = 換車，y = 換輪胎。準備好之後要先按 B 才能改。
func _choose(device: int, dir: Vector2i) -> void:
	var i := seat_of(device)
	if i < 0 or players[i].ready:
		return
	var p := players[i]
	if dir.x != 0:
		p.car = _garage.cars[wrapi(_garage.cars.find(p.car) + dir.x, 0, _garage.cars.size())]
	else:
		p.tyre = _garage.tyres[wrapi(_garage.tyres.find(p.tyre) + dir.y, 0, _garage.tyres.size())]
	_refresh()


## 正在倒數時改圈數會重新倒數，看得到改成幾圈。
func _change_laps(step: int) -> void:
	var choices := RaceSettings.LAP_CHOICES
	GameState.split_laps = choices[wrapi(choices.find(GameState.split_laps) + step, 0, choices.size())]
	_refresh()


## 手把斷線就空出位置，免得其他人一直等不到這個人準備。
func _on_joypads_changed() -> void:
	var pads := InputSetup.gamepads()
	for i in players.size():
		if players[i] and not players[i].device in pads:
			players[i] = null
	_refresh()


func _joined() -> Array:
	return players.filter(func(p: SplitPlayer) -> bool: return p != null)


# ---------------------------------------------------------------- 流程

func _start() -> void:
	if _leaving:
		return
	_leaving = true
	GameState.split_players = players
	get_tree().change_scene_to_file(LOADING_SCENE)


func _back() -> void:
	if _leaving:
		return
	_leaving = true
	get_tree().change_scene_to_file(TRACK_SELECT_SCENE)


# ---------------------------------------------------------------- 介面

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = UiStyle.BG
	bg.mouse_filter = MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for side in [&"margin_left", &"margin_right"]:
		margin.add_theme_constant_override(side, 48)
	for side in [&"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 28)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 16)
	margin.add_child(box)

	var head := HBoxContainer.new()
	_title.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(_title)
	head.add_child(_track)
	head.add_theme_constant_override(&"separation", 14)
	_laps.custom_minimum_size = Vector2(230, 0)
	_laps.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for step: int in [-1, 1]:
		var b := Button.new()
		b.focus_mode = FOCUS_NONE
		b.custom_minimum_size = Vector2(96, 52)
		UiStyle.make_secondary(b)
		b.add_theme_font_size_override(&"font_size", 20)
		b.pressed.connect(_change_laps.bind(step))
		head.add_child(b)
		if step < 0:
			head.add_child(_laps)
		_lap_buttons.append(b)
	box.add_child(head)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = SIZE_EXPAND_FILL
	grid.add_theme_constant_override(&"h_separation", 20)
	grid.add_theme_constant_override(&"v_separation", 20)
	box.add_child(grid)
	for i in players.size():
		var card := SplitSeatCard.new(i + 1)
		card.cars = _garage.cars
		card.tyres = _garage.tyres
		card.size_flags_horizontal = SIZE_EXPAND_FILL
		card.size_flags_vertical = SIZE_EXPAND_FILL
		grid.add_child(card)
		cards.append(card)

	var foot := HBoxContainer.new()
	box.add_child(foot)
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiStyle.make_secondary(back_button)
	back_button.pressed.connect(_back)
	start_button.pressed.connect(_start)
	for b: Button in [back_button, start_button]:
		b.focus_mode = FOCUS_NONE  # 手把的 A 只用來加入和準備
		b.custom_minimum_size = Vector2(260, 56)
		b.add_theme_font_size_override(&"font_size", 22)
	foot.add_child(back_button)
	foot.add_child(_status)
	foot.add_child(start_button)


func _refresh() -> void:
	var joined := _joined()
	var all_ready := not joined.is_empty() and joined.all(func(p: SplitPlayer) -> bool: return p.ready)
	# 有人加入、退出或改設定時重新倒數
	countdown = COUNTDOWN if all_ready else -1.0
	for i in cards.size():
		cards[i].player = players[i]
		cards[i].refresh()
	_title.text = I18n.t("PLAYERS")
	_track.text = I18n.t(GameState.get_selected_track().display_name)
	var laps := GameState.split_laps
	_laps.text = I18n.f("%d LAPS", laps) if laps > 0 else I18n.t("UNLIMITED LAPS")
	_lap_buttons[0].text = "◀ " + GamepadBindings.code_label("b%d" % JOY_BUTTON_LEFT_SHOULDER, InputSetup.last_joy_device)
	_lap_buttons[1].text = GamepadBindings.code_label("b%d" % JOY_BUTTON_RIGHT_SHOULDER, InputSetup.last_joy_device) + " ▶"
	back_button.text = I18n.t("◀  BACK")
	start_button.text = I18n.t("START NOW  ▶")
	_show_status()


func _show_status() -> void:
	var joined := _joined()
	if countdown >= 0.0:
		_status.text = I18n.f("STARTING IN %d", ceili(countdown))
	elif joined.is_empty():
		_status.text = ""
	else:
		_status.text = I18n.f("%d / %d READY", [joined.filter(func(p: SplitPlayer) -> bool: return p.ready).size(), joined.size()])
