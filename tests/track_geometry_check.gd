extends Check
## TrackGeometry 只靠 TrackDefinition 就能回答長度、位置、彎道與分段，不建立 Track 節點。
## 用法：godot --headless res://tests/track_geometry_check.tscn

## 彎中央有小反折、只看中點會判錯方向的彎：賽道檔名、彎道編號、方向（1 = 右彎）
const TRICKY := [["az-2016", 15, 1.0], ["bh-2002", 15, 1.0], ["sa-2021", 20, -1.0], ["us-2023", 16, 1.0]]
## 模型長度和官方長度最多差多少
const LENGTH_TOLERANCE := 0.03


func _run() -> void:
	for def in tracks_to_check([]):
		_check_track(def)
	for t: Array in TRICKY:
		var geo := TrackGeometry.new(load("res://resources/tracks/%s.tres" % t[0]))
		expect(geo.corners[t[1] - 1].side == t[2], "%s: turn %d goes %s" % [t[0], t[1], "right" if t[2] > 0.0 else "left"])


func _check_track(def: TrackDefinition) -> void:
	var geo := TrackGeometry.new(def)
	if def.official_length_m > 0.0:
		expect(absf(geo.length / def.official_length_m - 1.0) < LENGTH_TOLERANCE, "%s: %.0f m long, officially %.0f m" % [def.id, geo.length, def.official_length_m])
	var ordered := not geo.corners.is_empty()
	var last_end := 0.0
	for c in geo.corners:
		ordered = ordered and c.start >= last_end and c.end > c.start and c.end <= geo.length and absf(c.side) == 1.0
		last_end = c.end
	expect(ordered, "%s: %d turns, in order, each left or right" % [def.id, geo.corners.size()])
	var sectors := geo.sector_start(0) == 0.0 and geo.sector_start(TrackGeometry.SECTORS) == geo.length
	for i in TrackGeometry.SECTORS:
		sectors = sectors and geo.sector_at(geo.sector_start(i) + 1.0) == i and geo.sector_at(geo.sector_start(i + 1) - 1.0) == i
	expect(sectors, "%s: %d sectors cover the lap" % [def.id, TrackGeometry.SECTORS])
	var off := 0.0
	for k in 20:
		var p := geo.length * k / 20.0
		off = maxf(off, absf(wrapf(geo.progress_near(geo.position_at(p), p) - p, -geo.length * 0.5, geo.length * 0.5)))
	expect(off < 1.0 and geo.position_at(0.0).distance_to(geo.position_at(geo.length)) < 0.01, "%s: position and distance agree (within %.2f m), lap closes" % [def.id, off])
