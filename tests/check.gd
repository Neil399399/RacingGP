class_name Check
extends Node
## 所有檢查共用的底：斷言、逾時、結束碼、玩家存檔的隔離都在這裡。
##
## 寫新檢查：tests/xxx_check.gd 繼承 Check，把內容寫在 _run()，再配一個同名的 .tscn。
##
##     extends Check
##     func _run() -> void:
##         expect(1 + 1 == 2, "one and one is two")
##
## _run() 可以 await；它結束時檢查就結束，不用自己呼叫 quit()。結束碼 0 = 通過，以下都算失敗（1）：
## - 有 expect() 不成立，或一個 expect() 都沒有執行到（例如賽道檔名打錯，什麼都沒測）
## - 執行中出現腳本錯誤（GDScript 出錯只會中斷那個函式，不會自己停下來）
## - 超過 time_limit 秒還沒結束
##
## 執行期間 SaveFolder 指到暫存資料夾，從空的存檔、英文介面開始，結束後刪掉，不會讀寫玩家的檔案。
##
## 車聲預設停用，要檢查聲音的在 _init() 裡設 with_sound = true。Godot 4.8 每次改音量都會換掉一份資料，
## 兩幀後就釋放；檢查的一幀只有幾毫秒，音訊執行緒在忙碌的機器上被晾在一旁時，會讀到已釋放的記憶體而當掉
## （godotengine/godot#124217）。

## 最多跑幾秒（實際時間）；要改就在 _init() 裡設定。程式卡死在迴圈裡時由 run_all.py 停掉。
var time_limit := 300.0
var with_sound := false

var _passed := 0
var _failed := 0
var _over := false
var _saves: DirAccess
var _errors := ErrorCounter.new()


func _enter_tree() -> void:
	OS.add_logger(_errors)
	if not with_sound:
		get_tree().node_added.connect(_mute)
	# create_temp 只用時間取名，run_all.py 同時啟動的檢查偶爾會撞名而失敗，所以加上行程編號
	_saves = DirAccess.create_temp("racinggp-check-%d" % OS.get_process_id())
	SaveFolder.path = _saves.get_current_dir()
	Leaderboard.url = ""  # 檢查不連正式的伺服器
	# Autoload 比檢查早載入，已經讀過玩家的檔案，要重讀一次
	Graphics.load_saved()
	Volume.load_saved()
	I18n.set_language(I18n.EN)
	InputSetup.load_saved()


func _ready() -> void:
	var limit := Timer.new()
	limit.process_mode = Node.PROCESS_MODE_ALWAYS
	limit.timeout.connect(_check_time)
	add_child(limit)
	limit.start(0.5)
	_start.call_deferred()


## 檢查的內容，由子類別實作。
func _run() -> void:
	expect(false, "%s has no _run()" % name)


## 成立就是通過。印出結果，並回傳 ok，方便不成立時提早離開。
func expect(ok: bool, what: String) -> bool:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if ok:
		_passed += 1
	else:
		_failed += 1
	return ok


func frames(count := 1) -> void:
	for i in count:
		await get_tree().process_frame


func physics_frames(count := 1) -> void:
	for i in count:
		await get_tree().physics_frame


## 等幾秒，暫停時照樣計時。用遊戲的時鐘而不是實際時間：載入場景卡住的那一幀不會把等待時間吃掉。
func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## 命令列指定的賽道（檔名或 id），沒指定就是全部。
func tracks_to_check(names := OS.get_cmdline_user_args()) -> Array[TrackDefinition]:
	var found: Array[TrackDefinition] = []
	for def: TrackDefinition in GameState.get_catalog().tracks:
		if names.is_empty() or def.id in names or def.resource_path.get_file().get_basename() in names:
			found.append(def)
	return found


## 要切換場景的檢查先呼叫：把「目前場景」換成空節點，切換時才不會連檢查一起釋放。
func survive_scene_changes() -> void:
	var placeholder := Node.new()
	get_tree().root.add_child(placeholder)
	get_tree().current_scene = placeholder


func _mute(node: Node) -> void:
	if node is EngineAudio or node is RivalAudio:
		node.process_mode = Node.PROCESS_MODE_DISABLED


func _start() -> void:
	await _run()
	_conclude()


func _check_time() -> void:
	if Time.get_ticks_msec() / 1000.0 > time_limit:
		expect(false, "finished within %.0f s" % time_limit)
		_conclude()


func _conclude() -> void:
	if _over:
		return
	_over = true
	if _passed + _failed == 0:
		expect(false, "at least one thing was checked")
	if _errors.count > 0:
		expect(false, "no script errors (%d)" % _errors.count)
	print("RESULT: %s (%d ok, %d failed)" % ["FAIL" if _failed else "PASS", _passed, _failed])
	get_tree().quit(1 if _failed else 0)


## 數腳本錯誤。其他錯誤（引擎的、push_error）不算，有些是正常的。
class ErrorCounter extends Logger:
	var count := 0

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			count += 1
