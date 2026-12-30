extends Check
## tests/online_check.gd 開的另一個遊戲，不單獨執行。參數：角色、連接埠、交換檔案用的資料夾、
## 房間代碼或位址、轉送伺服器的網址（可以是空的）。
## - old：版本不同，應該被拒絕
## - racer：加入、比賽、完賽、回房間，直到主機關閉房間
## - quitter：加入後一直開，等著被強制結束

var folder := ""


func _until(condition: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await frames()
	return true


func _write(file: String, value: Variant) -> void:
	# 先寫到別的檔名再改名，對方才不會讀到一半
	var path := folder.path_join(file)
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	f.store_string(var_to_str(value))
	f.close()
	DirAccess.rename_absolute(path + ".tmp", path)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	Online.port = int(args[1])
	folder = args[2]
	var where := args[3]
	Online.relay_url = args[4]
	survive_scene_changes()
	PlayerName.save(args[0])
	if args[0] == "old":
		Online.multiplayer.connected_to_server.disconnect(Online._on_connected)
		Online.multiplayer.connected_to_server.connect(func():
			Online._make_me(2)
			Online._hello.rpc_id(1, Online.PROTOCOL + 1, Online.me.to_data()))
		Online.join(where)
		expect(await _until(func(): return Online.state == Online.State.OFFLINE, 10.0), "refused")
		expect(Online.notice == "The host has a different version of the game.", "and told why")
		return

	get_tree().change_scene_to_file(Online.LOBBY_SCENE)
	await frames(3)
	var lobby := get_tree().current_scene as OnlineLobby
	lobby.address_row.edit.text = where
	lobby._join()
	expect(await _until(func(): return Online.state == Online.State.LOBBY, 10.0), "in the room")
	expect(OnlineLobby._saved_address() == where, "the address is remembered")
	var track := Online.track
	lobby._change(&"track", 1)
	expect(Online.track == track and track.id == "test", "only the host changes the circuit")
	Online.me.car = GameState.get_garage().cars[2]
	Online.me.tyre = GameState.get_garage().tyres[0]
	Online.update_me()
	lobby._confirm()
	expect(await _until(func(): return get_tree().current_scene is Race, 120.0), "racing")
	var race := get_tree().current_scene as Race
	var d := race.director
	await _until(func(): return d.running, 20.0)
	d.take_over_player()
	var path := {}
	while d.time < 14.2:
		await physics_frames()
		path[d.time] = race.car.global_position
	if args[0] == "quitter":
		await wait(200.0)
		return
	_write("path.txt", path)
	expect(await _until(func(): return FileAccess.file_exists(folder.path_join("finish.txt")), 60.0), "time to finish")
	d.player.line_count = 1
	expect(await _until(func(): return race.hud.results.visible and d.order.all(func(e: RaceEntry) -> bool: return e.finished or e.retired), 30.0), "results")
	_write("results.txt", d.order.map(func(e: RaceEntry) -> float: return e.finish_time))
	Online.back_to_lobby()
	expect(await _until(func(): return Online.state == Online.State.OFFLINE, 60.0), "the host closes the room")
	await frames(3)
	lobby = get_tree().current_scene as OnlineLobby
	expect(lobby != null and lobby.entry_page.visible and not lobby.notice.text.is_empty(), "and the page says so")
