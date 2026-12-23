extends Node
## 檢查每條賽道的高低起伏：地形不會凸出路面 / 緩衝區、路面可被射線打到、坡度合理。
## 用法：godot --headless res://tests/elevation_check.tscn [-- 賽道 id ...]
## 結束碼 0 = 通過：沒有地形凸出、射線全部命中、坡度不超過 MAX_GRADE。

## 真實賽道最陡約 18-20%（Spa 的 Raidillon、Monaco）；2026-12 量到最大 19.6%
const MAX_GRADE := 0.25

var _ids: Array[String] = []
var _failed := false


func _ready() -> void:
	var catalog: TrackCatalog = load("res://resources/tracks/track_catalog.tres")
	var filter := OS.get_cmdline_user_args()
	for t in catalog.tracks:
		var d := t as TrackDefinition
		if filter.is_empty() or d.id in filter or d.resource_path.get_file().get_basename() in filter:
			_ids.append(d.resource_path)
	if _ids.is_empty():
		push_error("找不到賽道：%s" % " ".join(filter))
		_failed = true
	_next.call_deferred()


func _next() -> void:
	if _ids.is_empty():
		print("RESULT: ", "FAIL" if _failed else "PASS")
		get_tree().quit(1 if _failed else 0)
		return
	var path: String = _ids.pop_front()
	var def: TrackDefinition = load(path)
	var track: Track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
	track.definition = def
	add_child(track)
	# 等 CSG 烘焙 + 物理同步
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(track, def)
	track.queue_free()
	await get_tree().process_frame
	_next()


func _check(track: Track, def: TrackDefinition) -> void:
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
	var bad := poke > 0 or miss > 0 or samples == 0 or max_grade > MAX_GRADE
	_failed = _failed or bad
	print("%s %-8s 高低差 %5.1f m  最大坡度 %4.1f%%  地形凸出 %d 點 (最多 %.2f m)  路面射線未命中 %d/%d" % [
		"✗" if bad else "✓", def.id, hi - lo, max_grade * 100.0, poke, poke_worst, miss, samples])
