extends Node
## 3D 賽道沙盤檢查：
##   godot --headless res://tests/track_model_check.tscn
## 每條賽道都能產生模型、分段立牌不擋住賽道與其他文字、整條賽道取景在 focus 內，
## 並檢查選單與 Loading 畫面有接上（Loading 的填色比例 = 載入百分比）。

var _failed := 0


func _ready() -> void:
	var view := TrackModelView.new()
	view.size = Vector2(1300, 850)
	view.reveal = false
	add_child(view)
	await get_tree().process_frame
	for def in GameState.get_catalog().tracks:
		var t0 := Time.get_ticks_usec()
		view.set_track(def)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		_check(view._signs.size() == 3, "%s: three sector signs" % def.id)
		var overlaps := 0
		for a in view._taken.size():
			for b in a:
				overlaps += int(view._taken[a].intersects(view._taken[b]) and a >= view._taken.size() - 3)
		var hidden := 0
		for r in view._taken.slice(-3):
			for p in view._pts:
				hidden += int(r.has_point(view._to_view(p)))
		_check(overlaps == 0, "%s: signs do not overlap other text (%d), built in %.0f ms" % [def.id, overlaps, ms])
		_check(hidden < 24, "%s: signs hide under 5%% of the lap (%d of 480)" % [def.id, hidden])
		_check(_framed(view), "%s: whole circuit in frame" % def.id)
	view.queue_free()

	var menu: Control = load("res://scenes/menu/track_select.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._show(3)
	_check(menu.preview._def == menu._tracks[3], "track select shows the chosen circuit")
	menu.queue_free()

	var loading: CanvasLayer = load("res://scenes/loading.tscn").instantiate()
	loading.set_process(false)
	add_child(loading)
	loading.set_process(false)
	_check(loading.map.progress == 0.0, "loading starts with an empty circuit")
	loading._show_progress(37.0)
	_check(is_equal_approx(loading.map.progress, 0.37), "37% loaded = 37% of the lap filled")
	loading._show_progress(100.0)
	_check(loading.map.progress == 1.0, "100% loaded = whole lap filled")
	while ResourceLoader.load_threaded_get_status(loading.target_scene) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	loading.queue_free()
	await get_tree().process_frame
	print("TRACK MODEL CHECK: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	get_tree().quit(_failed)


func _framed(view: TrackModelView) -> bool:
	var area := Rect2(view.focus.position * view.size, view.focus.size * view.size).grow(12.0)
	for p in view._pts:
		if not area.has_point(view.camera.unproject_position(p) * view.size / Vector2(view.viewport.size)):
			return false
	return true


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failed += 1
