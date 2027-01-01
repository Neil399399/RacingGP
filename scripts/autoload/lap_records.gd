extends Node
## Saved fastest laps, kept between game sessions in user://lap_records.cfg.
##
## One section per track (TrackDefinition.record_key()). Inside it, one record per
## car + tyre + drivetrain combination, so a soft-tyre lap does not hide
## your hard-tyre best. The track record is the fastest of those combinations.
## Only valid laps are saved. Each record also keeps the lap's distance/time
## trace so the HUD delta can race against it from the first lap.

signal record_set(track_id: String, combo: String, record: Dictionary)

const SAVE_FILE := "lap_records.cfg"
const VERSION := 1
## 車子的性能大改時加 1（1 = 直線模式）。紀錄會記下當時的值：不同就只留單圈時間，分段和 Delta 軌跡不再拿來比。
const CAR_REVISION := 1

var _cfg: ConfigFile
var _loaded_path := ""


static func combo_key(car_id: String, tyre_id: String, drivetrain: int) -> String:
	return "%s|%s|%s" % [car_id, tyre_id, "awd" if drivetrain == CarSetup.Drivetrain.AWD else "rwd"]


## Combination of the current GameState car and tyre. The drivetrain can be
## switched mid-race, so the race passes the one the car is really using.
func current_combo(drivetrain: int = GameState.drivetrain) -> String:
	var car := GameState.get_selected_car()
	var tyre := GameState.get_selected_tyre()
	return combo_key(car.id if car else "", tyre.id if tyre else "", drivetrain)


## Record for one combination; {} if there is none.
## Keys: time, sectors (Array of 3), car, tyre, drivetrain, date (unix seconds),
## start_revision (TrackDefinition.start_revision when it was set; missing = 0),
## car_revision (CAR_REVISION when it was set; missing = 0).
func get_record(track_id: String, combo: String) -> Dictionary:
	var cfg := _config()
	if track_id == "" or not cfg.has_section_key(track_id, combo):
		return {}
	var rec = cfg.get_value(track_id, combo)
	return rec if rec is Dictionary and rec.has("time") else {}


## Fastest record on this track with any car / tyre / drivetrain; {} if none.
func get_track_record(track_id: String) -> Dictionary:
	var best := {}
	for combo in combos(track_id):
		var rec := get_record(track_id, combo)
		if not rec.is_empty() and (best.is_empty() or rec.time < best.time):
			best = rec
	return best


func combos(track_id: String) -> PackedStringArray:
	var cfg := _config()
	if not cfg.has_section(track_id):
		return PackedStringArray()
	return PackedStringArray(Array(cfg.get_section_keys(track_id)).filter(func(k): return not k.begins_with("trace:")))


## Distance trace (lap time every LapTimer.TRACE_STEP m) of the record lap.
func get_trace(track_id: String, combo: String) -> PackedFloat32Array:
	var cfg := _config()
	var key := "trace:" + combo
	if not cfg.has_section_key(track_id, key):
		return PackedFloat32Array()
	var tr = cfg.get_value(track_id, key)
	return tr if tr is PackedFloat32Array else PackedFloat32Array()


## Offer a finished valid lap. Saves it if it beats the stored record for the
## combination. Returns {"combo": bool, "track": bool, "previous": float}
## (previous = old combo record, INF if this is the first).
func submit(track_id: String, combo: String, lap_time: float, sectors: Array, trace: PackedFloat32Array, start_revision := 0) -> Dictionary:
	var result := {"combo": false, "track": false, "previous": INF}
	if track_id == "" or lap_time <= 0.0 or lap_time == INF:
		return result
	var old := get_record(track_id, combo)
	var track_best := get_track_record(track_id)
	if not old.is_empty():
		result.previous = old.time
		if lap_time >= old.time:
			return result
	var parts := combo.split("|")
	var rec := {
		"time": lap_time,
		"sectors": sectors.duplicate(),
		"car": parts[0] if parts.size() > 0 else "",
		"tyre": parts[1] if parts.size() > 1 else "",
		"drivetrain": parts[2] if parts.size() > 2 else "",
		"start_revision": start_revision,
		"car_revision": CAR_REVISION,
		"date": int(Time.get_unix_time_from_system()),
	}
	var cfg := _config()
	cfg.set_value(track_id, combo, rec)
	cfg.set_value(track_id, "trace:" + combo, trace)
	cfg.set_value("meta", "version", VERSION)
	var path := SaveFolder.file(SAVE_FILE)
	var err := cfg.save(path)
	if err != OK:
		push_warning("Could not save lap records to %s (%s)" % [path, error_string(err)])
	result.combo = true
	result.track = track_best.is_empty() or lap_time < track_best.time
	record_set.emit(track_id, combo, rec)
	return result


## Forget every record of one track ("" = all tracks).
func clear(track_id := "") -> void:
	var cfg := _config()
	if track_id == "":
		cfg.clear()
	elif cfg.has_section(track_id):
		cfg.erase_section(track_id)
	cfg.save(SaveFolder.file(SAVE_FILE))


## "GP-1 · S · RWD" for a record (car name from the garage when available).
static func describe(rec: Dictionary) -> String:
	if rec.is_empty():
		return ""
	var names := part_names(rec.get("car", ""), rec.get("tyre", ""))
	return "%s · %s · %s" % [names[0], names[1], String(rec.get("drivetrain", "")).to_upper()]


## [car name, tyre letter] for ids. Ids the garage does not know stay readable.
static func part_names(car_id: String, tyre_id: String) -> PackedStringArray:
	var car_name := car_id
	var tyre_letter := tyre_id.left(1).to_upper()
	var garage := GameState.get_garage()
	if garage:
		for c in garage.cars:
			if c.id == car_id:
				car_name = c.display_name
		for t in garage.tyres:
			if t.id == tyre_id:
				tyre_letter = t.letter
	return PackedStringArray([car_name, tyre_letter])


func _config() -> ConfigFile:
	var path := SaveFolder.file(SAVE_FILE)
	if _cfg == null or _loaded_path != path:
		_cfg = ConfigFile.new()
		_loaded_path = path
		if FileAccess.file_exists(path):
			var err := _cfg.load(path)
			if err != OK:
				push_warning("Could not read lap records %s (%s)" % [path, error_string(err)])
	return _cfg
