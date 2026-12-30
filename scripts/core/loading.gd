extends CanvasLayer
## 非同步載入 + 預熱：
## 1. ResourceLoader.load_threaded_request 在背景執行緒載入比賽場景（含子資源）
## 2. 載入完成後先把場景加入樹，但車輛凍結、Loading 畫面蓋在最上層
## 3. 把場景用到的所有材質貼到攝影機前的小 Quad 上、複製所有粒子並發射，
##    連續渲染數幀 → 著色器 / 管線在 Loading 期間編譯完成，進賽道第一幀不掉幀
## 4. 顯示「按任意鍵進入賽道」，按下後移除預熱物件、切換 current_scene、開始起跑燈

@export_file("*.tscn") var target_scene := "res://scenes/race.tscn"
## 預熱時連續渲染的幀數
@export var warmup_frames := 8
## 顯示的百分比追上實際進度的最快速度（%/秒），讓賽道是一路填過去而不是跳一大段
@export var fill_speed := 120.0

var status: Label
var pct_label: Label
var pct_right: Label
var bar: Control
var dots: Control
var enter_box: Control
var footer: Label
var map: TrackModelView
var def: TrackDefinition
var _scene: Node

enum Phase { LOADING, WARMUP, READY, DONE, FAILED }
var _phase := Phase.LOADING
var _progress: Array = []
## 實際進度與畫面上顯示的進度（0~100）；百分比、賽道填色、進度條都跟著 _shown
var _target := 0.0
var _shown := 0.0


func _ready() -> void:
	MenuMusic.play()
	def = GameState.get_selected_track()
	if GameState.split_screen:
		target_scene = SplitRace.SCENE
	_build_ui()
	var err := ResourceLoader.load_threaded_request(target_scene, "", true)
	if err != OK:
		_fail(I18n.f("Could not start loading: %s", error_string(err)))


func _process(delta: float) -> void:
	if _phase != Phase.FAILED and _shown < _target:
		# 建構場景會卡住一幀，delta 設上限才不會因此跳一大段
		_show_progress(move_toward(_shown, _target, fill_speed * minf(delta, 1.0 / 30.0)))
	if _phase != Phase.LOADING:
		return
	var st := ResourceLoader.load_threaded_get_status(target_scene, _progress)
	match st:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_set_progress(_progress[0] * 70.0, I18n.t("Loading circuit"))
		ResourceLoader.THREAD_LOAD_LOADED:
			_set_progress(70.0, I18n.t("Warming up shaders"))
			_phase = Phase.WARMUP
			_warmup_and_start()
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_fail(I18n.f("Loading failed: %s", target_scene))


func _set_progress(value: float, text: String) -> void:
	_target = maxf(_target, value)
	status.text = text


func _show_progress(value: float) -> void:
	_shown = value
	map.progress = _shown / 100.0
	pct_label.text = "%d%%" % int(_shown)
	pct_right.text = "%d%%" % int(_shown)
	bar.queue_redraw()
	dots.queue_redraw()


func _fail(msg: String) -> void:
	_phase = Phase.FAILED
	status.text = msg
	push_error(msg)


