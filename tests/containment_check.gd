extends Check
## 檢查車子不會穿牆、不會飛出地圖：每條賽道沿線每隔一段就用極速（343 km/h）把車往兩側各種角度射出去，
## 全油門頂著牆，逐物理步確認：
## - 車身中心沒有越過護牆（離開地圖）、沒有掉到地形下面、沒有從高架段掉下去
## - 車身四角穿進牆面的深度（畫面上看到的「穿牆」）
## 用法：godot --headless --fixed-fps 120 res://tests/containment_check.tscn [-- 賽道 id ...] [guard=off] [spacing=公尺]
## guard=off：關掉 TrackBoundsGuard，只測實體護牆本身擋不擋得住。

const SPEED := 343.0 / 3.6
const RUN_TIME := 5.0
const BATCH := 48
## 車身外框（一般車款模型約 2.0 × 5.6 m）
const HALF := Vector2(1.0, 2.8)
## 射出方向與賽道的夾角（度）
const ANGLES := [20.0, 90.0, 45.0, 70.0, 10.0]
## 車身四角可穿進牆面的深度上限（公尺）：只容許撞擊瞬間的一點點
const MAX_DEPTH := 0.6

signal _track_done

var _guard := true
var _spacing := 60.0
var _track: Track
var _env: TrackEnvironment
var _shots: Array[Dictionary] = []
var _live: Array[Dictionary] = []
var _time := 0.0
var _stats := {}


func _init() -> void:
	time_limit = 900.0  # 全部賽道一次跑完要好幾分鐘


func _ready() -> void:
	set_physics_process(false)
	super._ready()


func _run() -> void:
	var filter := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a == "guard=off":
			_guard = false
		elif a.begins_with("spacing="):
			_spacing = float(a.get_slice("=", 1))
		else:
			filter.append(a)
	for def in tracks_to_check(filter):
		await _crash_around(def)


func _crash_around(def: TrackDefinition) -> void:
	_track = (load("res://scenes/track/track.tscn") as PackedScene).instantiate()
	_track.definition = def
	add_child(_track)
	_env = _track.environment
	_stats = {"shots": 0, "escaped": 0, "fell": 0, "deep": 0, "depth": 0.0, "guard": 0, "flipped": 0, "where": []}
	_shots.clear()
	var o := 0.0
	var k := 0
	while o < _track.geometry.length:
		for side: float in [-1.0, 1.0]:
			_shots.append({"at": o, "side": side, "angle": ANGLES[k % ANGLES.size()]})
			k += 1
		o += _spacing
	await physics_frames(2)
	_fire()
	set_physics_process(true)
	await _track_done
	set_physics_process(false)
	_report()
	_track.queue_free()
	await physics_frames()


func _fire() -> void:
	_time = 0.0
	for s in _shots.slice(0, BATCH):
		var car: CarController = (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate()
		var model := car.get_node_or_null(^"ExternalModel")
		if model:
			car.remove_child(model)
			model.free()
		# 只撞場景，不互撞
		car.collision_layer = 0
		add_child(car)
		var t := _track.geometry.transform_at_progress(s.at, 0.0, 0.1)
		t.basis = t.basis.rotated(t.basis.y.normalized(), -deg_to_rad(s.angle) * s.side)
		car.teleport(t)
		car.linear_velocity = -t.basis.z * SPEED
		car.driver = HeldPedals.new(1.0)
		car.controls_enabled = true
		var guard := car.get_node(^"BoundsGuard") as BoundsGuard
		if _guard:
			guard.setup(_track)
			guard.contained.connect(func(_reset: bool): s.guard = true)
		s.merge({"car": car, "escaped": false, "fell": false, "depth": 0.0, "guard": false, "progress": s.at})
		_live.append(s)
	_shots = _shots.slice(BATCH)


func _physics_process(delta: float) -> void:
	_time += delta
	for s in _live:
		_watch(s)
	if _time < RUN_TIME:
		return
	for s in _live:
		_stats.shots += 1
		_stats.depth = maxf(_stats.depth, s.depth)
		_stats.escaped += int(s.escaped)
		_stats.fell += int(s.fell)
		_stats.deep += int(s.depth > MAX_DEPTH)
		_stats.guard += int(s.guard)
		_stats.flipped += int(s.car.global_basis.y.y < 0.3)
		if s.escaped or s.fell or s.depth > MAX_DEPTH:
			_stats.where.append("%d%s %d° %s%.2f" % [s.at, "L" if s.side < 0.0 else "R", s.angle, "逃 " if s.escaped else ("掉 " if s.fell else ""), s.depth])
		s.car.queue_free()
	_live.clear()
	if _shots.is_empty():
		_track_done.emit()
	else:
		_fire()


func _watch(s: Dictionary) -> void:
	var car: CarController = s.car
	var p := car.global_transform * BoundsGuard.BODY_CENTER
	var flat := Vector2(p.x, p.z)
	if not p.is_finite():
		s.escaped = true
		return
	s.progress = _track.geometry.progress_near(p, s.progress, 15.0)
	if _track.bounds.overshoot(flat, s.progress) > 0.3:
		s.escaped = true
		return
	if p.y < _env.ground_height(flat) - 0.5 and not BoundsGuard.has_ground_below(car, p):
		s.fell = true
	if _track.bounds.on_bridge(s.progress) and p.y < _track.geometry.transform_at_progress(s.progress).origin.y - 2.0:
		s.fell = true
	var b := car.global_basis
	if b.y.y < 0.8:
		return  # 翻車時四角的平面位置沒有意義
	for x: float in [-HALF.x, HALF.x]:
		for z: float in [-HALF.y, HALF.y]:
			var c := p + b * Vector3(x, 0.3, z)
			s.depth = maxf(s.depth, _track.bounds.overshoot(Vector2(c.x, c.z), s.progress))


func _report() -> void:
	var ok := expect(_stats.shots > 0 and _stats.escaped + _stats.fell + _stats.deep == 0, "%-8s 發射 %d  飛出 %d  掉落 %d  穿牆過深 %d（最深 %.2f m）  邊界保護介入 %d  翻車 %d" % [
		_track.def.id, _stats.shots, _stats.escaped, _stats.fell, _stats.deep, _stats.depth, _stats.guard, _stats.flipped])
	if not ok:
		print("    ", ", ".join(_stats.where.slice(0, 12)))
