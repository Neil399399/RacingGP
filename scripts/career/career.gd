class_name Career
extends RefCounted
## 一個生涯賽季：賽程、固定的車手名單、每站名次與積分，存在 user://career.cfg。
## 積分不另外存，一律由每站名次算出來，所以不會對不起來。

const SAVE_FILE := "career.cfg"
const VERSION := 1
const HUB_SCENE := "res://scenes/menu/career_hub.tscn"
const NEW_SEASON_SCENE := "res://scenes/menu/career_setup.tscn"

## 前十名的積分（F1 現行規則，沒有最快圈加分）
const POINTS: Array[int] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1]
## 玩家在車手名單裡固定是第 0 位
const PLAYER := 0
## 每站的狀態起伏：對手的實力會在自己的水準上下浮動這麼多（實力範圍是 -1 ~ 1）
const FORM := 0.35

enum Length { SHORT, FULL }
const LENGTH_NAMES: Array[String] = ["SHORT", "FULL"]
## 賽道 id（TrackDefinition.id）。FULL 是 2026 年實際舉行的 22 站，依舉行順序
const CALENDARS := [
	["au-1953", "jp-1962", "mc-1929", "gb-1948", "be-1925", "it-1922", "sg-2008", "ae-2009"],
	["au-1953", "cn-2004", "jp-1962", "us-2022", "ca-1978", "mc-1929", "es-1991", "at-1969", "gb-1948", "be-1925", "hu-1986",
		"nl-1948", "it-1922", "es-2026", "az-2016", "sg-2008", "us-2012", "mx-1962", "br-1940", "us-2023", "qa-2004", "ae-2009"],
]

var calendar: Array = []              ## 賽道 id
var drivers: Array[Dictionary] = []   ## {name, car（車款 id）, skill}；第 PLAYER 位是玩家
var results: Array = []               ## 每站一個陣列：車手編號，依名次排
var laps := 3
var level: int = RaceSettings.Level.MEDIUM
var contact := true


## 開新賽季：對手的名字、車款與實力在這裡決定，整季不變。
static func create(length: int, car_id: String, p_laps: int, p_level: int, p_contact: bool) -> Career:
	var c := Career.new()
	c.calendar = CALENDARS[length].duplicate()
	c.laps = p_laps
	c.level = p_level
	c.contact = p_contact
	c.drivers.append({"name": "", "car": car_id, "skill": 0.0})
	var names := RaceDirector.NAMES.duplicate()
	names.shuffle()
	var cars := GameState.get_garage().cars.duplicate()
	cars.shuffle()
	var rivals := RaceSettings.max_opponents()
	for i in rivals:
		# 實力平均分布在最強到最弱之間，每季都有爭冠的人和墊底的人
		c.drivers.append({"name": names[i], "car": cars[i % cars.size()].id, "skill": lerpf(1.0, -1.0, float(i) / maxi(rivals - 1, 1))})
	return c


## 讀存檔；沒有賽季、或存檔內容不能用時回傳 null。
static func load_saved() -> Career:
	var cfg := ConfigFile.new()
	if cfg.load(SaveFolder.file(SAVE_FILE)) != OK or cfg.get_value("season", "version", 0) != VERSION:
		return null
	var c := Career.new()
	c.calendar = cfg.get_value("season", "calendar", [])
	c.drivers.assign(cfg.get_value("season", "drivers", []))
	c.results = cfg.get_value("season", "results", [])
	c.laps = int(cfg.get_value("season", "laps", c.laps))
	c.level = int(cfg.get_value("season", "level", c.level))
	c.contact = bool(cfg.get_value("season", "contact", c.contact))
	if not c._is_usable():
		push_warning("Career save could not be used: %s" % SaveFolder.file(SAVE_FILE))
		return null
	return c


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("season", "version", VERSION)
	cfg.set_value("season", "calendar", calendar)
	cfg.set_value("season", "drivers", drivers)
	cfg.set_value("season", "results", results)
	cfg.set_value("season", "laps", laps)
	cfg.set_value("season", "level", level)
	cfg.set_value("season", "contact", contact)
	var path := SaveFolder.file(SAVE_FILE)
	var err := cfg.save(path)
	if err != OK:
		push_warning("Could not save the career to %s (%s)" % [path, error_string(err)])