func _warmup_and_start() -> void:
	var packed := ResourceLoader.load_threaded_get(target_scene) as PackedScene
	status.text = I18n.t("Building circuit & surroundings")
	await get_tree().process_frame  # 先畫出文字，再做較重的生成
	await get_tree().process_frame
	var scene := packed.instantiate()
	_scene = scene
	get_tree().root.add_child(scene)
	# 讓 _ready 與延遲呼叫（例如 CSG 烘焙）跑完
	await get_tree().process_frame
	await get_tree().process_frame

	var cam := get_viewport().get_camera_3d()
	var warm := Node3D.new()
	warm.name = "Warmup"
	if cam:
		cam.add_child(warm)
	else:
		scene.add_child(warm)
	warm.position = Vector3(0, 0, -3.0)

	var materials := {}
	var particles: Array[GPUParticles3D] = []
	_collect(scene, materials, particles)

	# 材質：每個材質一個小 Quad，排成格狀放在攝影機前方
	var quad := QuadMesh.new()
	quad.size = Vector2(0.1, 0.1)
	var i := 0
	for mat in materials:
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = mat
		mi.position = Vector3((i % 10) * 0.12 - 0.6, (i / 10) * 0.12 - 0.3, 0.0)
		warm.add_child(mi)
		i += 1
	# 粒子：複製一份放到攝影機前並發射（編譯 process 與 draw 兩種著色器）
	for p in particles:
		var dup := p.duplicate() as GPUParticles3D
		dup.transform = Transform3D.IDENTITY
		dup.position = Vector3(0, 0, -1.0)
		dup.emitting = true
		warm.add_child(dup)
		dup.restart()

	for f in warmup_frames:
		# 每個 process_frame 之後引擎都會繪製一幀；不用 frame_post_draw，
		# 因為在 headless / 視窗最小化時它可能不會觸發
		await get_tree().process_frame
		_set_progress(70.0 + 30.0 * float(f + 1) / warmup_frames, I18n.f("Warming up shaders · %d materials · %d particle systems", [materials.size(), particles.size()]))

	warm.queue_free()
	_target = 100.0
	while _shown < 100.0:  # 等賽道整圈填滿才算完成
		await get_tree().process_frame
	_phase = Phase.READY
	if GameState.race_settings.is_online() and not GameState.split_screen:
		status.text = I18n.t("Waiting for the other players")
		Online.start_lights.connect(_enter, CONNECT_ONE_SHOT)
		Online.finished_loading()
		return
	status.text = I18n.t("Ready")
	enter_box.visible = true


