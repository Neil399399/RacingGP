extends Check
## 比賽中四輪都超出賽道：第 3 次警告，第 4 次起每次加罰 5 秒，罰時算進完賽名次。
## 玩家的車直接搬到路邊再搬回來；最後搶在 AI 前面過線，確認會因為罰時掉名次。
## 用法：godot --headless --fixed-fps 120 res://tests/race_penalty_check.tscn

var _race: Race
var _director: RaceDirector
var _me: RaceEntry
var _length := 0.0
var _edge := 0.0


func _run() -> void:
	seed(3)
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	var s := RaceSettings.new()
	s.opponents = 2
	s.laps = 1
	s.level = RaceSettings.Level.HARD
	s.grid = RaceSettings.Grid.BACK
	GameState.race_settings = s
	await _start_race()
	await _check_counting()
	await _check_finish()
	_race.queue_free()
	await frames()

	s.opponents = 0
	await _start_race()
	await _go_out(_edge + 2.5)
	expect(_me.track_limits == 0 and _me.penalty == 0.0, "driving alone against the clock: no count, no penalty")
	_race.queue_free()


func _start_race() -> void:
	_race = load("res://scenes/race.tscn").instantiate()
	add_child(_race)
	_director = _race.director
	_me = _director.player
	_me.car.driver = Driver.new()
	_length = _race.track.geometry.length
	_edge = _race.track.geometry.road_half_width
	_race.begin()
	while not _director.running:
		await physics_frames()
	_me.car.get_node(^"BoundsGuard").set_physics_process(false)
	await _hop_to(200.0)


func _check_counting() -> void:
	await _go_out(_edge)
	expect(_me.track_limits == 0, "two wheels off: not counted")

	await _go_out(_edge + 2.5)
	expect(_me.track_limits == 1 and _toast() == "Track limits 1/3 (lap invalidated)", "first time: counted (%s)" % _toast())
	await _go_out(_edge + 2.5, 0.3)
	await _go_out(_edge + 2.5)
	expect(_me.track_limits == 2, "off, back for a moment and off again counts once (%d)" % _me.track_limits)
	expect(_me.penalty == 0.0, "no penalty yet")

	await _go_out(_edge + 2.5)
	expect(_me.track_limits == 3 and _me.penalty == 0.0 and _toast().begins_with("WARNING"), "third time: warning only (%s)" % _toast())
	await _go_out(_edge + 2.5)
	expect(_me.penalty == 5.0 and _toast() == "Track limits: +5 s penalty (total +5 s)", "fourth time: 5 s (%s)" % _toast())
	await _go_out(_edge + 2.5)
	expect(_me.penalty == 10.0, "fifth time: 10 s in total")


## 玩家比 AI 早一點過線，但罰時比差距大。
func _check_finish() -> void:
	var leader := _director.entries[0] if _director.entries[0].distance > _director.entries[1].distance else _director.entries[1]
	while leader.distance < _length - 700.0 and _director.time < 200.0:
		await physics_frames()
	await _hop_to(_length - 60.0)
	_me.car.linear_velocity = -_me.car.global_basis.z * 60.0
	while not _me.finished and _director.time < 200.0:
		await physics_frames()
	if not expect(_me.finished and not leader.finished, "the player crosses the line first"):
		return
	expect(_me.position > 1, "the expected order already includes the penalty (P%d)" % _me.position)
	expect(RaceResults.result_text(_director, _me.position - 1) == UiStyle.fmt_time(_me.total_time()), "total time shown while the cars ahead are still driving")
	while not _director.entries.all(func(e: RaceEntry) -> bool: return e.finished) and _director.time < 200.0:
		await physics_frames()
	expect(_me.finish_time < leader.finish_time and _me.total_time() > leader.total_time(), "the penalty is larger than the gap")
	expect(leader.position < _me.position, "the car behind on the road wins")
	var times := _director.order.map(func(e: RaceEntry) -> float: return e.total_time())
	var sorted := times.duplicate()
	sorted.sort()
	expect(times == sorted and times[-1] < INF, "results are ordered by time including penalties")
	expect(RaceResults.result_text(_director, _me.position - 1) == "+%.3f" % (_me.total_time() - _director.order[0].total_time()), "the gap in the results includes the penalty")


func _toast() -> String:
	return _race.hud.toast_label.text


## 到路邊 0.2 秒再回到賽道中間待 back 秒。
func _go_out(lateral: float, back := 1.3) -> void:
	await _stay(lateral, 0.2)
	await _stay(0.0, back)


func _stay(lateral: float, seconds: float) -> void:
	# 賽道外的地面比路面低一點，車子要放低，輪子才碰得到
	var at := _race.track.geometry.transform_at_progress(_me.progress, lateral, 0.05 if lateral == 0.0 else -0.08)
	for i in roundi(seconds * 120.0):
		_me.car.teleport(at)
		await physics_frames()


## 沿著賽道把玩家搬到指定里程；一步太遠會認不出過線。
func _hop_to(distance: float) -> void:
	while _me.distance < distance - 1.0:
		var to := minf(_me.distance + 30.0, distance)
		_me.car.teleport(_race.track.geometry.transform_at_progress(fposmod(to, _length), 0.0, 0.05))
		await physics_frames(2)
