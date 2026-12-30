class_name OnlineLobby
extends Control
## 連線比賽的頁面，有兩個樣子：
## - 還沒連線：填名稱，開房間（網際網路或同一個網路），或輸入房間代碼 / 主機的 IP 位址加入
## - 在房間裡：左邊選車（主機還能選賽道與規則），右邊是玩家名單；大家都準備好後主機開始
## 連線本身在 Online，這裡只負責顯示和操作。

const HOME_SCENE := "res://scenes/menu/main_menu.tscn"
const SAVE_FILE := "settings.cfg"
const HOST_ROWS: Array[StringName] = [&"track", &"laps", &"damage"]

var title: Label
var notice: Label
var hint: Label

var entry_page: Control
var intro: Label
var name_row: PlayerNameRow
var online_button: Button    ## 開網際網路房間；沒有設定轉送伺服器時藏起來
var host_button: Button      ## 開同一個網路的房間
var address_row: TextRow
var join_button: Button
var home_button: Button

var room_page: Control
var rows: Array[StepperRow] = []
var room_note: Label
var leave_button: Button
var ready_button: Button     ## 主機是「開始」，其他人是「準備」
var address_title: Label
var address: Label
var cards: Array[PlayerCard] = []

var _was_state := -1


func _ready() -> void:
	MenuMusic.play()
	theme = UiStyle.menu_theme()
	_build_ui()
	address_row.edit.text = _saved_address()
	Online.lobby_changed.connect(_refresh)
	I18n.changed.connect(func(_l): _refresh())
	_refresh()


# ---------------------------------------------------------------- 操作

func _open_room() -> void:
	if Online.state == Online.State.OFFLINE:
		Online.host()


func _open_online_room() -> void:
	if Online.state == Online.State.OFFLINE:
		Online.host_online()


func _join() -> void:
	if Online.state != Online.State.OFFLINE:
		return
	var typed := address_row.edit.text.strip_edges()
	if Online.join(typed):
		var cfg := ConfigFile.new()
		cfg.load(SaveFolder.file(SAVE_FILE))
		cfg.set_value("online", "address", typed)
		cfg.save(SaveFolder.file(SAVE_FILE))


static func _saved_address() -> String:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	return str(cfg.get_value("online", "address", "")).left(45)


## 主機：開始比賽；其他人：準備 / 取消準備。
func _confirm() -> void:
	if Online.is_host():
		Online.start_race()
	elif Online.is_connected_to_room():
		Online.me.ready = not Online.me.ready
		Online.update_me()


func _back() -> void:
	if Online.state != Online.State.OFFLINE:
		Online.leave()
	else:
		get_tree().change_scene_to_file(HOME_SCENE)


func _change(id: StringName, step: int) -> void:
	if id in HOST_ROWS and not Online.is_host():
		return
	var garage := GameState.get_garage()
	var me := Online.me
	match id:
		&"track":
			var tracks := GameState.get_catalog().tracks
			Online.track = tracks[wrapi(tracks.find(Online.track) + step, 0, tracks.size())]
		&"laps":
			# 第一個選項是不限圈數，連線比賽一定要有終點
			var i := RaceSettings.LAP_CHOICES.find(Online.laps)
			Online.laps = RaceSettings.LAP_CHOICES[clampi(i + step, 1, RaceSettings.LAP_CHOICES.size() - 1)]
		&"damage":
			Online.damage = not Online.damage
		&"car":
			me.car = garage.cars[wrapi(garage.cars.find(me.car) + step, 0, garage.cars.size())]
		&"tyre":
			me.tyre = garage.tyres[wrapi(garage.tyres.find(me.tyre) + step, 0, garage.tyres.size())]
		&"drivetrain":
			me.drivetrain = CarSetup.Drivetrain.RWD if me.drivetrain == CarSetup.Drivetrain.AWD else CarSetup.Drivetrain.AWD
	if id in HOST_ROWS:
		GameState.selected_track = Online.track
		Online.update_settings()
	else:
		GameState.selected_car = me.car
		GameState.selected_tyre = me.tyre
		GameState.drivetrain = me.drivetrain
		Online.update_me()


