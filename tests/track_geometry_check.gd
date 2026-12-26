extends Check
## TrackGeometry 只靠 TrackDefinition 就能回答長度、位置、彎道與分段，不建立 Track 節點。
## 用法：godot --headless res://tests/track_geometry_check.tscn

## 彎中央有小反折、只看中點會判錯方向的彎：賽道檔名、彎道編號、方向（1 = 右彎）
const TRICKY := [["az-2016", 15, 1.0], ["bh-2002", 14, 1.0], ["sa-2021", 20, -1.0]]
## 模型長度和官方長度最多差多少
const LENGTH_TOLERANCE := 0.03
## 真實的行駛方向和第一個彎：方向反了或起終點放錯直線，至少有一項會不對
const ANTICLOCKWISE := ["ae-2009", "az-2016", "br-1940", "sa-2021", "sg-2008", "us-2012", "us-2022", "us-2023"]
const FIRST_TURN_LEFT := ["ae-2009", "az-2016", "br-1940", "ca-1978", "es-2026", "sa-2021", "sg-2008", "us-2012", "us-2023"]
## 發車格要在直線上：桿位到起終點線之間最多轉幾度
const GRID_BEND := 5.0
## 照安全速度跑一圈，賽車線的時間最多是中心線的幾倍（2026-12 量到 0.85~0.96）
const LINE_TIME := 0.97
## 估算圈速時的極速（m/s）
const LINE_TOP_SPEED := 88.0


func _run() -> void:
	for def in tracks_to_check([]):
		_check_track(def)
		if def.first_gp > 0:
			_check_start(def)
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
	_check_racing_line(def, geo)


## 賽車線要留在路面內，而且明顯比中心線快（外、內、外）。
func _check_racing_line(def: TrackDefinition, geo: TrackGeometry) -> void:
	var line := RaceLine.new(geo)
	var profile := line.make_profile(CarSetup.new(), 1.0)
	var widest := 0.0
	var on_line := 0.0
	var on_center := 0.0
	for i in line.count:
		widest = maxf(widest, absf(line.lateral[i]))
		on_line += line.step / minf(profile.line_high[i], LINE_TOP_SPEED)
		on_center += line.step / minf(profile.center_high[i], LINE_TOP_SPEED)
	expect(widest <= geo.road_half_width - TrackGeometry.RACING_LINE_MARGIN + 0.01, "%s: racing line stays on the road (%.1f of %.1f m)" % [def.id, widest, geo.road_half_width])
	expect(on_line < on_center * LINE_TIME, "%s: racing line is faster than the centre line (%.2f x the time)" % [def.id, on_line / on_center])


func _check_start(def: TrackDefinition) -> void:
	var geo := TrackGeometry.new(def)
	var area := 0.0
	for i in def.points.size():
		area += def.points[i - 1].cross(def.points[i])
	# y 向南，所以順時針的面積是正的
	expect((area < 0.0) == (def.id in ANTICLOCKWISE), "%s: runs %s" % [def.id, "anticlockwise" if def.id in ANTICLOCKWISE else "clockwise"])
	var left := def.id in FIRST_TURN_LEFT
	expect(geo.corners[0].side == (-1.0 if left else 1.0), "%s: turn 1 goes %s, %.0f m after the line" % [def.id, "left" if left else "right", geo.corners[0].start])
	var bend := rad_to_deg(geo.frame_at(-Track.GRID_FIRST)[1].angle_to(geo.frame_at(0.0)[1]))
	expect(bend < GRID_BEND, "%s: pole position faces the start line (%.1f°)" % [def.id, bend])
