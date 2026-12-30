class_name RaceSettings
extends RefCounted
## 一場比賽的設定（賽前的比賽設定畫面），存在 user://settings.cfg 的 [race]。

const SAVE_FILE := "settings.cfg"

enum Level { EASY, MEDIUM, HARD, EXPERT }
enum Grid { POLE, MIDDLE, BACK, RANDOM }

const LEVEL_NAMES: Array[String] = ["ROOKIE", "AMATEUR", "PRO", "ELITE"]
const GRID_NAMES: Array[String] = ["POLE POSITION", "MIDFIELD", "BACK OF THE GRID", "RANDOM"]
## 0 = 不限圈數（練習）
const LAP_CHOICES: Array[int] = [0, 1, 2, 3, 5, 8, 10, 15, 20, 30, 50]
const MAX_OPPONENTS := 19
## iPad 效能較低，同場車數較少
const MAX_OPPONENTS_MOBILE := 9

var opponents := 9
var laps := 3
var level: int = Level.MEDIUM
var grid: int = Grid.MIDDLE
## 車子之間會不會碰撞；關閉時會互相穿過
var contact := true
## 撞車會不會影響操控，見 CarDamage
var damage := true
## 直線模式自動開翼片；false = 自己按鍵。iPad 預設自動
var auto_straight := OS.has_feature("mobile")
## 生涯賽季的一站：對手與發車格由賽季決定；一般比賽是 null，也不會存檔
var career: Career
## 連線比賽的所有玩家（包括自己），順序就是發車格；其他比賽是空的，也不會存檔
var online: Array[OnlinePlayer] = []


static func max_opponents() -> int:
	return MAX_OPPONENTS_MOBILE if OS.has_feature("mobile") else MAX_OPPONENTS


## 沒有對手、不限圈數：和原本的單人練習相同。
static func practice() -> RaceSettings:
	var s := RaceSettings.new()
	s.opponents = 0
	s.laps = 0
	return s


static func load_saved() -> RaceSettings:
	var s := RaceSettings.new()
	if max_opponents() < MAX_OPPONENTS:
		s.opponents = 5
	var cfg := ConfigFile.new()
	if cfg.load(SaveFolder.file(SAVE_FILE)) == OK:
		s.opponents = int(cfg.get_value("race", "opponents", s.opponents))
		s.laps = int(cfg.get_value("race", "laps", s.laps))
		s.level = int(cfg.get_value("race", "level", s.level))
		s.grid = int(cfg.get_value("race", "grid", s.grid))
		s.contact = bool(cfg.get_value("race", "contact", s.contact))
		s.damage = bool(cfg.get_value("race", "damage", s.damage))
		s.auto_straight = bool(cfg.get_value("race", "auto_straight", s.auto_straight))
	s.opponents = clampi(s.opponents, 0, max_opponents())
	if not s.laps in LAP_CHOICES:
		s.laps = 3
	s.level = clampi(s.level, 0, Level.size() - 1)
	s.grid = clampi(s.grid, 0, Grid.size() - 1)
	return s


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	cfg.set_value("race", "opponents", opponents)
	cfg.set_value("race", "laps", laps)
	cfg.set_value("race", "level", level)
	cfg.set_value("race", "grid", grid)
	cfg.set_value("race", "contact", contact)
	cfg.set_value("race", "damage", damage)
	cfg.set_value("race", "auto_straight", auto_straight)
	cfg.save(SaveFolder.file(SAVE_FILE))


## 只存這一項：比賽中從暫停選單改的，不動其他設定。
static func save_auto_straight(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	cfg.set_value("race", "auto_straight", on)
	cfg.save(SaveFolder.file(SAVE_FILE))


## 有名次的比賽（有對手或有圈數限制）；否則是練習。
func is_race() -> bool:
	return opponents > 0 or laps > 0


func is_online() -> bool:
	return not online.is_empty()


## 玩家的發車格（0 = 桿位）。
func player_slot() -> int:
	if career:
		return career.grid().find(Career.PLAYER)
	if is_online():
		return online.find(Online.me)
	match grid:
		Grid.POLE:
			return 0
		Grid.BACK:
			return opponents
		Grid.RANDOM:
			return randi_range(0, opponents)
	return opponents / 2