func _unhandled_input(event: InputEvent) -> void:
	if InputSetup.is_controller_setup_open():
		return
	if event.is_action_pressed(&"ui_cancel"):
		_back()
	elif event.is_action_pressed(&"ui_accept") and Online.is_connected_to_room():
		_confirm()


# ---------------------------------------------------------------- 顯示

func _refresh() -> void:
	var in_room := Online.is_connected_to_room()
	var joining := Online.state == Online.State.JOINING
	entry_page.visible = not in_room
	room_page.visible = in_room
	title.text = I18n.t("ONLINE RACE")
	notice.text = I18n.t("CONNECTING…") if joining else I18n.t(Online.notice)
	notice.add_theme_color_override(&"font_color", UiStyle.TEXT if joining else UiStyle.YELLOW)
	if in_room:
		_refresh_room()
		hint.text = I18n.t("↑↓ SELECT · ←→ CHANGE · ENTER / A START · ESC / B BACK · F2 LANGUAGE" if Online.is_host() \
			else "↑↓ SELECT · ←→ CHANGE · ENTER / A READY · ESC / B LEAVE · F2 LANGUAGE")
	else:
		var internet := not Online.relay_url.is_empty()
		online_button.visible = internet
		intro.text = I18n.t("2 to 4 players, each on their own device. One opens a room; the others type the room code or IP address shown on that screen." if internet \
			else "2 to 4 players on the same network, each on their own device. One opens a room; the others type the IP address shown on that screen.")
		online_button.text = I18n.t("OPEN A ROOM · INTERNET")
		_link([name_row.edit, online_button, host_button, address_row.edit, join_button, home_button])
		name_row.update_text()
		host_button.text = I18n.t("OPEN A ROOM · SAME NETWORK" if internet else "OPEN A ROOM")
		address_row.label.text = I18n.t("ROOM CODE OR IP ADDRESS" if internet else "HOST'S IP ADDRESS")
		join_button.text = I18n.t("CONNECTING…" if joining else "JOIN A ROOM")
		home_button.text = I18n.t("◀  BACK")
		hint.text = I18n.t("↑↓ SELECT · ENTER / A CONFIRM · ESC / B BACK · F2 LANGUAGE")
	# 換頁時把焦點放到新的一頁
	if Online.state != _was_state:
		var page_changed := in_room != (_was_state == Online.State.LOBBY)
		if page_changed or _was_state < 0:
			(rows[0 if Online.is_host() else HOST_ROWS.size()] if in_room else (online_button if online_button.visible else host_button)).grab_focus()
		_was_state = Online.state


