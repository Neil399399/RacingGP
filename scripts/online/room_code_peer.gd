class_name RoomCodePeer
extends MultiplayerPeerExtension
## 透過網際網路上的轉送伺服器連線（server/src/relay.js），用房間代碼找到彼此。
## 不同網路的玩家通常連不到對方的電腦，所以大家都連到伺服器，由它轉送封包。
## 對 Godot 來說和 ENetMultiplayerPeer 一樣是一個 MultiplayerPeer，Online 的 RPC 不用知道走哪一條路。
##
## 走的是 WebSocket，封包一定會到、也一定照順序；網路塞住時，過時的位置封包就不送了。

## 主機的房間開好了，代碼在 code
signal room_opened

const HOST_ID := 1
## 伺服器不讓人進去時的關閉代碼；原因寫在關閉訊息裡
const REFUSED := 4000
const PING_EVERY := 5000
## 傳不出去的資料積到這麼多位元組，就跳過不重要的封包
const BACKLOG := 4096

var code := ""
## 進不去的原因：full（滿了）、no_room（沒有這個房間）；連線失敗時才有
var refusal := ""

var _socket := WebSocketPeer.new()
var _status := MultiplayerPeer.CONNECTION_CONNECTING
var _id := 0
var _players := {}
var _packets: Array[Array] = []   ## [誰送的, 內容]
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel := 0
var _refusing := false
var _next_ping := 0


## code 空的 = 開新房間。
func open(server: String, room_code := "") -> Error:
	var url := server.trim_suffix("/") + ("/host" if room_code.is_empty() else "/join/" + room_code)
	return _socket.connect_to_url(url)


func _poll() -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_socket.poll()
	while _socket.get_available_packet_count() > 0:
		var data := _socket.get_packet()
		if _socket.was_string_packet():
			_read_notice(data.get_string_from_utf8())
		elif data.size() > 4:
			_packets.append([data.decode_s32(0), data.slice(4)])
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if Time.get_ticks_msec() >= _next_ping:
				_next_ping = Time.get_ticks_msec() + PING_EVERY
				_socket.send_text("ping")
		WebSocketPeer.STATE_CLOSED:
			_status = MultiplayerPeer.CONNECTION_DISCONNECTED
			if _socket.get_close_code() == REFUSED:
				refusal = _socket.get_close_reason()


func _read_notice(text: String) -> void:
	var notice: Variant = JSON.parse_string(text) if text != "pong" else null
	if not notice is Dictionary:
		return
	match notice.get("type"):
		"welcome":
			_id = int(notice.id)
			code = str(notice.code)
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			for other: float in notice.players:
				_add(int(other))
			if _id == HOST_ID:
				room_opened.emit()
		"joined":
			_add(int(notice.id))
		"left":
			_players.erase(int(notice.id))
			peer_disconnected.emit(int(notice.id))


func _add(other: int) -> void:
	_players[other] = true
	peer_connected.emit(other)


func _put_packet_script(data: PackedByteArray) -> Error:
	if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNCONFIGURED
	if _mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE and _socket.get_current_outbound_buffered_amount() > BACKLOG:
		return OK
	var frame := PackedByteArray([0, 0, 0, 0])
	frame.encode_s32(0, _target)
	frame.append_array(data)
	return _socket.send(frame)


func _get_packet_script() -> PackedByteArray:
	return _packets.pop_front()[1]


func _get_packet_peer() -> int:
	return _packets[0][0] if not _packets.is_empty() else 0


func _get_available_packet_count() -> int:
	return _packets.size()


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_packet_channel() -> int:
	return 0


func _get_max_packet_size() -> int:
	return 16 * 1024 - 4


func _set_target_peer(id: int) -> void:
	_target = id


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _get_unique_id() -> int:
	return _id


func _is_server() -> bool:
	return _id == HOST_ID


## 大家都直接看得到彼此，不用再請主機轉送一次。
func _is_server_relay_supported() -> bool:
	return false


func _set_refuse_new_connections(on: bool) -> void:
	_refusing = on


func _is_refusing_new_connections() -> bool:
	return _refusing


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _disconnect_peer(id: int, force: bool) -> void:
	_players.erase(id)
	if not force:
		peer_disconnected.emit(id)


func _close() -> void:
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_packets.clear()
	_players.clear()
	_socket.close()
	_socket.poll()  # 馬上送出道別，之後就沒有人呼叫 _poll 了
