extends Check
## 線上排行榜：加入前不上傳、補傳舊紀錄、破紀錄自動上傳、斷線後補傳、改名、退出刪除，以及排行榜頁的操作。
## 伺服器用本機的假伺服器（FakeServer）；真的伺服器由 server/test_leaderboard.mjs 檢查。
## 用法：godot --headless res://tests/leaderboard_check.tscn
##       接上真的伺服器程式：-- http://localhost:8787（先在 server/ 執行 npx wrangler dev --port 8787）

const PAGE := "res://scenes/menu/leaderboard.tscn"

var _server := FakeServer.new()
var _places := []
var _real := ""


func _run() -> void:
	survive_scene_changes()
	var args := OS.get_cmdline_user_args()
	_real = args[0] if not args.is_empty() else ""
	expect(Leaderboard._http_address("wss://a.b/") == "https://a.b", "the server's web address comes from the relay address")
	if _real == "":
		add_child(_server)
		_server.start()
	Leaderboard.url = _address()
	Leaderboard.ranked.connect(func(track: String, place: int, total: int): _places.append([track, place, total]))
	var track := GameState.get_catalog().tracks[0]
	GameState.selected_track = track
	var id := track.record_key()

	_lap(track, "soft", 90.0)
	LapRecords.submit(id, "gp1|medium|rwd", 70.0, [20.0, 20.0, 30.0], [], track.start_revision + 1)
	await wait(0.5)
	expect(not Leaderboard.is_joined() and _server.requests == 0, "nothing is sent before joining")

	PlayerName.save("NEIL")
	Leaderboard.join()
	await _until_synced()
	var board := await Leaderboard.fetch(track)
	expect(board.total == 1 and board.me != null and board.me.name == "NEIL" and board.me.time == 90.0,
		"joining sends the earlier record, but not one from another start line")
	expect(_places == [[id, 1, 1]], "the place after sending is reported")

	_lap(track, "soft", 88.25)
	await _until_synced()
	board = await Leaderboard.fetch(track)
	expect(board.me.time == 88.25, "a new record is sent by itself")

	Leaderboard.url = "http://127.0.0.1:9"
	_lap(track, "hard", 87.0)
	await _until_synced()
	expect(not Leaderboard.online and (await Leaderboard.fetch(track)).is_empty(), "no connection is noticed")
	Leaderboard.url = _address()
	Leaderboard._loaded_path = ""  # 像是重開遊戲
	Leaderboard.sync()
	await _until_synced()
	board = await Leaderboard.fetch(track)
	expect(Leaderboard.online and board.me.time == 87.0 and board.me.tyre == "hard", "the missed lap is sent after a restart")
	var before := _server.requests
	Leaderboard.sync()
	await _until_synced()
	expect(_server.requests == before, "nothing is sent twice")

	await _check_track_select(track)
	await _check_page(track)
	await _check_hud(track)


func _check_track_select(track: TrackDefinition) -> void:
	get_tree().change_scene_to_file("res://scenes/menu/track_select.tscn")
	await wait(0.2)
	var page := get_tree().current_scene
	await _online_time_shown(page, track)
	var text: String = page.online_label.text
	expect(page.online_label.visible and "1:27.000" in text and "NEIL" in text, "track select shows the fastest lap online and who drove it (%s)" % text.c_escape())
	await _press(&"ui_down")
	await _online_time_shown(page, GameState.get_catalog().tracks[1])
	expect(page.online_label.text.ends_with(I18n.t("NO RECORD YET")), "and says so when nobody has driven the circuit")
	Leaderboard.url = "http://127.0.0.1:9"
	await _press(&"ui_down")
	await wait(1.0)
	expect(not page.online_label.visible, "without a connection it shows nothing")
	Leaderboard.url = _address()
	GameState.selected_track = track


func _online_time_shown(page: Node, track: TrackDefinition) -> void:
	while not page._boards.has(track):
		await frames()


func _check_hud(track: TrackDefinition) -> void:
	GameState.race_settings = RaceSettings.practice()
	var race: Race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	await frames(2)
	race.hud.toast("Record saved", 0.5)
	Leaderboard.ranked.emit("elsewhere", 9, 9)
	Leaderboard.ranked.emit(track.record_key(), 3, 12)
	await frames(2)
	expect(race.hud.toast_label.text == "Record saved", "the place waits for the message before it")
	await wait(1.0)
	expect(race.hud.toast_panel.visible and race.hud.toast_label.text == "Online leaderboard: P3 of 12", "then the race shows the place on this circuit")
	race.queue_free()
	await frames(2)


