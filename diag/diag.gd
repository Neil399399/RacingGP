extends Node
## 選車畫面破圖測試：反覆打開選車頁、換車，拍下畫面，跟「全部重畫後」的同一頁比對。
## 第一輪用 Vulkan（遊戲現在的設定），再自己開一個 D3D12 的行程跑同樣的內容。

const MODES := [["現在的做法", 0], ["介面畫完才載入車模", 4], ["不載入車模", -1]]
const DIR := "user://screen_test"
const CHILD_TIMEOUT := 240.0
var rounds := 6
var label: Label
var layer: CanvasLayer
var out := {}
var driver := ""
var shots := 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return # CI 只確認開得起來
	var args := OS.get_cmdline_user_args()
	var child := "child" in args
	if "quick" in args:
		rounds = 1
	DirAccess.make_dir_recursive_absolute(DIR)
	driver = RenderingServer.get_current_rendering_driver_name()
	if not child:
		for f in DirAccess.get_files_at(DIR):
			DirAccess.remove_absolute(DIR + "/" + f)
	layer = CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	label = Label.new()
	label.add_theme_font_size_override("font_size", 26)
	label.position = Vector2(40, 1000)
	layer.add_child(label)
	get_window().title = "RacingGP 畫面測試 (%s)" % driver
	GameState.selected_track = load("res://resources/tracks/it-1922.tres")
	await get_tree().create_timer(1.0).timeout
	for m in MODES:
		await _run_mode(m[0], m[1])
	_save()
	if child:
		get_tree().quit()
		return
	if not "nochild" in args:
		await _run_child()
	_show_table()
	if "quick" in args:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(DIR + "/table.png")
		get_tree().quit()


func _run_mode(title: String, delay: int) -> void:
	CarPreview.diag_delay = delay
	var res := {"checks": 0, "bad": 0, "still_bad": 0, "worst": 0.0}
	out[title] = res
	for r in rounds:
		label.text = "%s · %s · 第 %d / %d 次（請不要操作，約 3 分鐘）" % [driver, title, r + 1, rounds]
		# 跟玩家一樣從選賽道頁過來
		var ts: Node = (load("res://scenes/menu/track_select.tscn") as PackedScene).instantiate()
		add_child(ts)
		await _frames(12)
		ts.free()
		var cs: Control = (load("res://scenes/menu/car_select.tscn") as PackedScene).instantiate()
		add_child(cs)
		for step in 3:
			cs.car_list.select((r + step) % cs.car_list.item_count)
			cs._refresh()
			await _wait_model(cs, delay)
			await _check(cs, title, res)
		cs.free()
		await _frames(3)


func _wait_model(cs: Control, delay: int) -> void:
	await _frames(8 + maxi(delay, 0))
	var t0 := Time.get_ticks_msec()
	while delay >= 0 and cs.preview.status_label.text != "" and Time.get_ticks_msec() - t0 < 15000:
		await get_tree().process_frame
	await _frames(4)


func _check(cs: Control, title: String, res: Dictionary) -> void:
	# 自我檢查用：故意蓋一塊假的破圖，確認偵測得到
	var fake: ColorRect = null
	if "inject" in OS.get_cmdline_user_args():
		fake = ColorRect.new()
		fake.color = Color.WHITE
		fake.size = Vector2(400, 300)
		cs.add_child(fake)
	var before := await _grab()
	if fake:
		fake.free()
	_redraw(cs)
	await _frames(3)
	var after := await _grab()
	res.checks += 1
	var d := _diff(cs, before, after)
	res.worst = maxf(res.worst, d)
	var bad_after := not _margin_ok(after)
	if bad_after:
		res.still_bad += 1
	if d > 0.004 or bad_after or not _margin_ok(before):
		res.bad += 1
		if shots < 6:
			shots += 1
			before.save_png("%s/%s_%s_%d_before.png" % [DIR, driver, MODES.map(func(m): return m[0]).find(title), shots])
			after.save_png("%s/%s_%s_%d_after.png" % [DIR, driver, MODES.map(func(m): return m[0]).find(title), shots])


func _redraw(n: Node) -> void:
	if n is CanvasItem:
		n.queue_redraw()
	for c in n.get_children():
		_redraw(c)


func _grab() -> Image:
	label.visible = false
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	label.visible = true
	return img


## 車模展示框以外，前後兩張不一樣的像素比例
func _diff(cs: Control, a: Image, b: Image) -> float:
	var k := Vector2(a.get_size()) / get_viewport().get_visible_rect().size
	var skip := (cs.preview.get_parent() as Control).get_global_rect().grow(14)
	skip = Rect2(skip.position * k, skip.size * k)
	var n := 0
	var bad := 0
	for y in range(0, a.get_height(), 4):
		for x in range(0, a.get_width(), 4):
			if skip.has_point(Vector2(x, y)):
				continue
			n += 1
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.06:
				bad += 1
	return float(bad) / n


## 最左邊的留白一定是很暗的底色；整片變亮代表重畫也救不回來
func _margin_ok(a: Image) -> bool:
	for i in range(1, 10):
		var p := a.get_pixel(int(a.get_width() * 0.008), a.get_height() * i / 10)
		if p.r + p.g + p.b > 0.35:
			return false
	return true


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save() -> void:
	var f := FileAccess.open("%s/%s.json" % [DIR, driver], FileAccess.WRITE)
	f.store_string(JSON.stringify({"driver": driver, "gpu": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(), "driver_info": OS.get_video_adapter_driver_info(), "results": out}, "  "))


func _run_child() -> void:
	var other := "d3d12" if driver == "vulkan" else "vulkan"
	label.text = "接著用 %s 再測一次，會開一個新視窗…" % other
	var pid := OS.create_process(OS.get_executable_path(), ["--rendering-driver", other, "--", "child"])
	var t := 0.0
	while pid > 0 and OS.is_process_running(pid) and t < CHILD_TIMEOUT:
		await get_tree().create_timer(0.5).timeout
		t += 0.5
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)


func _show_table() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.06)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	layer.move_child(bg, 0)
	var txt := "測試完成，請把這個畫面截圖給 Claude\n\n顯示卡：%s\n驅動：%s\n\n" % [RenderingServer.get_video_adapter_name(), " ".join(OS.get_video_adapter_driver_info())]
	for d in ["vulkan", "d3d12"]:
		var path := "%s/%s.json" % [DIR, d]
		if not FileAccess.file_exists(path):
			txt += "%s：沒有結果（沒開起來或中途當掉）\n\n" % d
			continue
		var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		txt += "%s（%s）\n" % [d, j.api]
		for m in j.results:
			var r: Dictionary = j.results[m]
			txt += "    %s：%d 次檢查，%d 次破圖，重畫後仍破 %d 次（最大差異 %.1f%%）\n" % [m, r.checks, r.bad, r.still_bad, r.worst * 100.0]
		txt += "\n"
	txt += "破圖截圖存在：\n" + ProjectSettings.globalize_path(DIR)
	label.text = txt
	label.position = Vector2(80, 80)
	print(txt)
