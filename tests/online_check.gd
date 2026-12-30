extends Check
## 連線比賽：真的開另外幾個遊戲（tests/online_guest.gd），經由網路加入、一起比賽、中途斷線、完賽、回房間。
## 用法：godot --headless res://tests/online_check.tscn（不能加 --fixed-fps，幾個遊戲的時間才會一致）
## 經由轉送伺服器：先在 server/ 執行 npx wrangler dev，再加上 -- ws://localhost:8787

## 比對對手車的位置時，允許的平均 / 最大誤差（公尺）。單獨跑約 0.4 / 0.6；機器忙的時候遊戲會卡住一下，要留餘裕
const MEAN_ERROR := 1.5
const MAX_ERROR := 8.0

var folder: DirAccess
var guest := 0
var quitter := 0
## 轉送伺服器的網址；空的 = 直接連
var relay := ""


func _init() -> void:
	time_limit = 240.0


func _launch(mode: String, where := Online.room_code if relay else "127.0.0.1") -> int:
	return OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://tests/online_guest.tscn", "--log-file", folder.get_current_dir().path_join(mode + ".log"),
		"--", mode, str(Online.port), folder.get_current_dir(), where, relay])


## 等到條件成立；逾時回傳 false。
func _until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await frames()
	return true


func _read(file: String) -> Variant:
	return str_to_var(FileAccess.get_file_as_string(folder.get_current_dir().path_join(file)))


func _run() -> void:
	folder = DirAccess.create_temp("racinggp-online-%d" % OS.get_process_id())
	Online.port = 30000 + OS.get_process_id() % 20000
	_check_data()
	if not OS.get_cmdline_user_args().is_empty():
		relay = OS.get_cmdline_user_args()[0]
	Online.relay_url = relay
	survive_scene_changes()
	PlayerName.save("HOST")
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	get_tree().change_scene_to_file(Online.LOBBY_SCENE)
	await frames(3)
	var lobby := get_tree().current_scene as OnlineLobby
	expect(lobby != null and lobby.entry_page.visible and get_viewport().gui_get_focus_owner() == (lobby.online_button if relay else lobby.host_button), "the page starts with OPEN A ROOM")
	lobby.address_row.edit.text = "hello"
	lobby._join()
	expect(Online.state == Online.State.OFFLINE and not lobby.notice.text.is_empty(), "something that is not an IP address is explained")
	if relay:
		lobby.address_row.edit.text = "zz zz2"
		lobby._join()
		expect(await _until(func(): return Online.state == Online.State.OFFLINE, 10.0) and Online.notice == "There is no room with this code.", "a wrong room code is explained")
		lobby._open_online_room()
		expect(await _until(func(): return Online.state == Online.State.LOBBY, 10.0) and lobby.address.text == Online.room_code, "the room gets a code (%s)" % Online.room_code)
	else:
		lobby._open_room()
	expect(lobby.room_page.visible and Online.is_host() and Online.players.size() == 1, "opening a room")
	Online.start_race()
	expect(Online.state == Online.State.LOBBY, "nobody to race against: no start")

	var old := _launch("old")
	expect(await _until(func(): return not OS.is_process_running(old), 30.0) and OS.get_process_exit_code(old) == 0, "a different version of the game is refused")
	guest = _launch("racer")
	expect(await _until(func(): return Online.players.size() == 2, 30.0), "a second game joins")
	quitter = _launch("quitter")
	expect(await _until(func(): return Online.players.size() == 3, 30.0), "a third one too")
	var garage := GameState.get_garage()
	if not expect(await _until(func(): return Online.can_start(), 20.0), "everybody gets ready"):
		return
	var p := Online.players[1]
	expect(p.name == "racer" and p.car == garage.cars[2] and p.tyre == garage.tyres[0], "the host sees the name, car and tyres they chose")
	lobby._change(&"laps", -1)
	lobby._change(&"laps", -1)
	lobby._change(&"laps", -1)
	expect(Online.laps == 1, "an online race always has a finish")
	lobby._confirm()
	await _check_race()
	_stop()


func _stop() -> void:
	if OS.is_process_running(guest):
		OS.kill(guest)
	for log_file in folder.get_files():
		if log_file.ends_with(".log"):
			for line in FileAccess.get_file_as_string(folder.get_current_dir().path_join(log_file)).split("\n"):
				if line.contains("FAIL") or line.contains("ERROR"):
					print("  [%s] %s" % [log_file, line])


func _check_data() -> void:
	var s := CarState.new()
	s.time = 12.5
	s.position = Vector3(1234.5, -3.25, -987.0)
	s.rotation = Quaternion(Vector3.UP, 1.2)
	s.velocity = Vector3(80, 0, -20)
	s.rpm = 11500
	s.gear = -1
	s.compression[2] = 0.1
	var data := s.pack()
	var r := CarState.unpack(data)
	expect(data.size() == CarState.SIZE and r.position == s.position and r.rotation.angle_to(s.rotation) < 0.001 and r.velocity == s.velocity \
		and r.rpm == s.rpm and r.gear == -1 and absf(r.compression[2] - 0.1) < 0.002, "a car survives being sent (%d bytes)" % data.size())
	expect(CarState.unpack(data.slice(1)) == null, "a short packet is ignored")
	s.position.x = NAN
	expect(CarState.unpack(s.pack()) == null, "a packet without a valid position is ignored")
	expect(OnlinePlayer.from_data([1, "a"]) == null and OnlinePlayer.from_data("x") == null, "so is a malformed player")
	var e := RaceEntry.new()
	expect(not e.read_report([1, 2]) and not e.read_report([1, 0.0, 0.0, 0.0, true, INF, 0, 0.0]) and e.laps_done == 0, "and a malformed result")
	expect(Online.read_code(" k7m-2p ") == "K7M2P" and Online.read_code("K7M20").is_empty() and Online.read_code("K7M2").is_empty(), "room codes can be typed loosely")
	expect(Array(Online.sort_addresses(["::1", "127.0.0.1", "172.20.0.1", "10.0.0.5", "8.8.8.8", "192.168.1.2"])) == ["192.168.1.2", "10.0.0.5", "172.20.0.1"], "home network addresses come first")


