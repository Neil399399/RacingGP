extends Node
## 連線比賽：開房間、加入房間、房間裡的名單、一起開始，以及比賽中的封包收發。
##
## 一位玩家開房間當主機，其他人加入。有兩種連法：
## - 網際網路：經由轉送伺服器（RoomCodePeer），其他人輸入五個字的房間代碼
## - 同一個網路：直接連（ENet），其他人輸入主機的 IP 位址，不需要伺服器
## 主機決定賽道與規則、保管名單、宣布開始；車子則是各開各的：每台電腦只算自己那台車的物理，
## 再把位置送給大家（RaceSync、RemoteCar）。所有網路呼叫都在這個檔案，因為每台電腦上這個節點的路徑一定相同。
##
## 從網路收到的東西一律先檢查型別和範圍才使用。

## 名單、設定或連線狀態有變
signal lobby_changed
## 大家都載入完了，開始亮起跑燈
signal start_lights
signal state_received(id: int, data: PackedByteArray)
signal report_received(id: int, report: Array)
signal peer_left(id: int)

const LOBBY_SCENE := "res://scenes/menu/online_lobby.tscn"
const LOADING_SCENE := "res://scenes/loading.tscn"
const PORT := 24565
const MAX_PLAYERS := 4
## 封包格式改了就加 1，版本不同的遊戲不能連在一起
const PROTOCOL := 1
const JOIN_TIMEOUT := 10.0
## 轉送伺服器的網址（wss://…），部署方式見 server/README.md。空的 = 不能用房間代碼
const RELAY_SETTING := "racinggp/online/relay_url"
## 房間代碼用的字；沒有容易看錯的 I、L、O、0、1。要和 server/src/relay.js 一樣
const CODE_LETTERS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 5
const HOST_ID := 1
## 多久沒回應算斷線（毫秒，[最短, 最長]）。載入賽道時程式會卡住好幾秒，要等久一點
const PATIENCE_RACING := [6000, 12000]
const PATIENCE_LOADING := [45000, 90000]

enum State { OFFLINE, JOINING, LOBBY, RACE }

var state := State.OFFLINE
## 為什麼沒連上 / 斷線了（I18n 的 key）；顯示在連線頁
var notice := ""
var players: Array[OnlinePlayer] = []
## 自己；車款等選擇以這裡為準，不等主機回傳
var me: OnlinePlayer
var track: TrackDefinition
var laps := 3
var damage := true
## 全亮後幾秒熄燈，由主機抽
var lights_delay := 1.0

## 檢查會換掉，才不會和開著的遊戲搶
var port := PORT
var relay_url: String = ProjectSettings.get_setting(RELAY_SETTING, "")
## 網際網路房間的代碼；同一個網路的房間是空的
var room_code := ""

var _join_time := 0.0
## 主機用：這場比賽已經載入完成的人
var _loaded := {}
var _lights_on := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): _drop(_no_answer()))
	multiplayer.server_disconnected.connect(func(): _drop("The host closed the room or the connection was lost."))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func _exit_tree() -> void:
	leave()  # 關掉遊戲時馬上通知其他人，不必等逾時


func _process(delta: float) -> void:
	if state == State.JOINING:
		_join_time += delta
		if _join_time > JOIN_TIMEOUT:
			_drop(_no_answer())


func _no_answer() -> String:
	var relay := multiplayer.multiplayer_peer as RoomCodePeer
	if relay == null:
		return "Could not connect to that address."
	match relay.refusal:
		"full":
			return "The room is full."
		"no_room":
			return "There is no room with this code."
	return "Could not reach the online server. Check your internet connection."


func is_connected_to_room() -> bool:
	return state == State.LOBBY or state == State.RACE


func is_host() -> bool:
	return is_connected_to_room() and multiplayer.is_server()


func find(id: int) -> OnlinePlayer:
	for p in players:
		if p.id == id:
			return p
	return null


## 這台電腦在區網上的位址，最可能是對的排前面。
static func local_addresses() -> PackedStringArray:
	return sort_addresses(IP.get_local_addresses())


## 只留私人網段的 IPv4：192.168.x、10.x、100.64~127.x（Tailscale）、172.16~31.x（常是虛擬機，排最後）。
static func sort_addresses(all: PackedStringArray) -> PackedStringArray:
	var groups: Array[PackedStringArray] = [[], [], [], []]
	for a in all:
		var n := a.split(".")
		if n.size() != 4:
			continue
		var second := int(n[1])
		if n[0] == "192" and second == 168:
			groups[0].append(a)
		elif n[0] == "10":
			groups[1].append(a)
		elif n[0] == "100" and second >= 64 and second <= 127:
			groups[2].append(a)
		elif n[0] == "172" and second >= 16 and second <= 31:
			groups[3].append(a)
	return groups[0] + groups[1] + groups[2] + groups[3]


# ---------------------------------------------------------------- 開房間 / 加入 / 離開

func host() -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	# 多留幾個位子，才能告訴多出來的人「房間滿了」
	if peer.create_server(port, MAX_PLAYERS * 2) != OK:
		_drop("Could not open a room. Is another copy of the game already hosting?")
		return false
	multiplayer.multiplayer_peer = peer
	_enter_own_room()
	return true


