extends Node
## 累計遊玩時數：遊戲開著、視窗在前景的時間都算（選單、比賽、暫停、分割畫面）。
## 存在自己的 user://play_time.cfg：每分鐘都會寫一次，不和玩家的設定放在同一個檔案。

const SAVE_FILE := "play_time.cfg"
const SAVE_EVERY := 60.0
## 一幀最多算幾秒。載入時卡住的幾秒照算；電腦睡眠或 iPad 切到背景後回來的那一大段不算。
const MAX_STEP := 10.0

var seconds := 0.0:
	get:
		_load_if_needed()
		return seconds

var _loaded_path := ""
var _unsaved := 0.0
var _focused := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # 暫停時也算


func _process(delta: float) -> void:
	if _focused:
		add(delta)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focused = true
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focused = false
			save()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_EXIT_TREE:
			save()


func add(delta: float) -> void:
	var step := minf(delta, MAX_STEP)
	seconds += step
	_unsaved += step
	if _unsaved >= SAVE_EVERY:
		save()


func save() -> void:
	if _unsaved <= 0.0:
		return
	_unsaved = 0.0
	var cfg := ConfigFile.new()
	cfg.set_value("play_time", "seconds", seconds)
	var err := cfg.save(_loaded_path)
	if err != OK:
		push_warning("Could not save the play time to %s (%s)" % [_loaded_path, error_string(err)])


## 「12 小時 34 分」；不到一小時只顯示分鐘。
func text() -> String:
	var minutes := int(seconds / 60.0)
	if minutes < 60:
		return I18n.f("%d min", minutes)
	@warning_ignore("integer_division")
	return I18n.f("%d h %d min", [minutes / 60, minutes % 60])


## 存檔資料夾換了（檢查會這樣做）就重讀，不會把一邊的時數寫到另一邊。
func _load_if_needed() -> void:
	var path := SaveFolder.file(SAVE_FILE)
	if _loaded_path == path:
		return
	_loaded_path = path
	_unsaved = 0.0
	var cfg := ConfigFile.new()
	cfg.load(path)
	var saved: Variant = cfg.get_value("play_time", "seconds", 0.0)
	seconds = maxf(saved, 0.0) if saved is float or saved is int else 0.0
