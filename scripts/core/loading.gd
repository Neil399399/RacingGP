extends CanvasLayer
## 非同步載入 + 預熱：
## 1. ResourceLoader.load_threaded_request 在背景執行緒載入比賽場景（含子資源）
## 2. 載入完成後先把場景加入樹，但車輛凍結、Loading 畫面蓋在最上層
## 3. 把場景用到的所有材質貼到攝影機前的小 Quad 上、複製所有粒子並發射，
##    連續渲染數幀 → 著色器 / 管線在 Loading 期間編譯完成，進賽道第一幀不掉幀
## 4. 移除預熱物件、切換 current_scene、開始倒數

@export_file("*.tscn") var target_scene := "res://scenes/race.tscn"
## 預熱時連續渲染的幀數
@export var warmup_frames := 8

@onready var bar: ProgressBar = %ProgressBar
@onready var status: Label = %Status

enum Phase { LOADING, WARMUP, DONE, FAILED }
var _phase := Phase.LOADING
var _progress: Array = []
var _shown := 0.0


func _ready() -> void:
	var t := GameState.get_selected_track()
	%Title.text = t.display_name.to_upper() if t else "RACING GP"
	var err := ResourceLoader.load_threaded_request(target_scene, "", true)
	if err != OK:
		_fail("無法開始載入：%s" % error_string(err))


func _process(delta: float) -> void:
	if _phase != Phase.LOADING:
		return
	var st := ResourceLoader.load_threaded_get_status(target_scene, _progress)
	match st:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_set_progress(_progress[0] * 70.0, "載入賽道與賽車…")
		ResourceLoader.THREAD_LOAD_LOADED:
			_set_progress(70.0, "預熱著色器與粒子…")
			_phase = Phase.WARMUP
			_warmup_and_start()
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_fail("載入失敗：" + target_scene)


func _set_progress(value: float, text: String) -> void:
	_shown = maxf(_shown, value)
	bar.value = _shown
	status.text = text


func _fail(msg: String) -> void:
	_phase = Phase.FAILED
	status.text = msg
	push_error(msg)


func _warmup_and_start() -> void:
	var packed := ResourceLoader.load_threaded_get(target_scene) as PackedScene
	status.text = "生成賽道與周邊環境…"
	await get_tree().process_frame  # 先畫出文字，再做較重的生成
	await get_tree().process_frame
	var scene := packed.instantiate()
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
		_set_progress(70.0 + 30.0 * float(f + 1) / warmup_frames, "預熱著色器與粒子… (%d 材質, %d 粒子)" % [materials.size(), particles.size()])

	warm.queue_free()
	await get_tree().process_frame
	get_tree().current_scene = scene
	_phase = Phase.DONE
	if scene.has_method(&"begin"):
		scene.begin()
	queue_free()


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
	elif node is CSGShape3D and node.get(&"material"):
		materials[node.get(&"material")] = true
	if node is GPUParticles3D:
		particles.append(node)
	for c in node.get_children():
		_collect(c, materials, particles)