## 開網際網路房間：要等伺服器給代碼。
func host_online() -> bool:
	leave()
	var peer := _open_relay("")
	if peer == null:
		return false
	peer.room_opened.connect(func():
		room_code = peer.code
		_enter_own_room())
	return true


func _enter_own_room() -> void:
	_make_me(HOST_ID)
	me.ready = true
	players = [me]
	track = GameState.get_selected_track()
	state = State.LOBBY
	lobby_changed.emit()


func _open_relay(code: String) -> RoomCodePeer:
	var peer := RoomCodePeer.new()
	if relay_url.is_empty() or peer.open(relay_url, code) != OK:
		_drop("Online rooms are not available in this version.")
		return null
	multiplayer.multiplayer_peer = peer
	room_code = code
	_wait_to_join()
	return peer


func _wait_to_join() -> void:
	state = State.JOINING
	_join_time = 0.0
	lobby_changed.emit()


## 使用者輸入的房間代碼整理成大寫、去掉空白；不是代碼就回傳空字串。
static func read_code(typed: String) -> String:
	var code := typed.to_upper().replace(" ", "").replace("-", "")
	if code.length() != CODE_LENGTH:
		return ""
	for c in code:
		if not CODE_LETTERS.contains(c):
			return ""
	return code


## where：房間代碼或主機的 IP 位址。
func join(where: String) -> bool:
	leave()
	var address := where.strip_edges()
	if not address.is_valid_ip_address():
		var code := read_code(where)
		if not code.is_empty():
			return _open_relay(code) != null
		_drop("Enter the room code or the IP address shown on the host's screen.")
		return false
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, port) != OK:
		_drop(_no_answer())
		return false
	multiplayer.multiplayer_peer = peer
	_wait_to_join()
	return true


func leave() -> void:
	notice = ""
	state = State.OFFLINE
	players = []
	room_code = ""
	_loaded.clear()
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	lobby_changed.emit()


## 連線沒了：說明原因；如果正在比賽就回到連線頁。
func _drop(reason: String) -> void:
	var racing := state == State.RACE
	leave()
	notice = reason
	if racing:
		_open_lobby()
	lobby_changed.emit()


func _make_me(id: int) -> void:
	me = OnlinePlayer.new()
	me.id = id
	me.name = PlayerName.get_saved()
	me.car = GameState.get_selected_car()
	me.tyre = GameState.get_selected_tyre()
	me.drivetrain = GameState.drivetrain


func _on_connected() -> void:
	_make_me(multiplayer.get_unique_id())
	_set_patience(HOST_ID, PATIENCE_LOADING)
	_hello.rpc_id(HOST_ID, PROTOCOL, me.to_data())


func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		_set_patience(id, PATIENCE_LOADING)


func _on_peer_disconnected(id: int) -> void:
	peer_left.emit(id)
	if not is_host() or find(id) == null:
		return
	players.erase(find(id))
	_send_lobby()
	_start_when_loaded()


func _set_patience(id: int, limits: Array) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var peer := enet.get_peer(id) if enet else null
	if peer:
		peer.set_timeout(32, limits[0], limits[1])


func _set_everyones_patience(limits: Array) -> void:
	if multiplayer.is_server():
		for id in multiplayer.get_peers():
			_set_patience(id, limits)
	else:
		_set_patience(HOST_ID, limits)


@rpc("any_peer", "call_remote", "reliable")
func _hello(version: int, data: Variant) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	var p := OnlinePlayer.from_data(data)
	if version != PROTOCOL or p == null:
		_refused.rpc_id(id, "The host has a different version of the game.")
	elif state != State.LOBBY or players.any(func(o: OnlinePlayer) -> bool: return o.racing):
		_refused.rpc_id(id, "A race is in progress. Try again when it is over.")
	elif players.size() >= MAX_PLAYERS:
		_refused.rpc_id(id, "The room is full.")
	elif find(id) == null:
		p.id = id
		var seats := players.map(func(o: OnlinePlayer) -> int: return o.seat)
		p.seat = range(1, MAX_PLAYERS + 1).filter(func(s: int) -> bool: return not s in seats)[0]
		p.ready = false
		p.racing = false
		players.append(p)
		_send_lobby()


@rpc("authority", "call_remote", "reliable")
func _refused(reason: String) -> void:
	_drop.call_deferred(reason)


# ---------------------------------------------------------------- 房間

## 自己的選擇改了：告訴大家。
func update_me() -> void:
	if is_host():
		_send_lobby()
	elif is_connected_to_room():
		_choose.rpc_id(HOST_ID, me.to_data())
		lobby_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _choose(data: Variant) -> void:
	var id := multiplayer.get_remote_sender_id()
	var old := find(id)
	var p := OnlinePlayer.from_data(data)
	if not is_host() or old == null or p == null:
		return
	p.id = id
	p.seat = old.seat
	players[players.find(old)] = p
	_send_lobby()


