extends Check
## Headless AI 比賽：所有車（含玩家的車）都由 AI 開，跑完設定的圈數後檢查名次、圈數與穩定度。
## 用法：godot --headless --fixed-fps 120 res://tests/ai_race_test.tscn -- [賽道 id] [對手數] [圈數] [難度 0-3] [上限秒數] [seed]
## 例：-- it-1922 9 2 1

signal _race_over

var race: Race
var director: RaceDirector
var limit := 900.0
var elapsed := 0.0
var rescues := 0
var off_track := 0.0
var close_time := 0.0
var overtakes := 0
var openings := 0
var overtake_grants := 0
var overtake_used := 0
var _t0 := 0
var ticks := 0
var _last_order: Array = []
var _last_pos := {}
var _was_open := {}
var _had_overtake := {}
var _used_overtake := {}
var _overlap := 0


func _init() -> void:
	time_limit = 900.0  # 圈數多時要跑很久；比賽時間的上限是 limit


func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var track_id := a[0] if a.size() > 0 else "test_circuit"
	limit = float(a[4]) if a.size() > 4 else 900.0
	seed(int(a[5]) if a.size() > 5 else 1)
	GameState.selected_track = load("res://resources/tracks/%s.tres" % track_id)
	var s := RaceSettings.new()
	s.opponents = int(a[1]) if a.size() > 1 else 9
	s.laps = int(a[2]) if a.size() > 2 else 2
	s.level = int(a[3]) if a.size() > 3 else RaceSettings.Level.MEDIUM
	s.grid = RaceSettings.Grid.MIDDLE
	GameState.race_settings = s
	race = (load("res://scenes/race.tscn") as PackedScene).instantiate()
	add_child(race)
	director = race.director
	director.take_over_player()
	var lv: Array = RaceDirector.LEVELS[s.level]
	director.player.ai.pace = lv[0]
	director.player.ai.power = lv[1]
	director.player.driver_name = "PLAYER"
	race.begin()
	await _race_over
	set_physics_process(false)
	_judge()


func _physics_process(delta: float) -> void:
	if director == null or not director.running:
		return
	elapsed += delta
	ticks += 1
	if _t0 == 0:
		_t0 = Time.get_ticks_usec()
	for e in director.entries:
		# 一步移動超過 5 m = 被重置
		if _last_pos.has(e) and e.car.global_position.distance_to(_last_pos[e]) > 5.0:
			rescues += 1
			print("  RESCUE %s at %.0f m (t %.1f)" % [e.driver_name, e.progress, elapsed])
		_last_pos[e] = e.car.global_position
		if e.car.aero.is_open and not _was_open.get(e, false):
			openings += 1
		_was_open[e] = e.car.aero.is_open
		var ot := e.car.overtake
		if ot.granted and not _had_overtake.get(e, false):
			overtake_grants += 1
			_used_overtake[e] = false
		_had_overtake[e] = ot.granted
		if ot.granted and ot.charge() < 1.0 and not _used_overtake[e]:
			_used_overtake[e] = true
			overtake_used += 1
		if e.car.wheels_off_track >= 3:
			off_track += delta
	if ticks % 12 == 0:
		_check_overlap()
		if elapsed > 15.0:
			for i in director.order.size():
				if not _last_order.is_empty() and _last_order[i] != director.order[i]:
					overtakes += 1
		_last_order = director.order.duplicate()
	if director.entries.all(func(e: RaceEntry) -> bool: return e.finished) or elapsed > limit:
		_race_over.emit()


## 兩台車的車身中心疊在一起的次數（每 0.1 秒取樣）。
func _check_overlap() -> void:
	for i in director.entries.size():
		for j in range(i + 1, director.entries.size()):
			var a := director.entries[i].car
			var b := director.entries[j].car
			var d := a.global_transform.affine_inverse() * b.global_position
			if absf(d.z) < 4.8 and absf(d.x) < 1.7 and absf(d.y) < 1.0:
				_overlap += 1


func _judge() -> void:
	var laps := director.settings.laps
	for e in director.order:
		print("P%-2d %-14s %-16s %s laps %d  time %s  best %s  wear %.1f%%" % [e.position, e.driver_name, e.car_def.display_name, e.tyre.letter, e.laps_done,
			LapTimer.format_time(e.finish_time), LapTimer.format_time(e.best_lap), e.car.tyre_wears()[2] * 100.0])
	var n := director.entries.size()
	var km := 0.0
	for e in director.entries:
		km += e.laps_done * director.track.geometry.length / 1000.0
	var limits := 0
	for e in director.entries:
		limits += e.track_limits
	print("track limits exceeded %d time(s)" % limits)
	print("%s  cars %d  rescues %d  off-track %.1f s  position changes %d  body overlaps %d  wing openings %d  overtake mode %d used of %d  %.2f ms/step" % [
		director.track.def.display_name, n, rescues, off_track, overtakes / 2, _overlap, openings, overtake_used, overtake_grants, (Time.get_ticks_usec() - _t0) / 1000.0 / maxi(ticks, 1)])
	expect(director.order.all(func(e: RaceEntry) -> bool: return e.finished), "every car finishes within %.0f s" % limit)
	expect(director.order[0].laps_done == laps, "the winner drives %d lap(s)" % laps)
	# 平均每 25 車公里最多被重置一次
	expect(rescues <= maxf(1.0, km / 25.0), "at most one rescue per 25 km (%d in %.0f km)" % [rescues, km])
	# 每個直線區段平均打開一次左右：太少 = AI 沒在用，太多 = 跟車時一直開開關關
	var zones := 0
	for z in director.track.def.straight_zones:
		# 跨過起終點線的區段，起跑時會多用一次
		zones += n * (laps + (1 if z.x > z.y else 0))
	if zones > 0:
		expect(openings >= zones * 0.7 and openings <= zones * 1.6, "wings open about once per straight zone (%d for %d zones)" % [openings, zones])
	if n > 1 and laps > 1:
		expect(overtake_grants > 0 and overtake_used > 0, "AI drivers get overtake mode and use it (%d of %d)" % [overtake_used, overtake_grants])