func _check_page(track: TrackDefinition) -> void:
	get_tree().change_scene_to_file(PAGE)
	await wait(0.2)
	var page := get_tree().current_scene
	expect(page.list.has_focus(), "the circuit list has focus")
	await _loaded(page)
	expect(page.table.board.total == 1 and not page.message.visible, "the page shows the board")
	await _press(&"ui_down")
	await _loaded(page)
	expect(page._index == 1 and page.message.text == I18n.t("No lap times on this circuit yet."), "a circuit without laps says so")
	await _press(&"ui_up")
	await _press(&"ui_right")
	expect(page.join_button.has_focus(), "right goes to the join / leave button")

	page.name_row.edit.text = "尼爾"
	page.name_row.edit.text_changed.emit("尼爾")
	Leaderboard.sync()
	await _until_synced()
	await _loaded(page)
	expect(page.table.board.me.name == "尼爾", "a new name is sent")

	await _press(&"ui_accept")
	await _until_synced()
	await _loaded(page)
	expect(not Leaderboard.is_joined() and page.table.board.total == 0, "leaving removes the laps from the server")
	expect(LapRecords.get_record(track.record_key(), "gp1|hard|rwd").time == 87.0, "the records on this device stay")
	_lap(track, "soft", 80.0)
	await wait(0.5)
	expect((await Leaderboard.fetch(track)).total == 0, "nothing is sent after leaving")

	PlayerName.save("")
	await _press(&"ui_accept")
	expect(not Leaderboard.is_joined() and page.name_row.edit.has_focus(), "joining asks for a name first")
	PlayerName.save("NEIL")
	page._toggle_joined()
	await _until_synced()
	await _loaded(page)
	expect(page.table.board.me != null and page.table.board.me.time == 80.0, "joining again brings the laps back")
	page._toggle_joined()
	await _until_synced()


func _lap(track: TrackDefinition, tyre: String, time: float) -> void:
	LapRecords.submit(track.record_key(), "gp1|%s|rwd" % tyre, time, [30.0, 30.0, time - 60.0], [], track.start_revision)


func _address() -> String:
	return _real if _real != "" else "http://127.0.0.1:%d" % _server.port


func _until_synced() -> void:
	await frames(2)
	while Leaderboard.is_busy():
		await frames()


func _loaded(page: Node) -> void:
	await frames(2)
	while page._loading:
		await frames()


func _press(action: StringName) -> void:
	for pressed in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await frames(2)


## 只有一位玩家的排行榜伺服器，行為同 server/src/leaderboard.js。
class FakeServer extends Node:
	var port := 0
	var requests := 0
	var _tcp := TCPServer.new()
	var _clients: Array[StreamPeerTCP] = []
	var _received := {}
	var _name := ""
	var _laps := {}

	func start() -> void:
		_tcp.listen(0, "127.0.0.1")
		port = _tcp.get_local_port()

	func _process(_delta: float) -> void:
		while _tcp.is_connection_available():
			_clients.append(_tcp.take_connection())
		for c in _clients.duplicate():
			c.poll()
			if c.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				_clients.erase(c)
				continue
			var bytes: PackedByteArray = _received.get(c, PackedByteArray())
			if c.get_available_bytes() > 0:
				bytes.append_array(c.get_data(c.get_available_bytes())[1])
				_received[c] = bytes
			var text := bytes.get_string_from_utf8()
			var end := text.find("\r\n\r\n")
			if end < 0:
				continue
			var head := text.left(end)
			var body := text.substr(end + 4)
			var length := 0
			for line in head.split("\r\n"):
				if line.to_lower().begins_with("content-length:"):
					length = int(line.get_slice(":", 1))
			if body.to_utf8_buffer().size() < length:
				continue
			var reply := JSON.stringify(_answer(head.get_slice(" ", 0), head.get_slice(" ", 1), body)).to_utf8_buffer()
			c.put_data(("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % reply.size()).to_utf8_buffer() + reply)
			_received[c] = PackedByteArray()

	func _answer(method: String, path: String, body: String) -> Dictionary:
		if method == "GET":
			var best = null
			for lap in _laps.values():
				if lap.board == path.get_file() and (best == null or lap.time < best.time):
					best = lap
			if best == null:
				return {"total": 0, "top": [], "me": null}
			var row: Dictionary = best.merged({"name": _name, "rank": 1, "me": true})
			return {"total": 1, "top": [row], "me": row}
		requests += 1
		if method == "DELETE":
			_laps.clear()
			return {"ok": true}
		var sent: Dictionary = JSON.parse_string(body)
		_name = sent.name
		for lap in sent.laps:
			_laps["%s|%s" % [lap.board, lap.tyre]] = lap
		return {"ok": true, "board": sent.laps[0].board, "rank": 1, "total": 1} if sent.laps.size() == 1 else {"ok": true}
