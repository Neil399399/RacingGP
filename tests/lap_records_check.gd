extends SceneTree
## Checks LapRecords save / load / compare logic without driving.
## Usage: godot --headless -s res://tests/lap_records_check.gd

func _init() -> void:
	await process_frame
	var lr: Node = root.get_node("LapRecords")
	lr.save_path = "user://lap_records_check.cfg"
	lr.clear()
	var ok := true
	var combo_s: String = lr.combo_key("gp1", "soft", CarSetup.Drivetrain.RWD)
	var combo_h: String = lr.combo_key("gp1", "hard", CarSetup.Drivetrain.AWD)
	var trace := PackedFloat32Array([0.0, 1.0, 2.0])
	var r: Dictionary = lr.submit("t1", combo_h, 90.0, [30.0, 30.0, 30.0], trace)
	ok = _check(ok, r.combo and r.track and r.previous == INF, "first lap saved as track record")
	r = lr.submit("t1", combo_h, 91.0, [30.0, 31.0, 30.0], trace)
	ok = _check(ok, not r.combo and r.previous == 90.0, "slower lap rejected")
	r = lr.submit("t1", combo_s, 92.0, [30.0, 31.0, 31.0], trace)
	ok = _check(ok, r.combo and not r.track, "other combo gets own record, not track record")
	r = lr.submit("t1", combo_s, 88.5, [29.0, 29.5, 30.0], trace)
	ok = _check(ok, r.combo and r.track and r.previous == 92.0, "faster lap beats combo and track record")
	# Reload from disk
	lr.save_path = "user://other.cfg"
	lr.combos("t1")  # forces a reload from the other path
	lr.save_path = "user://lap_records_check.cfg"
	ok = _check(ok, is_equal_approx(lr.get_record("t1", combo_h).time, 90.0), "combo record persisted")
	ok = _check(ok, is_equal_approx(lr.get_track_record("t1").time, 88.5), "track record = fastest combo")
	ok = _check(ok, lr.get_trace("t1", combo_s) == trace, "trace persisted")
	ok = _check(ok, lr.combos("t1").size() == 2, "two combos listed (traces hidden)")
	ok = _check(ok, lr.get_track_record("nope").is_empty(), "unknown track has no record")
	lr.clear()
	print("LAP RECORDS CHECK: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _check(ok: bool, cond: bool, what: String) -> bool:
	print(("  ok    " if cond else "  FAIL  ") + what)
	return ok and cond
