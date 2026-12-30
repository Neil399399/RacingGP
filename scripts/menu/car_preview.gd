class_name CarPreview
extends SubViewportContainer
## 賽前設定畫面的 3D 車模展示台：選中的車放在轉盤上自動旋轉。
##
## - 自己的 SubViewport + World3D（不會跟比賽場景共用燈光 / 環境）。
## - 模型用 ResourceLoader 背景載入，載好之前顯示「LOADING」；載過的車會留著，
##   切回來時立即顯示。
## - 車模的大小、位置、胎壁由 CarModel 處理（跟比賽車同一份規則），這裡只管旋轉和燈光。
##   輪子不切開：展示台上輪子不會動，切開要多花一秒多，會卡住選單。
## - 滑鼠左鍵拖曳可以手動轉車，放開幾秒後恢復自動旋轉。

## 展示台旋轉速度（度 / 秒）
@export var spin_speed_degrees := 24.0

## > 0：鏡頭拉近到這個寬度（公尺）剛好填滿，車子不受展示框高矮影響；0 = 固定視角
@export var fit_width := 0.0

const RESUME_DELAY := 2.5
## 測試用：0 = 現在的做法；> 0 = 等介面畫完這麼多幀才載入；-1 = 不載入
static var diag_delay := 0

var viewport: SubViewport
var turntable: Node3D
var camera: Camera3D
var status_label: Label

var _cache := {}          # model_path -> CarModel（已載入）
var _pending := {}        # model_path -> yaw_degrees，背景載入中
var _tyre: TyreCompound
var _current_path := ""
var _drag := false
var _idle_time := RESUME_DELAY


func _init() -> void:
	stretch = true
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_DRAG


func _ready() -> void:
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	_build_stage()

	status_label = UiStyle.label("", UiStyle.mono_wide(), 14, UiStyle.TEXT_FAINT)
	status_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	status_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(status_label)


func _build_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.74)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)

	# 主光（有陰影）+ 冷色補光 + 背光勾邊
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48, 35, 0)
	key.light_energy = 1.6
	key.shadow_enabled = true
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = 20.0
	viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -140, 0)
	fill.light_color = Color(0.7, 0.8, 1.0)
	fill.light_energy = 0.5
	viewport.add_child(fill)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 180, 0)
	rim.light_energy = 0.7
	viewport.add_child(rim)

	# 展示台：深色圓盤 + 主色外圈
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.3
	cyl.bottom_radius = 3.4
	cyl.height = 0.08
	cyl.radial_segments = 96
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_color = Color(0.09, 0.095, 0.11)
	disc_mat.roughness = 0.85
	cyl.material = disc_mat
	disc.mesh = cyl
	disc.position.y = -0.04
	viewport.add_child(disc)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 3.33
	torus.outer_radius = 3.4
	torus.rings = 96
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = UiStyle.ACCENT
	torus.material = ring_mat
	ring.mesh = torus
	ring.scale = Vector3(1, 0.3, 1)
	viewport.add_child(ring)

	turntable = Node3D.new()
	viewport.add_child(turntable)
	turntable.rotation_degrees.y = -35.0

	camera = Camera3D.new()
	camera.fov = 34.0
	camera.position = Vector3(0, 3.2, 10.0)
	viewport.add_child(camera)
	camera.look_at(Vector3(0, 0.5, 0))
	resized.connect(_fit_camera)
	_fit_camera()


func _fit_camera() -> void:
	if fit_width <= 0.0 or size.x < 1.0 or size.y < 1.0:
		return
	# 車頭朝鏡頭時最高，至少看得到 2.95 公尺，框很扁時車鼻和尾翼才不會被切掉
	var height := maxf(fit_width * size.y / size.x, 2.95)
	camera.fov = rad_to_deg(2.0 * atan(height * 0.5 / camera.position.length()))


## 顯示這台車。沒有外部模型時顯示提示文字。
func show_car(car: CarDefinition) -> void:
	var path := car.model_path if car else ""
	_current_path = path
	for p in _cache:
		(_cache[p] as CarModel).visible = p == path
	if path.is_empty() or not ResourceLoader.exists(path):
		status_label.text = I18n.t("NO 3D MODEL")
		return
	if _cache.has(path):
		status_label.text = ""
		return
	status_label.text = I18n.t("LOADING 3D MODEL…")
	if diag_delay < 0:
		return
	for i in diag_delay:
		await RenderingServer.frame_post_draw
	if not is_inside_tree() or path != _current_path:
		return
	if not _pending.has(path):
		_pending[path] = car.model_yaw_degrees
		if ResourceLoader.load_threaded_request(path) != OK:
			_pending.erase(path)
			_finish_load(path, car.model_yaw_degrees, load(path) as PackedScene)


## 展示台上的車換上這個配方的輪胎（之後載入的車也會套用）。
func show_tyre(compound: TyreCompound) -> void:
	_tyre = compound
	for path in _cache:
		(_cache[path] as CarModel).set_tyre(compound)


func _process(delta: float) -> void:
	for path in _pending.keys():
		var st := ResourceLoader.load_threaded_get_status(path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		var yaw: float = _pending[path]
		_pending.erase(path)
		var packed: PackedScene = ResourceLoader.load_threaded_get(path) as PackedScene if st == ResourceLoader.THREAD_LOAD_LOADED else null
		_finish_load(path, yaw, packed)

	_idle_time += delta
	if not _drag and _idle_time >= RESUME_DELAY:
		turntable.rotation.y = wrapf(turntable.rotation.y + deg_to_rad(spin_speed_degrees) * delta, -PI, PI)


func _finish_load(path: String, yaw: float, packed: PackedScene) -> void:
	var car := CarModel.new()
	car.name = path.get_base_dir().get_file()
	turntable.add_child(car)
	car.set_tyre(_tyre)
	if not car.build(packed, yaw, false):
		car.queue_free()
		push_warning("CarPreview: 無法載入 %s" % path)
		if path == _current_path:
			status_label.text = I18n.t("NO 3D MODEL")
		return
	car.visible = path == _current_path
	_cache[path] = car
	if path == _current_path:
		status_label.text = ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		_idle_time = 0.0
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		turntable.rotation.y += event.relative.x * 0.01
		_idle_time = 0.0
		accept_event()