func _input(event: InputEvent) -> void:
	if _phase != Phase.READY or not enter_box.visible:
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventJoypadButton and event.pressed) \
		or (event is InputEventMouseButton and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()
	_enter()


func _enter() -> void:
	_phase = Phase.DONE
	get_tree().current_scene = _scene
	if _scene.has_method(&"begin"):
		_scene.begin()
	queue_free()


## 連線比賽可能在載入途中就取消；賽道還沒交出去，要自己收掉。
func _exit_tree() -> void:
	if _phase != Phase.DONE and is_instance_valid(_scene):
		_scene.queue_free()


# ---------------------------------------------------------------- 介面

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = UiStyle.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# 3D 賽道鋪滿背景，賽道本體取景在右半邊；填色跟著載入百分比走
	map = TrackModelView.new()
	map.interactive = false
	map.reveal = false
	map.progress = 0.0
	map.focus = Rect2(0.44, 0.1, 0.52, 0.74)
	map.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(map)
	if def:
		map.set_track(def)
	# 左側壓暗，讓文字清楚
	var grad := Gradient.new()
	grad.set_color(0, Color(UiStyle.BG, 0.92))
	grad.set_color(1, Color(UiStyle.BG, 0.0))
	var shade_tex := GradientTexture2D.new()
	shade_tex.gradient = grad
	var shade := TextureRect.new()
	shade.texture = shade_tex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.anchor_right = 0.55
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(shade)

	var col := VBoxContainer.new()
	col.position = Vector2(144, 150)
	col.custom_minimum_size = Vector2(620, 0)
	col.add_theme_constant_override(&"separation", 18)
	bg.add_child(col)

	var brand := HBoxContainer.new()
	brand.add_theme_constant_override(&"separation", 0)
	brand.add_child(UiStyle.label("RACING", UiStyle.display(), 64, UiStyle.TEXT))
	brand.add_child(UiStyle.label("GP", UiStyle.display(), 64, UiStyle.ACCENT))
	col.add_child(brand)
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override(&"separation", 6)
	for c in [UiStyle.ACCENT, UiStyle.INFO, UiStyle.RED]:
		var dash := ColorRect.new()
		dash.color = c
		dash.custom_minimum_size = Vector2(16, 4)
		dash.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sub.add_child(dash)
	sub.add_child(UiStyle.label(I18n.t("  DESKTOP FORMULA RACING PROTOTYPE"), UiStyle.mono_wide(), 13, UiStyle.TEXT_DIM))
	col.add_child(sub)

	pct_label = UiStyle.label("0%", UiStyle.display(), 180, UiStyle.TEXT)
	col.add_child(pct_label)

	dots = Control.new()
	dots.custom_minimum_size = Vector2(230, 84)
	dots.draw.connect(_draw_dots)
	col.add_child(dots)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 40)
	col.add_child(spacer)
	var row := HBoxContainer.new()
	status = UiStyle.label(I18n.t("Loading"), UiStyle.body(), 18)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(status)
	pct_right = UiStyle.label("0%", UiStyle.mono(), 14)
	row.add_child(pct_right)
	col.add_child(row)
	bar = Control.new()
	bar.custom_minimum_size = Vector2(620, 8)
	bar.draw.connect(func():
		UiStyle.draw_round_rect(bar, Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.08), 4)
		UiStyle.draw_round_rect(bar, Rect2(Vector2.ZERO, Vector2(bar.size.x * _shown / 100.0, bar.size.y)), UiStyle.ACCENT, 4))
	col.add_child(bar)

	enter_box = VBoxContainer.new()
	enter_box.visible = false
	enter_box.add_child(UiStyle.label(I18n.t("PRESS ANY KEY TO ENTER THE TRACK"), UiStyle.display(), 40, UiStyle.ACCENT))
	enter_box.add_child(UiStyle.label(I18n.t("Any key, mouse click or gamepad button"), UiStyle.body(), 16, UiStyle.TEXT_DIM))
	col.add_child(enter_box)

	var line := ColorRect.new()
	line.color = UiStyle.LINE
	line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	line.offset_left = 144
	line.offset_right = -144
	line.offset_top = -96
	line.offset_bottom = -95
	bg.add_child(line)
	footer = UiStyle.label("", UiStyle.body(), 16, UiStyle.TEXT_DIM)
	footer.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	footer.offset_left = 144
	footer.offset_top = -78
	footer.offset_bottom = -50
	footer.offset_right = 1200
	bg.add_child(footer)
	if def:
		footer.text = I18n.f("%s, %.2f km, %d turns", [I18n.t(def.display_name), map.geometry.length / 1000.0, map.geometry.corners.size()])


## 2 x 5 的進度燈（依載入進度亮起）。
func _draw_dots() -> void:
	UiStyle.draw_round_rect(dots, Rect2(Vector2.ZERO, dots.size), Color(1, 1, 1, 0.05), 42, UiStyle.LINE)
	var lit := int(_shown / 10.0)
	for i in 10:
		var col := i % 5
		var row := i / 5
		var on := col * 2 + row < lit
		var c := Vector2(32 + col * 42, 28 + row * 28)
		if on:
			dots.draw_circle(c, 13, Color(UiStyle.ACCENT, 0.18))
		dots.draw_circle(c, 10, UiStyle.ACCENT if on else Color(1, 1, 1, 0.08))


func _collect(node: Node, materials: Dictionary, particles: Array[GPUParticles3D]) -> void:
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if gi.material_override:
			materials[gi.material_override] = true
		if gi.material_overlay:
			materials[gi.material_overlay] = true
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in mi.mesh.get_surface_count():
				var m := mi.get_active_material(s)
				if m:
					materials[m] = true
	elif node is MultiMeshInstance3D:
		var mm := (node as MultiMeshInstance3D).multimesh
		if mm and mm.mesh:
			for s in mm.mesh.get_surface_count():
				var m := mm.mesh.surface_get_material(s)
				if m:
					materials[m] = true
	elif node is CSGShape3D and node.get(&"material"):
		materials[node.get(&"material")] = true
	if node is GPUParticles3D:
		particles.append(node)
	for c in node.get_children():
		_collect(c, materials, particles)
