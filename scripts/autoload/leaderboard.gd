extends Node
## 線上排行榜：把自己的最快圈傳到伺服器（server/src/leaderboard.js），並讀回每條賽道的排名。
##
## 玩家在排行榜頁加入之後才會上傳。要傳什麼由本機紀錄（LapRecords）和「已經傳過的」比對得出，
## 所以加入前的紀錄、沒網路時跑的圈，下次 sync() 都會補傳。退出就刪掉伺服器上自己的成績；本機紀錄不受影響。
##
## 一個「榜」= 賽道 + 起終點版本 + 車子性能版本：不能互比的圈分在不同的榜。

## 同步告一段落（成功或失敗），看 online 知道連不連得上
signal synced
## 剛傳上去的圈在該賽道排第幾
signal ranked(track_id: String, rank: int, total: int)

const SAVE_FILE := "leaderboard.cfg"
const TIMEOUT := 10.0
const BATCH := 50  ## server/src/leaderboard.js 的 MAX_LAPS
const MIN_TIME := 20.0
const MAX_TIME := 1200.0

## 檢查會換掉
var url := _http_address(Online.relay_url)
## 上次同步有沒有連上
var online := true

var _loaded_path := ""
## 玩家要不要上榜
var _share := false
## 伺服器上可能有自己的資料（退出時要刪）
var _on_server := false
## 代表這個玩家的亂數，只給伺服器看
var _secret := ""
var _sent_name := ""
## 已經傳過的圈："榜|車|輪胎|驅動" -> 秒數
var _sent := {}
var _busy := false
var _again := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	LapRecords.record_set.connect(func(_track, _combo, _record): sync())


static func _http_address(relay: String) -> String:
	return relay.replace("wss://", "https://").replace("ws://", "http://").trim_suffix("/")


func is_available() -> bool:
	return url != ""


func is_joined() -> bool:
	_load()
	return _share


func is_busy() -> bool:
	return _busy


## 開始上傳。要先有車手名稱。
func join() -> void:
	_load()
	if _secret == "":
		_secret = Crypto.new().generate_random_bytes(32).hex_encode()
	_share = true
	_save()
	sync()


## 停止上傳，並刪掉伺服器上自己的成績。沒網路就等下次 sync()。
func leave() -> void:
	_load()
	_share = false
	_save()
	sync()


static func board_of(track: TrackDefinition) -> String:
	return "%s.%d.%d" % [track.record_key(), track.start_revision, LapRecords.CAR_REVISION]


## 一條賽道的排名：{"total", "top": [...], "me": {...} 或 null}；連不上就是 {}。
## 每一列：rank、name、car、tyre、drive、time、sectors、date、me。
func fetch(track: TrackDefinition) -> Dictionary:
	_load()
	var reply := await _request(HTTPClient.METHOD_GET, "/board/" + board_of(track))
	if not (reply.get("top") is Array):
		return {}
	var top: Array = reply.top.filter(_is_row)
	return {"total": int(reply.get("total", top.size())), "top": top, "me": reply.me if _is_row(reply.get("me")) else null}


func _is_row(row: Variant) -> bool:
	return row is Dictionary and row.get("name") is String and row.get("car") is String and row.get("tyre") is String \
			and row.get("drive") is String and _is_number(row.get("time")) and _is_number(row.get("rank"))


func _is_number(value: Variant) -> bool:
	return value is float or value is int


## 把伺服器更新成和本機一樣。正在同步時再呼叫，會在這次之後再做一次。
func sync() -> void:
	_load()
	if not is_available() or not (_share or _on_server):
		return
	_again = true
	if _busy:
		return
	_busy = true
	while _again:
		_again = false
		online = await _sync_once()
		if not online:
			break
	_busy = false
	synced.emit()


