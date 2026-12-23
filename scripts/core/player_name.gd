class_name PlayerName
extends RefCounted
## 玩家的名稱：積分榜、名次表、成績表都用它。存在 user://settings.cfg 的 [player]，沒填就顯示「你」。

const SAVE_FILE := "settings.cfg"
const MAX_LENGTH := 12

static var _name := ""
static var _loaded_path := ""


## 玩家填的名稱；沒填是空字串。
static func get_saved() -> String:
	var path := SaveFolder.file(SAVE_FILE)
	if _loaded_path != path:
		_loaded_path = path
		var cfg := ConfigFile.new()
		cfg.load(path)
		_name = _clean(str(cfg.get_value("player", "name", "")))
	return _name


static func save(value: String) -> void:
	value = _clean(value)
	if value == get_saved():
		return
	_name = value
	var cfg := ConfigFile.new()
	cfg.load(_loaded_path)
	cfg.set_value("player", "name", value)
	var err := cfg.save(_loaded_path)
	if err != OK:
		push_warning("Could not save the player name to %s (%s)" % [_loaded_path, error_string(err)])


## 畫面上顯示的名稱。
static func display() -> String:
	return I18n.t("YOU") if get_saved().is_empty() else get_saved()


static func _clean(value: String) -> String:
	return value.strip_escapes().strip_edges().left(MAX_LENGTH)
