extends Node
## 檢查每條賽道的周邊物件：沒有東西擺在路面 / 緩衝區上、地名廣告牌存在、看台與護牆有生成。
## 需要真的渲染器：--headless 的假渲染器不保存 MultiMesh 的位置，讀回來都是 0。
## 用法：xvfb-run godot --rendering-driver opengl3 --rendering-method gl_compatibility res://tests/trackside_check.tscn [-- 賽道檔名 ...]
## 有問題時以結束碼 1 離開。

var _failed := false


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("trackside_check 不能用 --headless 執行（讀不到 MultiMesh 位置）")
		get_tree().quit(2)
		return
	var filter := OS.get_cmdline_user_args()
	var catalog: TrackCatalog = load("res://resources/tracks/track_catalog.tres")
	for def: TrackDefinition in catalog.tracks:
		if filter.is_empty() or def.resource_path.get_file().get_basename() in filter:
			var track: Track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
			track.definition = def
			var t0 := Time.get_ticks_msec()
			add_child(track)
			_check(track, def, Time.get_ticks_msec() - t0)
			track.free()
			await get_tree().process_frame
	print("trackside_check: %s" % ("FAILED" if _failed else "OK"))
	get_tree().quit(1 if _failed else 0)


## 立體交叉：平面上重疊、但在另一層路面的正上方或正下方，不算擋在路上。
func _on_other_level(track: Track, p: Vector3, paved: float) -> bool:
	for c in track.geometry.centerline_3d(2.0):
		if Vector2(c.x - p.x, c.z - p.z).length() < paved and absf(c.y - p.y) < 3.0:
			return false
	return true


func _check(track: Track, def: TrackDefinition, ms: int) -> void:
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
	if stands == 0:
		problems.append("沒有看台")
	if env.get_node_or_null(^"Walls") == null:
		problems.append("沒有護牆碰撞")
	if TracksideKit.AD_TEXTS.find(def.location.to_upper()) < 0:
		problems.append("AD_TEXTS 沒有地名 %s" % def.location)
	print("%-28s 看台 %2d  物件 %5d  生成 %5d ms  問題 %d" % [def.display_name.left(28), stands, instances, ms, problems.size()])
	for p in problems.slice(0, 5):
		print("    ", p)
	_failed = _failed or not problems.is_empty()