func _sync_once() -> bool:
	if not _share:
		if _on_server:
			if (await _request(HTTPClient.METHOD_DELETE, "/laps")).is_empty():
				return false
			_on_server = false
			_sent.clear()
			_sent_name = ""
			_save()
		return true
	var player := PlayerName.get_saved()
	if player == "":
		return true
	var laps := _unsent_laps()
	while not laps.is_empty() or player != _sent_name:
		if not _share:
			return true  # 傳到一半退出了；sync() 會再進來刪除
		var batch := laps.slice(0, BATCH)
		laps = laps.slice(BATCH)
		_on_server = true
		_save()
		var reply := await _request(HTTPClient.METHOD_PUT, "/laps", {"name": player, "laps": batch})
		if reply.is_empty():
			return false
		_sent_name = player
		for lap: Dictionary in batch:
			_sent[_lap_key(lap)] = lap.time
		_save()
		if _is_number(reply.get("rank")) and reply.get("board") is String:
			ranked.emit(reply.board.get_slice(".", 0), int(reply.rank), int(reply.get("total", 0)))
	return true


## 本機紀錄裡，能和現在的榜比較、而且還沒傳過的圈。
func _unsent_laps() -> Array:
	var laps := []
	for track in GameState.get_catalog().tracks:
		for combo in LapRecords.combos(track.record_key()):
			var rec: Dictionary = LapRecords.get_record(track.record_key(), combo)
			if rec.is_empty() or int(rec.get("car_revision", 0)) != LapRecords.CAR_REVISION \
					or int(rec.get("start_revision", 0)) != track.start_revision:
				continue
			var lap := {"board": board_of(track), "car": rec.car, "tyre": rec.tyre, "drive": rec.drivetrain,
				"time": rec.time, "sectors": rec.sectors}
			if _is_sendable(lap) and lap.time < _sent.get(_lap_key(lap), INF):
				laps.append(lap)
	return laps


## 伺服器會整批拒絕不合理的圈，所以先挑掉。
func _is_sendable(lap: Dictionary) -> bool:
	var s: Array = lap.sectors
	return lap.time >= MIN_TIME and lap.time <= MAX_TIME and s.size() == 3 and s.min() > 0.0 \
			and absf(s[0] + s[1] + s[2] - lap.time) < 0.04 and lap.car != "" and lap.tyre != ""


func _lap_key(lap: Dictionary) -> String:
	return "%s|%s|%s|%s" % [lap.board, lap.car, lap.tyre, lap.drive]


## 伺服器的回答；沒連上或被拒絕就是 {}。
func _request(method: HTTPClient.Method, path: String, body: Variant = null) -> Dictionary:
	if not is_available():
		return {}
	var http := HTTPRequest.new()
	http.use_threads = true  # 比賽中上傳，不能讓畫面停頓
	http.timeout = TIMEOUT
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if _secret != "" and (_share or _on_server):
		headers.append("Authorization: Bearer " + _secret)
	var reply := {}
	if http.request(url + path, headers, method, "" if body == null else JSON.stringify(body, "", true, true)) == OK:
		var result: Array = await http.request_completed
		if result[0] == HTTPRequest.RESULT_SUCCESS and result[1] == 200:
			var json := JSON.new()
			if json.parse(result[3].get_string_from_utf8()) == OK and json.data is Dictionary:
				reply = json.data
	http.queue_free()
	return reply


func _load() -> void:
	var path := SaveFolder.file(SAVE_FILE)
	if _loaded_path == path:
		return
	_loaded_path = path
	var cfg := ConfigFile.new()
	cfg.load(path)
	_share = cfg.get_value("player", "share", false)
	_on_server = cfg.get_value("player", "on_server", false)
	_secret = cfg.get_value("player", "secret", "")
	_sent_name = cfg.get_value("player", "sent_name", "")
	_sent = cfg.get_value("player", "sent", {})


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "share", _share)
	cfg.set_value("player", "on_server", _on_server)
	cfg.set_value("player", "secret", _secret)
	cfg.set_value("player", "sent_name", _sent_name)
	cfg.set_value("player", "sent", _sent)
	var err := cfg.save(_loaded_path)
	if err != OK:
		push_warning("Could not save %s (%s)" % [_loaded_path, error_string(err)])
