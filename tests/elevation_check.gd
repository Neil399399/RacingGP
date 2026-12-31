extends Check
## 檢查每條賽道的高低起伏：有高度資料、地形不會凸出路面 / 緩衝區、路面可被射線打到、坡度合理，
## 街道賽的急彎內側不會折過頭。
## 用法：godot --headless res://tests/elevation_check.tscn [-- 賽道 id ...]
## 通過條件：elevation 不是空的、沒有地形凸出、射線全部命中、中心線坡度不超過 MAX_GRADE、路邊坡度不超過 MAX_EDGE_GRADE。

## 真實賽道最陡約 18-20%（Spa 的 Raidillon、Monaco）；2026-12 量到最大 19.6%
const MAX_GRADE := 0.25
## 靠近路邊處的最大坡度。中心線在上坡急彎折得太急時，彎內側的路面會擠成一個突起，中心線上看不出來。
## 2026-12 修好的 Red Bull Ring 2 號彎是 19%（修之前 112%）
const MAX_EDGE_GRADE := 0.35
## 路邊量到哪裡（離路面邊緣多遠，公尺），以及取樣間距
const EDGE_INSET := 0.5
const EDGE_STEP := 2.0
## 街道賽的牆貼著路：彎心半徑比牆到中心線的距離還小時，內側的牆會往回折，露出牆頭擋在路緣上。
## 這些賽道還有這種彎，修好（convert_f1_circuits.py 的 ROUNDED）就從這裡拿掉
const FOLDED_WALLS := ["mc-1929", "sg-2008", "us-2022", "us-2023", "sa-2021", "es-2026"]


func _run() -> void:
	for def in tracks_to_check():
		# 全平的賽道其他項目都會通過，所以資料不見了要另外擋
		expect(not def.elevation.is_empty(), "%-8s has elevation data (if not, run tools/add_track_elevation.py)" % def.id)
		var track: Track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
		track.definition = def
		add_child(track)
		# 等 CSG 烘焙 + 物理同步
		await frames()
		await physics_frames(2)
		_measure(track, def)
		_measure_edges(track.geometry, def)
		if def.style == TrackDefinition.Style.CITY and def.id not in FOLDED_WALLS:
			_measure_walls(track.geometry, def)
		track.queue_free()
		await frames()


func _measure(track: Track, def: TrackDefinition) -> void:
	var env := track.get_node(^"Generated/Environment") as TrackEnvironment
	var space := track.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	var lo := INF
	var hi := -INF
	var max_grade := 0.0
	var poke := 0
	var poke_worst := 0.0
	var miss := 0
	var samples := 0
	var reach := track.geometry.road_half_width + track.geometry.runoff_width - 0.3
	var o := 0.0
	var prev_y := 0.0
	while o < track.geometry.length:
		var t := track.geometry.transform_at_progress(o)
		lo = minf(lo, t.origin.y)
		hi = maxf(hi, t.origin.y)
		if o > 0.0:
			max_grade = maxf(max_grade, absf(t.origin.y - prev_y) / 5.0)
		prev_y = t.origin.y
		for lat: float in [-reach, -track.geometry.road_half_width * 0.5, 0.0, track.geometry.road_half_width * 0.5, reach]:
			var p := t.origin + t.basis.x * lat
			var g := env.ground_height(Vector2(p.x, p.z))
			if g > p.y + 0.0:
				poke += 1
				poke_worst = maxf(poke_worst, g - p.y)
			if absf(lat) <= track.geometry.road_half_width:
				ray.from = p + Vector3.UP * 3.0
				ray.to = p - Vector3.UP * 3.0
				var hit := space.intersect_ray(ray)
				samples += 1
				if hit.is_empty() or Surfaces.from_collider(hit.collider) != Surfaces.ASPHALT:
					miss += 1
					if miss <= 3:
						print("    未命中 progress %.0f lat %.1f → %s" % [o, lat, "無" if hit.is_empty() else String(hit.collider.name)])
		o += 5.0
	expect(poke == 0 and miss == 0 and samples > 0 and max_grade <= MAX_GRADE, "%-8s 高低差 %5.1f m  最大坡度 %4.1f%%  地形凸出 %d 點 (最多 %.2f m)  路面射線未命中 %d/%d" % [
		def.id, hi - lo, max_grade * 100.0, poke, poke_worst, miss, samples])


## 沿左右路邊走一圈，量每一小段的坡度。
func _measure_edges(geometry: TrackGeometry, def: TrackDefinition) -> void:
	var worst := 0.0
	var worst_at := 0.0
	var lateral := geometry.road_half_width - EDGE_INSET
	var n := int(geometry.length / EDGE_STEP)
	for side: float in [-1.0, 1.0]:
		for i in n:
			var from := geometry.length * i / n
			var a := geometry.frame_at(from)
			var b := geometry.frame_at(geometry.length * (i + 1) / n)
			var d: Vector3 = (b[0] + b[2] * side * lateral) - (a[0] + a[2] * side * lateral)
			var grade := absf(d.y) / maxf(Vector2(d.x, d.z).length(), 0.1)
			if grade > worst:
				worst = grade
				worst_at = from
	expect(worst <= MAX_EDGE_GRADE, "%-8s 路邊最大坡度 %.0f%%（進度 %.0f m）" % [def.id, worst * 100.0, worst_at])


## 沿左右護牆走一圈，每一小段都要往行駛方向前進。
func _measure_walls(geometry: TrackGeometry, def: TrackDefinition) -> void:
	var folded: Array[int] = []
	var n := int(geometry.length)
	for side: float in [-1.0, 1.0]:
		for i in n:
			var from := geometry.length * i / n
			var a := geometry.frame_at(from)
			var b := geometry.frame_at(from + EDGE_STEP)
			var d: Vector3 = (b[0] + b[2] * side * geometry.wall_offset) - (a[0] + a[2] * side * geometry.wall_offset)
			if d.dot(a[1]) <= 0.0:
				folded.append(int(from))
	expect(folded.is_empty(), "%-8s 護牆沒有往回折（折回的進度：%s）" % [def.id, folded])