func _refresh_room() -> void:
	var me := Online.me
	var hosting := Online.is_host()
	for r in rows:
		var mine := hosting or not r.id in HOST_ROWS
		r.label.text = I18n.t(r.key)
		r.modulate.a = 1.0 if mine else 0.6
		match r.id:
			&"track":
				r.show_value(I18n.t(Online.track.display_name), mine, mine)
			&"laps":
				r.show_value(str(Online.laps), mine and Online.laps > 1, mine and Online.laps < RaceSettings.LAP_CHOICES[-1])
			&"damage":
				r.show_value(I18n.t("ON" if Online.damage else "OFF"), mine, mine)
			&"car":
				r.show_value(me.car.display_name, true, true)
			&"tyre":
				r.show_value(I18n.t(me.tyre.display_name), true, true)
			&"drivetrain":
				r.show_value("AWD" if me.drivetrain == CarSetup.Drivetrain.AWD else "RWD", true, true)
	room_note.text = I18n.t("Lap times count as your own records. Cars drive through each other." if hosting \
		else "The host picks the circuit and starts the race. Cars drive through each other.")
	leave_button.text = I18n.t("LEAVE THE ROOM")
	if not hosting:
		ready_button.text = I18n.t("CANCEL READY" if me.ready else "READY")
	elif Online.players.size() < 2:
		ready_button.text = I18n.t("WAITING FOR PLAYERS")
	else:
		ready_button.text = I18n.t("START  ▶" if Online.can_start() else "WAITING FOR EVERYONE TO BE READY")
	ready_button.modulate.a = 1.0 if not hosting or Online.can_start() else 0.45

	if hosting:
		var mine := Online.local_addresses().slice(0, 2)
		var by_code := not Online.room_code.is_empty()
		address_title.text = I18n.t("OTHERS JOIN WITH THIS ROOM CODE" if by_code else "OTHERS JOIN WITH THIS IP ADDRESS")
		address.text = Online.room_code if by_code else I18n.t("NO NETWORK FOUND") if mine.is_empty() else "\n".join(mine)
		if OS.get_name() == "Windows" and not by_code:
			room_note.text += "\n" + I18n.t("Windows may ask to allow RacingGP through the firewall: choose Allow.")
	else:
		var host := Online.find(Online.HOST_ID)
		address_title.text = I18n.t("YOU ARE IN THE ROOM OF")
		address.text = host.display_name() if host else ""
	for i in cards.size():
		cards[i].player = Online.players[i] if i < Online.players.size() else null
		cards[i].queue_redraw()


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

	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 24)
	vbox.add_child(head)
	title = UiStyle.label("", UiStyle.display(), 48)
	head.add_child(title)
	notice = UiStyle.label("", UiStyle.body(), 22, UiStyle.YELLOW)
	notice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(notice)

	entry_page = _build_entry()
	vbox.add_child(entry_page)
	room_page = _build_room()
	vbox.add_child(room_page)
	hint = UiStyle.label("", UiStyle.mono_wide(), 13, UiStyle.TEXT_FAINT)
	vbox.add_child(hint)


func _button(size_min: Vector2, font_size: int, action: Callable, secondary := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = size_min
	b.add_theme_font_size_override(&"font_size", font_size)
	if secondary:
		UiStyle.make_secondary(b)
	b.pressed.connect(action)
	return b


func _spacer(height := 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	if height == 0.0:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


func _build_entry() -> Control:
	var center := HBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(1000, 0)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override(&"separation", 16)
	center.add_child(col)
	intro = UiStyle.label("", UiStyle.body(), 22, UiStyle.TEXT_DIM)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(intro)
	col.add_child(_spacer(16))
	name_row = PlayerNameRow.new()
	col.add_child(name_row)
	online_button = _button(Vector2(0, 72), 28, _open_online_room)
	col.add_child(online_button)
	host_button = _button(Vector2(0, 72), 28, _open_room)
	col.add_child(host_button)
	col.add_child(_spacer(24))
	address_row = TextRow.new()
	address_row.edit.max_length = 45
	address_row.edit.placeholder_text = "192.168.1.23" if Online.relay_url.is_empty() else "K7M2P"
	address_row.edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	address_row.edit.text_submitted.connect(func(_t): _join())
	col.add_child(address_row)
	join_button = _button(Vector2(0, 72), 28, _join)
	col.add_child(join_button)
	col.add_child(_spacer(24))
	home_button = _button(Vector2(200, 60), 22, _back, true)
	home_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(home_button)
	return center


func _build_room() -> Control:
	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override(&"separation", 28)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override(&"separation", 14)
	hbox.add_child(left)
	for it: Array in [[&"track", "CIRCUIT"], [&"laps", "LAPS"], [&"damage", "CRASH DAMAGE"], [&"car", "CAR"], [&"tyre", "TYRES"], [&"drivetrain", "DRIVETRAIN"]]:
		var r := StepperRow.new(it[0], it[1])
		r.changed.connect(func(step: int): _change(r.id, step))
		r.value.custom_minimum_size.x = 460  # 賽道名稱比較長
		left.add_child(r)
		rows.append(r)
		if it[0] == HOST_ROWS[-1]:
			left.add_child(_spacer(10))
	room_note = UiStyle.label("", UiStyle.body(), 18, UiStyle.TEXT_DIM)
	room_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(room_note)
	left.add_child(_spacer())
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 16)
	left.add_child(bottom)
	leave_button = _button(Vector2(240, 64), 22, _back, true)
	bottom.add_child(leave_button)
	ready_button = _button(Vector2(0, 64), 28, _confirm)
	ready_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(ready_button)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 0)
	var sb := UiStyle.panel(22, UiStyle.PANEL_SOLID)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override(&"panel", sb)
	hbox.add_child(panel)
	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 14)
	panel.add_child(list)
	address_title = UiStyle.label("", UiStyle.mono_wide(), 16, UiStyle.TEXT_DIM)
	list.add_child(address_title)
	address = UiStyle.label("", UiStyle.display(), 52, UiStyle.ACCENT)
	list.add_child(address)
	list.add_child(_spacer(12))
	for i in Online.MAX_PLAYERS:
		var c := PlayerCard.new()
		list.add_child(c)
		cards.append(c)
	var order: Array[Control] = []
	order.assign(rows)
	order.append(ready_button)
	_link(order)
	return hbox


