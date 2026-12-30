class_name RaceSync
extends Node
## 連線比賽中的同步，掛在 Race 底下：把自己的車送給大家，把收到的套到別人的車上。
## 每個人的圈數、時間、罰時都由他自己的電腦判定再告訴大家，所以每台電腦上的成績一定相同。

signal player_left(entry: RaceEntry)

## 每幾個物理步送一次（120 Hz / 4 = 每秒 30 次）
const SEND_EVERY := 4
## 經過轉送伺服器時每秒 20 次：免費額度依封包數計算
const SEND_EVERY_RELAY := 6

var director: RaceDirector
var _entries := {}   ## 網路編號 -> RaceEntry
var _cars := {}      ## 網路編號 -> RemoteCar
var _step := 0


func setup(p_director: RaceDirector) -> void:
	director = p_director
	for e in director.entries:
		if e.peer == 0:
			continue
		var remote := RemoteCar.new()
		remote.name = "RemoteCar"
		remote.director = director
		e.car.add_child(remote)
		_entries[e.peer] = e
		_cars[e.peer] = remote
	Online.state_received.connect(_on_state)
	Online.report_received.connect(_on_report)
	Online.peer_left.connect(_on_left)
	director.lap_done.connect(_send_report)
	director.entry_finished.connect(_send_report)
	director.track_limits_exceeded.connect(_send_report)
	# 載入途中就離開的人
	for id: int in _entries:
		if Online.find(id) == null:
			_on_left(id)


func _physics_process(_delta: float) -> void:
	_step += 1
	if _step % (SEND_EVERY if Online.room_code.is_empty() else SEND_EVERY_RELAY) == 0:
		var s := director.player.car.read_state()
		s.time = director.time
		Online.send_state(s.pack())


func _on_state(id: int, data: PackedByteArray) -> void:
	var s := CarState.unpack(data)
	if s and _cars.has(id) and not _entries[id].retired:
		_cars[id].receive(s)


func _send_report(e: RaceEntry) -> void:
	if e.is_player:
		Online.send_report(e.to_report())


func _on_report(id: int, report: Array) -> void:
	if _entries.has(id):
		director.apply_report(_entries[id], report)


func _on_left(id: int) -> void:
	if not _entries.has(id) or _entries[id].retired:
		return
	_cars[id].remove()
	director.retire(_entries[id])
	player_left.emit(_entries[id])
