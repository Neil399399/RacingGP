extends Check
## 檢查各車的快慢差距貼近 2026 真實賽季：同一位 AI 車手在幾條賽道上開每一台車，比最快單圈。
## 所有車同時跑，但互相看不到也不會碰撞，所以每台車都是自由空氣。改 CarSetup 之後在這裡看結果。
## 用法：godot --headless --fixed-fps 120 res://tests/car_pace_check.tscn -- [賽道檔名,賽道檔名...]

const GARAGE := "res://resources/cars/garage_catalog.tres"
## 一條直線多、一條快彎多：各車強弱不同，只看一條賽道會偏
const TRACKS := ["it-1922", "jp-1962"]
const FASTEST := "ld3"
## 單圈平均落後最快車的百分比。RaceFans 2026 全季統計（W17 0.06、MCL40 0.43、SF-26 0.47、RB22 0.49、R26 1.70），
## 換算成相對 W17。https://www.racefans.net/2026/12/23/the-formula-1-cars-of-2026-ranked-from-slowest-to-fastest/
## 用 8 條賽道校準；這裡只跑 2 條，所以容許誤差較大。
const GAPS := {"ld3": 0.0, "tr5": 0.37, "df2": 0.41, "gp1": 0.43, "pu4": 1.64}
const TOLERANCE := 0.3
const LAPS := 2
## 一條賽道最多跑幾秒（比賽時間）
const LIMIT := 420.0


## 不看車流，永遠走賽車線；也不用超車模式，否則剛好跟在別台後面的車會比較快。
class SoloDriver extends AiDriver:
	func drive(command: DriveCommand, delta: float, speed_kmh: float, car_setup: CarSetup) -> void:
		super(command, delta, speed_kmh, car_setup)
		command.overtake = false

	func _think(dt: float) -> void:
		_use_lane = false
		_lane_weight = move_toward(_lane_weight, 0.0, dt / 1.6)


func _run() -> void:
	seed(1)
	var args := OS.get_cmdline_user_args()
	var tracks: Array = Array(args[0].split(",")) if args.size() > 0 else TRACKS
	var cars := (load(GARAGE) as GarageCatalog).cars
	var sum := {}
	for track: String in tracks:
		var best := await _best_laps(track, cars)
		if not expect(best.size() == cars.size(), "%s: every car finishes %d laps" % [track, LAPS]):
			return
		var text := PackedStringArray()
		for id: String in best:
			var gap: float = (best[id] / best[FASTEST] - 1.0) * 100.0
			sum[id] = sum.get(id, 0.0) + gap
			text.append("%s %+.2f%%" % [id, gap])
		print("  %s %s  %s" % [track, LapTimer.format_time(best[FASTEST]), "  ".join(text)])
	for def in cars:
		if not GAPS.has(def.id):
			print("  --   %s: no real pace to compare with" % def.id)
			continue
		var gap: float = sum[def.id] / tracks.size()
		expect(absf(gap - GAPS[def.id]) <= TOLERANCE, "%s: %.2f%% behind %s on average, real season %.2f%%" % [def.id, gap, FASTEST, GAPS[def.id]])


## 車款 id -> 最快單圈（秒）。沒跑完的車不在裡面。
func _best_laps(track: String, cars: Array[CarDefinition]) -> Dictionary:
	GameState.selected_track = load("res://resources/tracks/%s.tres" % track)
	var s := RaceSettings.new()
	s.opponents = cars.size() - 1
	s.laps = LAPS
	s.level = RaceSettings.Level.EXPERT
	GameState.race_settings = s
	var race := (load("res://scenes/race.tscn") as PackedScene).instantiate() as Race
	add_child(race)
	var director := race.director
	for i in cars.size():
		_drive_alone(director.entries[i], cars[i], director)
	race.begin()
	var time := 0.0
	while time < LIMIT and not director.entries.all(func(e: RaceEntry) -> bool: return e.finished):
		await get_tree().physics_frame
		time += get_physics_process_delta_time()
	var best := {}
	for i in cars.size():
		if director.entries[i].finished:
			best[cars[i].id] = director.entries[i].best_lap
	race.queue_free()
	await frames(2)
	return best


## 換成指定的車與中性胎，交給不看車流的 AI。
func _drive_alone(e: RaceEntry, def: CarDefinition, director: RaceDirector) -> void:
	e.car.apply_setup(def.setup)
	e.tyre = load("res://resources/tyres/medium.tres")
	e.car.set_tyre(e.tyre)
	e.car.set_car_contact(false)
	var ai := SoloDriver.new()
	ai.pace = RaceDirector.LEVELS[RaceSettings.Level.EXPERT][0]
	if director.line.limit < AiDriver.NARROW_LIMIT:
		ai.pace = minf(ai.pace, RaceDirector.NARROW_MAX_PACE)
	e.ai = ai
	ai.setup(e, director)
	e.car.auto_gearbox = true
	e.car.aero.auto = true
	e.car.driver = ai
