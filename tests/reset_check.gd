extends Node
## 按 R 重置，車要回到原來的路段，不能跑到旁邊的對向路段（巴庫）或立體交叉的另一層（鈴鹿）。
## 用法：godot --headless --fixed-fps 120 res://tests/reset_check.tscn [-- 賽道檔名 ...]
## 1. 每條賽道沿線每 STEP 公尺，讓位置從中心線一路移到路面邊緣、再到路外 OFF_ROAD 公尺，追蹤的進度不能離開原路段。
## 2. 只看位置找最近賽道會找錯路段的地方，真的開比賽場景、把車移過去按 R，看車落在哪裡。
## 結束碼 0 = 通過。

const STEP := 10.0
## 衝出路面時離中心線多遠（公尺）；護牆更近的賽道到護牆前為止
const OFF_ROAD := 20.0
## 每次移動多遠：小於 BoundsGuard.JUMP，才不會被當成傳送
const MOVE := 2.0
## 進度離出發點超過這麼多就是跑到別的路段。髮夾彎內側離前後兩邊一樣近，所以要留一點。
const MAX_DRIFT := 80.0

var _failed := 0


func _ready() -> void:
	GameState.race_settings = RaceSettings.practice()
	LapRecords.save_path = "user://reset_check_lap_records.cfg"
	var filter := OS.get_cmdline_user_args()
	var catalog: TrackCatalog = load("res://resources/tracks/track_catalog.tres")
	var tested := 0
	for def: TrackDefinition in catalog.tracks:
		if filter.is_empty() or def.resource_path.get_file().get_basename() in filter:
			tested += 1
			await _check_track(def)
	if tested == 0:
		push_error("找不到賽道：%s" % " ".join(filter))
		_failed += 1
	print("RESET CHECK ", "PASS" if _failed == 0 else "FAIL (%d)" % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


func _check_track(def: TrackDefinition) -> void:
	var geo := TrackGeometry.new(def)
	var on_road := geo.road_half_width - 0.5
	var off_road := minf(OFF_ROAD, geo.wall_offset - 0.5)
	var worst := 0.0
	var worst_at := Vector2.ZERO
	# 會找錯路段的地方：每一處（沿線連續的一段）留跳得最遠的一點。Vector2(進度, 橫向位置)
	var traps: Array[Vector2] = []
	for lat: float in [-off_road, -on_road, on_road, off_road]:
		var last_trap := -INF
		var p := 0.0
		while p < geo.length:
			var progress := p
			for k in range(1, ceili(absf(lat) / MOVE) + 1):
				var x := signf(lat) * minf(k * MOVE, absf(lat))
				progress = geo.progress_near(geo.transform_at_progress(p, x).origin, progress)
			var drift := absf(_gap(geo, progress, p))
			if drift > worst:
				worst = drift
				worst_at = Vector2(p, lat)
			var guess := geo.progress_near(geo.transform_at_progress(p, lat).origin, -1.0)
			if absf(_gap(geo, guess, p)) > MAX_DRIFT:
				if p - last_trap > 100.0:
					traps.append(Vector2(p, lat))
				last_trap = p
			p += STEP
	_check(worst <= MAX_DRIFT, "%s: tracked position stays on its own section (moves at most %.0f m, at %.0f m, %.1f m to the side)" % [def.id, worst, worst_at.x, worst_at.y])
	if not traps.is_empty():
		await _check_reset(def, geo, traps)


## 在真的比賽場景裡把車從中心線移到 traps 的每一點，按 R，看落在哪裡。
func _check_reset(def: TrackDefinition, geo: TrackGeometry, traps: Array[Vector2]) -> void:
	GameState.selected_track = def
	var race: Race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	for trap in traps:
		race.car.teleport(geo.transform_at_progress(trap.x, 0.0, 0.4))
		# 計時器以為車還在上一個地方，從遠處傳送過來要重新認路
		race.timer.setup(race.track, race.car)
		await get_tree().physics_frame
		for k in range(1, ceili(absf(trap.y) / MOVE) + 1):
			race.car.teleport(geo.transform_at_progress(trap.x, signf(trap.y) * minf(k * MOVE, absf(trap.y)), 0.4))
			await get_tree().physics_frame
		await get_tree().physics_frame
		race._reset_car()
		var at := race.car.global_transform
		var landed := geo.progress_near(at.origin, -1.0)
		var facing := (-at.basis.z).dot(-geo.transform_at_progress(trap.x).basis.z)
		_check(absf(_gap(geo, landed, trap.x)) <= MAX_DRIFT and facing > 0.0,
			"%s: reset at %.0f m, %.1f m to the side, lands at %.0f m%s" % [def.id, trap.x, trap.y, landed, "" if facing > 0.0 else ", facing the wrong way"])
	race.queue_free()
	await get_tree().process_frame


func _gap(geo: TrackGeometry, a: float, b: float) -> float:
	return wrapf(a - b, -geo.length * 0.5, geo.length * 0.5)


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1
