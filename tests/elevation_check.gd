extends Check
## 檢查每條賽道的高低起伏：有高度資料、地形不會凸出路面 / 緩衝區、路面可被射線打到、坡度合理。
## 用法：godot --headless res://tests/elevation_check.tscn [-- 賽道 id ...]
## 通過條件：elevation 不是空的、沒有地形凸出、射線全部命中、坡度不超過 MAX_GRADE。

## 真實賽道最陡約 18-20%（Spa 的 Raidillon、Monaco）；2026-12 量到最大 19.6%
const MAX_GRADE := 0.25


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
