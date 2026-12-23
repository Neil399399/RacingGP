extends Check
## Checks LapRecords save / load / compare logic without driving.
## Usage: godot --headless res://tests/lap_records_check.tscn

func _run() -> void:
	var combo_s: String = LapRecords.combo_key("gp1", "soft", CarSetup.Drivetrain.RWD)
	var combo_h: String = LapRecords.combo_key("gp1", "hard", CarSetup.Drivetrain.AWD)
	var trace := PackedFloat32Array([0.0, 1.0, 2.0])
	var r: Dictionary = LapRecords.submit("t1", combo_h, 90.0, [30.0, 30.0, 30.0], trace)
	expect(r.combo and r.track and r.previous == INF, "first lap saved as track record")
	r = LapRecords.submit("t1", combo_h, 91.0, [30.0, 31.0, 30.0], trace)
	expect(not r.combo and r.previous == 90.0, "slower lap rejected")
	r = LapRecords.submit("t1", combo_s, 92.0, [30.0, 31.0, 31.0], trace)
	expect(r.combo and not r.track, "other combo gets own record, not track record")
	r = LapRecords.submit("t1", combo_s, 88.5, [29.0, 29.5, 30.0], trace)
	expect(r.combo and r.track and r.previous == 92.0, "faster lap beats combo and track record")
	# Reload from disk
	LapRecords._cfg = null
	expect(is_equal_approx(LapRecords.get_record("t1", combo_h).time, 90.0), "combo record persisted")
	expect(is_equal_approx(LapRecords.get_track_record("t1").time, 88.5), "track record = fastest combo")
	expect(LapRecords.get_trace("t1", combo_s) == trace, "trace persisted")
	expect(LapRecords.combos("t1").size() == 2, "two combos listed (traces hidden)")
	expect(LapRecords.get_track_record("nope").is_empty(), "unknown track has no record")
	_check_moved_start_line(combo_s, trace)


## 起終點移動後：整圈時間留著，分段和 Delta 軌跡不再拿來比。
func _check_moved_start_line(combo: String, trace: PackedFloat32Array) -> void:
	var timer := LapTimer.new()
	timer.load_records("t1", combo)
	expect(timer.record_lap == 88.5 and timer.best_sectors[0] == 29.0, "same start line: lap and sectors loaded")
	LapRecords.submit("t1", combo, 80.0, [26.0, 27.0, 27.0], trace, 1)
	timer.load_records("t1", combo)
	expect(timer.record_lap == 80.0 and timer.best_sectors == [INF, INF, INF], "start line moved: lap kept, sectors dropped")
	timer.free()