## 上下鍵依序移動、頭尾相接。頁面還沒進場景樹，用相對路徑要等 ready 之後。
func _link(all: Array[Control]) -> void:
	var link := func():
		var items := all.filter(func(c: Control) -> bool: return c.visible)
		for i in items.size():
			items[i].focus_neighbor_top = items[i].get_path_to(items[i - 1])
			items[i].focus_neighbor_bottom = items[i].get_path_to(items[(i + 1) % items.size()])
		# 「離開房間」在「開始」旁邊，不在這條線上
		leave_button.focus_neighbor_top = leave_button.get_path_to(rows[-1])
		leave_button.focus_neighbor_bottom = leave_button.get_path_to(rows[0])
	link.call_deferred()


## 名單上的一位玩家：塗裝色、名稱、車與輪胎、狀態。
class PlayerCard extends Control:
	var player: OnlinePlayer

	func _init() -> void:
		custom_minimum_size = Vector2(0, 104)

	func _draw() -> void:
		var mine := player != null and player == Online.me
		UiStyle.draw_round_rect(self, Rect2(Vector2.ZERO, size), UiStyle.PANEL_INNER, 16, UiStyle.ACCENT if mine else UiStyle.LINE)
		var body := UiStyle.body()
		if player == null:
			draw_string(body, Vector2(0, size.y * 0.5 + 8.0), I18n.t("EMPTY"), HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, UiStyle.TEXT_FAINT)
			return
		draw_rect(Rect2(20, 22, 6, size.y - 44), player.car.livery.lightened(0.15))
		draw_string(UiStyle.display(), Vector2(46, 46), player.display_name(), HORIZONTAL_ALIGNMENT_LEFT, size.x - 260, 28, UiStyle.TEXT)
		var drive := "AWD" if player.drivetrain == CarSetup.Drivetrain.AWD else "RWD"
		draw_string(body, Vector2(46, 80), "%s  ·  %s  ·  %s" % [player.car.display_name, I18n.t(player.tyre.display_name), drive],
			HORIZONTAL_ALIGNMENT_LEFT, size.x - 260, 18, UiStyle.TEXT_DIM)
		var status := "NOT READY"
		var color := UiStyle.TEXT_DIM
		if player.racing:
			status = "STILL RACING"
			color = UiStyle.YELLOW
		elif player.id == Online.HOST_ID:
			status = "HOST"
			color = UiStyle.ACCENT
		elif player.ready:
			status = "READY"
			color = UiStyle.INFO
		draw_string(body, Vector2(size.x - 210, size.y * 0.5 + 7.0), I18n.t(status), HORIZONTAL_ALIGNMENT_RIGHT, 186, 20, color)
