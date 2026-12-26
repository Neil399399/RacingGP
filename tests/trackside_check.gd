extends Check
## 檢查每條賽道的周邊物件：沒有東西擺在路面 / 緩衝區上、地名廣告牌存在、看台與護牆有生成。
## 需要真的渲染器：--headless 的假渲染器不保存 MultiMesh 的位置，讀回來都是 0。
## 用法：xvfb-run godot --rendering-driver opengl3 --rendering-method gl_compatibility res://tests/trackside_check.tscn [-- 賽道檔名 ...]

const GRASS_HEIGHT_TOLERANCE := 0.35
const GRASS_EDGE_OVERLAP := 0.7
const GRASS_ROOT_TOLERANCE := 0.03
const GRASS_ROW_ON_SURFACE := 0.75


func _run() -> void:
	if not expect(DisplayServer.get_name() != "headless", "有真的渲染器（--headless 讀不到 MultiMesh 位置）"):
		return
	for def in tracks_to_check():
		var track: Track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
		track.definition = def
		var t0 := Time.get_ticks_msec()
		add_child(track)
		var ms := Time.get_ticks_msec() - t0
		await physics_frames(2)
		_look_around(track, def, ms)
		track.free()
		await frames()


## 立體交叉：平面上重疊、但在另一層路面的正上方或正下方，不算擋在路上。
func _on_other_level(track: Track, p: Vector3, paved: float) -> bool:
	for c in track.geometry.centerline_3d(2.0):
		if Vector2(c.x - p.x, c.z - p.z).length() < paved and absf(c.y - p.y) < 3.0:
			return false
	return true


func _look_around(track: Track, def: TrackDefinition, ms: int) -> void:
	var env := track.get_node(^"Generated/Environment") as TrackEnvironment
	var paved := track.geometry.road_half_width + track.geometry.runoff_width
	var problems: Array[String] = []
	var instances := 0
	var stands := 0
	for node in env.get_children():
		var n := String(node.name)
		if n.begins_with("Grandstand"):
			stands += 1
			var t := (node as Node3D).transform
			for x: float in [-20.0, 0.0, 20.0]:
				for z: float in [0.0, TracksideKit.STAND_DEPTH]:
					var p := t * Vector3(x, 0, z)
					if env.dist_to_track(Vector2(p.x, p.z)) < track.geometry.wall_offset:
						problems.append("%s 太靠近賽道" % n)
			# 地形不能從座位區冒出來
			for x: float in [-19.0, -10.0, 0.0, 10.0, 19.0]:
				for row in [2, 7, 13]:
					var p := t * Vector3(x, TracksideKit.STAND_BASE + row * TracksideKit.STAND_RISE, 0.6 + (row + 0.5) * TracksideKit.STAND_RUN)
					if env.ground_height(Vector2(p.x, p.z)) > p.y:
						problems.append("%s 被地形蓋住" % n)
		elif node is MultiMeshInstance3D:
			var mm := (node as MultiMeshInstance3D).multimesh
			instances += mm.instance_count
			for i in mm.instance_count:
				var t := mm.get_instance_transform(i)
				# 大樓是縮放過的單位方塊：檢查四個角；其他物件檢查底部中心
				var pts := [t.origin]
				if n.begins_with("Buildings"):
					pts = [t * Vector3(-0.5, 0, -0.5), t * Vector3(0.5, 0, -0.5), t * Vector3(-0.5, 0, 0.5), t * Vector3(0.5, 0, 0.5)]
				elif n.begins_with("LightHeads"):
					continue  # 燈頭本來就伸向賽道
				for p: Vector3 in pts:
					if env.dist_to_track(Vector2(p.x, p.z)) < paved and not _on_other_level(track, p, paved):
						problems.append("%s #%d 在路面 / 緩衝區上" % [n, i])
	var patches := _look_at_grass(env, paved, problems)
	_look_for_buried_or_floating_rows(track, env, problems)
	if (patches > 0) != (def.style == TrackDefinition.Style.PARK):
		problems.append("草皮 %d 塊，和賽道風格不符" % patches)
	if stands == 0:
		problems.append("沒有看台")
	if env.get_node_or_null(^"Walls") == null:
		problems.append("沒有護牆碰撞")
	if TracksideKit.AD_TEXTS.find(def.location.to_upper()) < 0:
		problems.append("AD_TEXTS 沒有地名 %s" % def.location)
	expect(problems.is_empty(), "%-28s 看台 %2d  物件 %5d  草皮 %5d  生成 %5d ms  問題 %d" % [def.display_name.left(28), stands, instances, patches, ms, problems.size()])
	for p in problems.slice(0, 5):
		print("    ", p)


func _look_at_grass(env: TrackEnvironment, paved: float, problems: Array[String]) -> int:
	var holder := env.get_node_or_null(^"Grass")
	if holder == null:
		return 0
	var patches := 0
	for chunk: MultiMeshInstance3D in holder.get_children():
		if chunk.visibility_range_begin > 0.0:
			continue
		var mm := chunk.multimesh
		patches += mm.instance_count
		for i in mm.instance_count:
			var p := mm.get_instance_transform(i).origin
			var flat := Vector2(p.x, p.z)
			if env.dist_to_track(flat, paved + 5.0) < paved - GRASS_EDGE_OVERLAP:
				problems.append("草皮長在路面 / 緩衝區上 %s" % p)
			var gap := p.y - env.terrain_surface_height(flat)
			var on_terrain := mm.get_instance_custom_data(i).r > env.geo.runoff_width + 1.0
			if gap < -GRASS_HEIGHT_TOLERANCE or (on_terrain and gap > GRASS_HEIGHT_TOLERANCE):
				problems.append("草皮離地面 %.2f m %s" % [gap, p])
	return patches


func _look_for_buried_or_floating_rows(track: Track, env: TrackEnvironment, problems: Array[String]) -> void:
	var holder := env.get_node_or_null(^"Grass")
	if holder == null:
		return
	var space := track.get_world_3d().direct_space_state
	var placed := {}
	var on_surface := {}
	for chunk: MultiMeshInstance3D in holder.get_children():
		if chunk.visibility_range_begin > 0.0:
			continue
		var mm := chunk.multimesh
		for i in mm.instance_count:
			var root := mm.get_instance_transform(i).origin
			var row := snappedf(mm.get_instance_custom_data(i).r, 0.01)
			placed[row] = placed.get(row, 0) + 1
			if absf(root.y - _visible_surface_height(space, root)) <= GRASS_ROOT_TOLERANCE:
				on_surface[row] = on_surface.get(row, 0) + 1
	for row: float in placed:
		var share: float = float(on_surface.get(row, 0)) / placed[row]
		if share < GRASS_ROW_ON_SURFACE:
			problems.append("離路邊 %.1f m 的那排草只有 %.0f%% 貼著地面" % [row, share * 100.0])


func _visible_surface_height(space: PhysicsDirectSpaceState3D, p: Vector3) -> float:
	var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 5.0)
	var hit := space.intersect_ray(ray)
	while not hit.is_empty() and not String(hit.collider.name) in ["Ground", "Runoff"]:
		ray.exclude += [hit.rid]
		hit = space.intersect_ray(ray)
	return -INF if hit.is_empty() else hit.position.y