func _check_race() -> void:
	expect(await _until(func(): return get_tree().current_scene is Race, 90.0), "everybody loads and the race begins")
	var race := get_tree().current_scene as Race
	if race == null:
		return
	var d := race.director
	expect(d.entries.size() == 3 and d.entries.filter(func(e: RaceEntry) -> bool: return e.peer != 0).size() == 2, "three cars on the grid, two driven elsewhere")
	var other: RaceEntry
	var gone: RaceEntry
	for e in d.entries:
		if e.driver_name == "racer":
			other = e
		elif e.driver_name == "quitter":
			gone = e
	expect(other != null and gone != null and other.car_def == GameState.get_garage().cars[2], "with their names and cars")
	await _until(func(): return d.running, 20.0)
	d.take_over_player()

	# 對手車在這裡的位置，和他自己電腦上同一個比賽時間的位置比較
	var seen := {}
	while d.time < 14.0:
		await physics_frames()
		seen[d.time] = other.car.global_position
	expect(await _until(func(): return FileAccess.file_exists(folder.get_current_dir().path_join("path.txt")), 20.0), "the other game wrote down where it was")
	_compare(seen, _read("path.txt"))
	expect(not other.car.is_physics_processing() or other.car.freeze, "the other car runs no physics here")
	expect(other.car.forward_speed > 5.0 and other.car.rpm > 4000.0, "its speed and engine are shown")

	race.set_paused(true)
	var before := d.time
	await wait(0.5)
	expect(race.hud.pause_menu.visible and not get_tree().paused and d.time > before + 0.3, "the race goes on while the menu is open")
	expect(not race.car.controls_enabled, "nobody drives my car meanwhile")
	race.restart()
	expect(get_tree().current_scene == race, "an online race cannot be restarted")
	race.set_paused(false)
	await frames(2)
	expect(race.car.controls_enabled, "closing the menu gives the car back")

	OS.kill(quitter)  # 遊戲當掉或網路斷了：沒有道別
	expect(await _until(func(): return not gone.car.visible, 6.0), "a car without news disappears")
	expect(await _until(func(): return gone.retired, 25.0), "a lost player is taken out of the race")
	expect(gone.position == 3 and RaceResults.result_text(d, 2) == "LEFT", "and listed last")

	FileAccess.open(folder.get_current_dir().path_join("finish.txt"), FileAccess.WRITE).store_string("1")
	expect(await _until(func(): return other.finished, 20.0), "the other player finishes")
	expect(not d.player.finished and other.position == 1, "I have not, so they are first")
	d.player.line_count = 1
	expect(await _until(func(): return race.hud.results.visible, 10.0), "my results open after I finish")
	expect(await _until(func(): return FileAccess.file_exists(folder.get_current_dir().path_join("results.txt")), 20.0), "theirs too")
	var here := d.order.map(func(e: RaceEntry) -> float: return e.finish_time)
	var there: Array = _read("results.txt")
	# 寫成文字再讀回來，最後一位小數可能不同
	var same := here.size() == there.size() and range(here.size()).all(func(i: int) -> bool: return is_equal_approx(here[i], there[i]))
	expect(same, "both games show the same finishing times (%s, %s)" % [here, there])

	race.hud.results.buttons[2].pressed.emit()
	await frames(3)
	var lobby := get_tree().current_scene as OnlineLobby
	expect(lobby != null and lobby.room_page.visible and Online.players.size() == 2, "BACK TO THE ROOM keeps the players together")
	expect(await _until(func(): return not Online.players[1].racing, 10.0) and not Online.can_start(), "everybody has to get ready again")
	lobby._back()
	expect(Online.state == Online.State.OFFLINE and lobby.entry_page.visible, "leaving closes the room")
	expect(await _until(func(): return not OS.is_process_running(guest), 20.0) and OS.get_process_exit_code(guest) == 0, "the other game was told, and all was well there")


func _compare(seen: Dictionary, path: Dictionary) -> void:
	var times := path.keys()
	times.sort()
	var worst := 0.0
	var sum := 0.0
	var count := 0
	for t: float in seen:
		var i := times.bsearch(t)
		if t < 1.0 or i == 0 or i >= times.size():
			continue
		var a: float = times[i - 1]
		var b: float = times[i]
		var real: Vector3 = (path[a] as Vector3).lerp(path[b], (t - a) / (b - a))
		var error := real.distance_to(seen[t])
		worst = maxf(worst, error)
		sum += error
		count += 1
	var travelled := (path[times[0]] as Vector3).distance_to(path[times[-1]])
	expect(count > 300 and travelled > 100.0, "the other car drove (%d m, %d samples)" % [travelled, count])
	expect(sum / maxf(count, 1.0) < MEAN_ERROR and worst < MAX_ERROR, "it is shown where it really is (off by %.2f m on average, %.2f m at most)" % [sum / maxf(count, 1.0), worst])