func _is_usable() -> bool:
	return not calendar.is_empty() and drivers.size() > 1 and results.size() <= calendar.size() \
		and calendar.all(func(id: String) -> bool: return find_track(id) != null) \
		and drivers.all(func(d: Dictionary) -> bool: return find_car(d.car) != null) \
		and results.all(func(r: Array) -> bool: return r.size() == drivers.size()) \
		and laps > 0 and level >= 0 and level < RaceSettings.LEVEL_NAMES.size()


static func find_track(id: String) -> TrackDefinition:
	for t in GameState.get_catalog().tracks:
		if t.id == id:
			return t
	return null


static func find_car(id: String) -> CarDefinition:
	for c in GameState.get_garage().cars:
		if c.id == id:
			return c
	return null


# ---------------------------------------------------------------- 賽程

## 下一站是第幾站（0 起算）；賽季結束時等於站數。
func round_index() -> int:
	return results.size()


func is_finished() -> bool:
	return results.size() >= calendar.size()


## 下一站的賽道；賽季結束時是最後一站。
func current_track() -> TrackDefinition:
	return find_track(calendar[mini(round_index(), calendar.size() - 1)])


## 把下一站設成目前的比賽，接著載入比賽場景就會開始。
func prepare_race() -> void:
	GameState.selected_track = current_track()
	GameState.selected_car = find_car(drivers[PLAYER].car)
	var s := RaceSettings.new()
	s.career = self
	s.opponents = drivers.size() - 1
	s.laps = laps
	s.level = level
	s.contact = contact
	var saved := RaceSettings.load_saved()
	s.auto_straight = saved.auto_straight
	s.damage = saved.damage
	GameState.race_settings = s


## 記下一站的名次並存檔。同一站可以重複呼叫，後面的蓋過前面的。
func record(p_round: int, order: Array) -> void:
	if p_round < results.size():
		if results[p_round] == order:
			return
		results[p_round] = order
	else:
		results.append(order)
	save()


# ---------------------------------------------------------------- 積分

## place：名次，0 起算。
static func points_for(place: int) -> int:
	return POINTS[place] if place < POINTS.size() else 0


func points(driver: int) -> int:
	var sum := 0
	for r: Array in results:
		sum += points_for(r.find(driver))
	return sum


func wins(driver: int) -> int:
	return results.filter(func(r: Array) -> bool: return r[0] == driver).size()


## 某站的名次（1 起算）。
func position_in(p_round: int, driver: int) -> int:
	return results[p_round].find(driver) + 1


## 車手編號，依積分排。同分時比誰的冠軍多，再比第二名、第三名……（F1 規則）
func standings() -> Array[int]:
	var keys := {}
	var out: Array[int] = []
	for d in drivers.size():
		var places := []
		places.resize(drivers.size())
		places.fill(0)
		for r: Array in results:
			places[r.find(d)] += 1
		keys[d] = [points(d)] + places
		out.append(d)
	out.sort_custom(func(a: int, b: int) -> bool:
		return a < b if keys[a] == keys[b] else keys[a] > keys[b])
	return out


# ---------------------------------------------------------------- 發車格

## 下一站的發車順序（車手編號）。第一站玩家在中段、對手照實力；之後照積分榜。
func grid() -> Array[int]:
	if not results.is_empty():
		return standings()
	var out: Array[int] = []
	for d in range(1, drivers.size()):
		out.append(d)
	out.insert(out.size() / 2, PLAYER)
	return out


## 給 RaceDirector 的對手名單，依發車順序。
func rivals_on_grid() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in grid():
		if d != PLAYER:
			var skill := clampf(drivers[d].skill + randf_range(-FORM, FORM), -1.0, 1.0)
			out.append({"index": d, "name": drivers[d].name, "car": find_car(drivers[d].car), "skill": skill})
	return out