## 主機改了設定或名單：送給大家。
func _send_lobby() -> void:
	_lobby.rpc(track.id, laps, damage, players.map(func(p: OnlinePlayer) -> Array: return p.to_data()))
	lobby_changed.emit()


func update_settings() -> void:
	if is_host():
		_send_lobby()


@rpc("authority", "call_remote", "reliable")
func _lobby(track_id: String, p_laps: int, p_damage: bool, list: Array) -> void:
	_read_settings(track_id, p_laps, p_damage)
	players = _read_players(list)
	if state == State.JOINING:
		state = State.LOBBY
	lobby_changed.emit()


func _read_settings(track_id: String, p_laps: int, p_damage: bool) -> void:
	for t in GameState.get_catalog().tracks:
		if t.id == track_id:
			track = t
	laps = clampi(p_laps, 1, RaceSettings.LAP_CHOICES[-1])
	damage = p_damage


## 自己那一筆沿用 me（可能比主機手上的新）。
func _read_players(list: Array) -> Array[OnlinePlayer]:
	var out: Array[OnlinePlayer] = []
	for data in list.slice(0, MAX_PLAYERS):
		var p := OnlinePlayer.from_data(data)
		if p == null:
			continue
		if p.id == me.id:
			me.seat = p.seat
			p = me
		out.append(p)
	return out


# ---------------------------------------------------------------- 開始比賽

func can_start() -> bool:
	return is_host() and state == State.LOBBY and players.size() > 1 \
		and players.all(func(p: OnlinePlayer) -> bool: return p == me or p.ready and not p.racing)


## 主機：發車順序用抽的，大家一起進載入畫面。
func start_race() -> void:
	if not can_start():
		return
	var grid := players.duplicate()
	grid.shuffle()
	_loaded.clear()
	_load_race.rpc(track.id, laps, damage, grid.map(func(p: OnlinePlayer) -> Array: return p.to_data()))


@rpc("authority", "call_local", "reliable")
func _load_race(track_id: String, p_laps: int, p_damage: bool, list: Array) -> void:
	if state != State.LOBBY:
		return
	_read_settings(track_id, p_laps, p_damage)
	var settings := RaceSettings.new()
	settings.online = _read_players(list)
	if not me in settings.online:
		return
	settings.opponents = settings.online.size() - 1
	settings.laps = laps
	settings.contact = false
	settings.damage = damage
	settings.auto_straight = RaceSettings.load_saved().auto_straight
	GameState.race_settings = settings
	GameState.split_screen = false
	GameState.selected_track = track
	GameState.selected_car = me.car
	GameState.selected_tyre = me.tyre
	GameState.drivetrain = me.drivetrain
	state = State.RACE
	_lights_on = false
	_set_everyones_patience(PATIENCE_LOADING)
	me.racing = true
	update_me()
	get_tree().change_scene_to_file(LOADING_SCENE)


## 這台電腦載入完了。全部的人都好了，主機就宣布開始（start_lights）。
func finished_loading() -> void:
	if is_host():
		_loaded[HOST_ID] = true
		_start_when_loaded()
	elif state == State.RACE:
		_loading_done.rpc_id(HOST_ID)


@rpc("any_peer", "call_remote", "reliable")
func _loading_done() -> void:
	if is_host() and state == State.RACE:
		_loaded[multiplayer.get_remote_sender_id()] = true
		_start_when_loaded()


func _start_when_loaded() -> void:
	if state != State.RACE or _lights_on or not _loaded.has(HOST_ID):
		return
	if players.all(func(p: OnlinePlayer) -> bool: return _loaded.has(p.id)):
		_begin.rpc(randf_range(0.4, 1.6))


@rpc("authority", "call_local", "reliable")
func _begin(delay: float) -> void:
	if state != State.RACE or _lights_on:
		return
	_lights_on = true
	lights_delay = clampf(delay, 0.0, 5.0)
	_set_everyones_patience(PATIENCE_RACING)
	start_lights.emit()


## 自己回到房間；其他人可以繼續跑。
func back_to_lobby() -> void:
	if state != State.RACE:
		return
	state = State.LOBBY
	me.racing = false
	me.ready = is_host()
	# 其他人可能還在比賽，之後也可能馬上又要載入
	_set_everyones_patience(PATIENCE_LOADING)
	update_me()
	_open_lobby()


## 主機：結束比賽，大家都回房間。
func end_race() -> void:
	if is_host():
		_end_race.rpc()


@rpc("authority", "call_local", "reliable")
func _end_race() -> void:
	back_to_lobby()


func _open_lobby() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(LOBBY_SCENE)


# ---------------------------------------------------------------- 比賽中

func send_state(data: PackedByteArray) -> void:
	if is_connected_to_room():
		_state.rpc(data)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _state(data: PackedByteArray) -> void:
	state_received.emit(multiplayer.get_remote_sender_id(), data)


func send_report(report: Array) -> void:
	if is_connected_to_room():
		_report.rpc(report)


@rpc("any_peer", "call_remote", "reliable")
func _report(report: Array) -> void:
	report_received.emit(multiplayer.get_remote_sender_id(), report)
