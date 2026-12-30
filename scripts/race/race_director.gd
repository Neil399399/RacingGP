class_name RaceDirector
extends Node
## 比賽控制：產生 AI 對手、計算圈數 / 名次 / 時間差、判定完賽。
## 車子由 Race 決定何時凍結 / 放行；本節點只在起跑後計時。

signal lap_done(entry: RaceEntry)
signal entry_finished(entry: RaceEntry)
## 玩家開始最後一圈
signal final_lap
## 四輪都超出賽道，次數與罰時已經記在 entry
signal track_limits_exceeded(entry: RaceEntry)

## 虛構的車手名單
const NAMES: Array[String] = [
	"K. MORI", "L. VARGA", "T. HOLM", "R. OKAFOR", "J. BELLAMY", "N. SATO", "E. RINALDI", "M. KOVACS",
	"D. ASHBY", "C. LINDQVIST", "A. FERRAND", "P. NOVAK", "S. TANAKA", "O. BRANDT", "V. PETROV",
	"H. LARSEN", "G. MONTE", "B. WHITLOCK", "Y. CHEN", "F. DUARTE",
]
## 各難度：[過彎 / 煞車速度倍率, 直線油門上限]
const LEVELS := [[0.76, 0.80], [0.84, 0.90], [0.90, 0.97], [0.935, 1.0]]
## 同一難度裡車手之間的差距
const PACE_SPREAD := 0.018
## 窄的街道賽牆就在路邊，再快就常常撞牆
const NARROW_MAX_PACE := 0.915
## 名次多久重排一次（秒）
const SORT_INTERVAL := 0.1
## 完全停住這麼久就重置回賽道
const STUCK_TIME := 4.0
## 賽道界線：第幾次警告；之後每次加罰幾秒，完賽時加進總時間
const LIMITS_WARNING := 3
const LIMITS_PENALTY := 5.0
## 回到賽道這麼多秒後再出去，才算另一次（在草地上彈跳、沿著邊線滑行都只算一次）
const LIMITS_REJOIN := 1.0
## 連線比賽：比賽時間落後真實時間超過這麼多秒（畫面卡住過）就補上
const CLOCK_SLACK := 0.1

var track: Track
var settings: RaceSettings
var line: RaceLine
var entries: Array[RaceEntry] = []   ## 固定順序（發車格順序）
var order: Array[RaceEntry] = []     ## 依名次排序
var player: RaceEntry
## 指定發車格上的 AI 車要用的車款與輪胎（分割畫面用）；沒有指定的隨機
var lineup: Array[SplitPlayer] = []
var running := false
## 超車模式的判定
var overtake: OvertakeDetection
var time := 0.0
## 已有人跑完設定的圈數：其他車下一次過線就完賽
var leader_finished := false

var _sort_timer := 0.0
var _stuck := {}   # RaceEntry -> 秒
var _outside := {}   # RaceEntry -> 還要在賽道上待幾秒，這次出界才算結束
## 第一台完賽的車的平均速度（m/s），估計其他車何時完賽
var _winner_speed := 0.0
var _lap_length := 0.0
## 燈滅時的真實時間（毫秒）
var _started_at := 0


## 建立參賽名單並把所有車排上發車格。parent：AI 車要加到哪個節點底下。
## player_car 為 null 時全部都是 AI 車（分割畫面再把車交給拿著手把的人），共 settings.opponents 台。
func setup(p_track: Track, player_car: CarController, p_settings: RaceSettings, player_slot: int, parent: Node) -> void:
	track = p_track
	settings = p_settings
	line = RaceLine.new(track.geometry)
	overtake = OvertakeDetection.new(track.geometry, track.def.straight_zones)
	_lap_length = track.geometry.length
	var garage := GameState.get_garage()
	var rivals: Array[Dictionary]
	if settings.is_online():
		rivals = _online_rivals()
	elif settings.career:
		rivals = settings.career.rivals_on_grid()
	else:
		rivals = _random_rivals(garage)
	var ai_index := 0
	for slot in settings.opponents + (1 if player_car else 0):
		var e := RaceEntry.new()
		if player_car and slot == player_slot:
			e.is_player = true
			e.car = player_car
			e.car_def = GameState.get_selected_car()
			e.tyre = GameState.get_selected_tyre()
			player = e
			if settings.career:
				e.career_driver = Career.PLAYER
		else:
			var rival: Dictionary = rivals[ai_index]
			e.driver_name = rival.name
			e.car_def = rival.car
			e.career_driver = rival.get("index", -1)
			e.peer = rival.get("peer", 0)
			e.tyre = rival.tyre if e.peer else _pick_tyre(garage.tyres)
			e.car = _spawn(e, parent)
		entries.append(e)
		var grid := track.grid_slot(slot)
		e.car.set_car_contact(settings.contact)
		e.car.damage.enabled = settings.damage
		e.car.teleport(track.geometry.transform_at_progress(grid.x, grid.y, 0.05))
		_locate(e)
		e.distance = e.line_count * track.geometry.length + e.progress
		if e.peer:
			e.car.make_remote()
			ai_index += 1
		elif not e.is_player:
			_give_ai(e, rivals[ai_index].skill)
			e.ai.hold_grid_lane()
			ai_index += 1
	var origin: float = entries[-1].distance - 5.0
	for e in entries:
		e.reset_marks(origin)
	order = entries.duplicate()
	_update_positions()


## 一般比賽的對手：名字、車與實力都隨機，實力由強到弱排，發車格大致照實力。
func _random_rivals(garage: GarageCatalog) -> Array[Dictionary]:
	var names := NAMES.duplicate()
	names.shuffle()
	var cars := garage.cars.duplicate()
	cars.shuffle()
	var paces: Array[float] = []
	for i in settings.opponents:
		paces.append(randf_range(-1.0, 1.0))
	paces.sort()
	paces.reverse()
	var out: Array[Dictionary] = []
	for i in settings.opponents:
		out.append({"name": names[i % names.size()], "car": cars[i % cars.size()], "skill": paces[i]})
	return out


## 連線比賽的對手：其他玩家和他們選的車。
func _online_rivals() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in settings.online:
		if p != Online.me:
			out.append({"name": p.display_name(), "car": p.car, "tyre": p.tyre, "peer": p.id})
	return out


## 依比賽里程挑輪胎：短程不用硬胎，長程（沒有進站）不用軟胎。
func _pick_tyre(tyres: Array[TyreCompound]) -> TyreCompound:
	var km := settings.laps * track.geometry.length / 1000.0
	var ok := tyres.filter(func(t: TyreCompound) -> bool:
		if settings.laps <= 0:
			return t.id != "soft"
		return t.id != "hard" if km < 20.0 else (t.id != "soft" if km < 28.0 else t.id == "hard"))
	return (ok if not ok.is_empty() else tyres).pick_random()


func _spawn(e: RaceEntry, parent: Node) -> CarController:
	if entries.size() < lineup.size():
		e.car_def = lineup[entries.size()].car
		e.tyre = lineup[entries.size()].tyre
	var car := (load("res://scenes/car/f1_car.tscn") as PackedScene).instantiate() as CarController
	car.name = "Rival%d" % entries.size()
	# 對手車不需要玩家那套多層引擎聲與方塊車身
	car.get_node(^"EngineAudio").free()
	var loader := car.get_node(^"ExternalModel") as CarModelLoader
	var rival := load(e.car_def.rival_path) as RivalModel if ResourceLoader.exists(e.car_def.rival_path) else null
	if rival:
		car.get_node(^"Body").free()
	car.freeze = true
	parent.add_child(car)
	car.process_mode = Node.PROCESS_MODE_PAUSABLE
	car.apply_setup(e.car_def.setup)
	car.controls_enabled = false
	if rival:
		loader.load_rival(rival, e.tyre)
	else:
		car.set_livery(e.car_def.livery)
		loader.load_model(e.car_def.model_path, e.car_def.model_yaw_degrees)
		loader.set_tyre(e.tyre)
	car.ambient_temp_c = Race.track_temperature(track.def)
	car.set_tyre(e.tyre)
	var audio := RivalAudio.new()
	audio.name = "RivalAudio"
	audio.voice = e.car_def.engine_voice
	car.add_child(audio)
	# 防穿牆元件（車輛場景有掛才啟用）
	var guard := car.get_node_or_null(^"BoundsGuard")
	if guard:
		guard.call(&"setup", track)
		car.aero.setup(track)
	return car


## 把一台車交給 AI 開。skill：-1（同難度裡最慢）~ 1（最快）。
func _give_ai(e: RaceEntry, skill: float) -> void:
	var ai := AiDriver.new()
	var lv: Array = LEVELS[settings.level]
	ai.pace = lv[0] + skill * PACE_SPREAD
	if line.limit < AiDriver.NARROW_LIMIT:
		ai.pace = minf(ai.pace, NARROW_MAX_PACE)
	ai.power = lv[1]
	ai.reaction = randf_range(0.15, 0.4)
	e.ai = ai
	ai.setup(e, self)
	e.car.driver = ai


## AI 與名單互相參照（RefCounted），離場時要拆開才會釋放。
func _exit_tree() -> void:
	for e in entries:
		e.ai = null
		if is_instance_valid(e.car):
			e.car.driver = Driver.new()
	entries.clear()
	order.clear()
	_stuck.clear()
	_outside.clear()


## 起跑燈亮起前：解除凍結，煞住等燈滅。
func arm() -> void:
	for e in entries:
		if e.peer:
			continue  # 位置由 RemoteCar 決定，不跑物理
		e.car.freeze = false
		e.car.launch_hold = true
		e.car.controls_enabled = true


## 燈滅。
func start() -> void:
	running = true
	time = 0.0
	_started_at = Time.get_ticks_msec()
	for e in entries:
		e.car.launch_hold = false


## 兩台車會不會互相碰撞（AI 需不需要閃）。關掉碰撞時 AI 仍然會閃其他 AI，不會疊在一起。
func solid(a: RaceEntry, b: RaceEntry) -> bool:
	return settings.contact or not (a.is_player or b.is_player)


func _physics_process(delta: float) -> void:
	if entries.is_empty():
		return
	if running:
		time += delta
		if settings.is_online():
			_keep_real_time()
	for e in entries:
		var last := e.distance
		_locate(e)
		e.distance = e.line_count * track.geometry.length + e.progress
		if running:
			overtake.update(e, last, time)
			e.record_marks(time)
			if e.peer:
				continue  # 圈數和罰時由開那台車的電腦判定，見 apply_report
			_check_track_limits(e, delta)
			_check_lap(e)
			if e.ai:
				_check_stuck(e, delta)
	_sort_timer -= delta
	if _sort_timer <= 0.0:
		_sort_timer = SORT_INTERVAL
		_update_positions()


## 電腦卡住時物理會少跑幾步，比賽時間就變慢。連線比賽大家要用同一個時間，所以補上：
## 自己的車在原地等於少開了一段，成績也會算進去。
func _keep_real_time() -> void:
	var real := (Time.get_ticks_msec() - _started_at) / 1000.0
	if real - time > CLOCK_SLACK:
		time = real


## 更新在賽道上的位置，並計算通過起終點線的次數（倒車過線會減回去）。
func _locate(e: RaceEntry) -> void:
	var last := e.progress
	var at := line.locate(e.car.global_position, last)
	e.progress = at.x
	e.lateral = at.y
	e.speed = e.car.forward_speed
	if last < 0.0:
		return
	var L := track.geometry.length
	if last > L * 0.75 and at.x < L * 0.25:
		e.line_count += 1
	elif last < L * 0.25 and at.x > L * 0.75:
		e.line_count -= 1


## 有對手、有終點的比賽才計算出界次數與罰時；練習和計時只作廢單圈（LapTimer）。
func has_penalties() -> bool:
	return entries.size() > 1 and settings.laps > 0


func _check_track_limits(e: RaceEntry, delta: float) -> void:
	if e.finished or not has_penalties():
		return
	if e.car.wheels_off_track < 4:
		# 只要還有兩輪以上在外面就不算回來
		if _outside.has(e) and e.car.wheels_off_track < 2:
			_outside[e] -= delta
			if _outside[e] <= 0.0:
				_outside.erase(e)
		return
	var again := _outside.has(e)
	_outside[e] = LIMITS_REJOIN
	if again:
		return
	e.track_limits += 1
	e.track_limits_at = time
	if e.track_limits > LIMITS_WARNING:
		e.penalty += LIMITS_PENALTY
	track_limits_exceeded.emit(e)


func _check_lap(e: RaceEntry) -> void:
	if e.finished or e.line_count <= e.laps_done:
		return
	# 換算成剛好壓線的時間，才分得出千分之一秒
	var crossed := time - e.progress / maxf(e.speed, 5.0)
	e.laps_done = e.line_count
	e.last_lap = crossed - e.lap_start
	e.best_lap = minf(e.best_lap, e.last_lap)
	e.lap_start = crossed
	lap_done.emit(e)
	if settings.laps <= 0:
		return
	if e.laps_done >= settings.laps or leader_finished:
		e.finished = true
		e.finish_time = crossed
		_on_finished(e)
	elif e.is_player and e.laps_done == settings.laps - 1:
		final_lap.emit()


func _on_finished(e: RaceEntry) -> void:
	e.car.overtake.revoke()
	if not leader_finished:
		_winner_speed = settings.laps * _lap_length / maxf(e.finish_time, 1.0)
	leader_finished = true
	_update_positions()
	if e.ai:
		e.ai.pace *= 0.85
		e.ai.power = minf(e.ai.power, 0.7)
	entry_finished.emit(e)


## 連線比賽：別台電腦送來那位玩家的成績。
func apply_report(e: RaceEntry, report: Array) -> void:
	if e.peer == 0 or e.finished or e.retired or not e.read_report(report):
		return
	if e.finished:
		_on_finished(e)
	else:
		_update_positions()


## 連線比賽：這位玩家離開了。已經完賽的成績留著。
func retire(e: RaceEntry) -> void:
	e.retired = not e.finished
	_update_positions()


## 名次：比賽中依里程，中途離開的排最後。領先者完賽後，每台車下一次過線就完賽，
## 所以先比最後會跑完幾圈，圈數相同時比含罰時的總時間；還沒過線的先用估計的。
func _update_positions() -> void:
	order.sort_custom(func(a: RaceEntry, b: RaceEntry) -> bool:
		if a.retired != b.retired:
			return b.retired
		if not leader_finished:
			return a.distance > b.distance
		var laps_a := a.laps_done + (0 if a.finished else 1)
		var laps_b := b.laps_done + (0 if b.finished else 1)
		if laps_a != laps_b:
			return laps_a > laps_b
		return _expected_time(a) < _expected_time(b))
	for i in order.size():
		order[i].position = i + 1


## 含罰時的總時間；還沒完賽的車假設用冠軍的平均速度開到線上。
func _expected_time(e: RaceEntry) -> float:
	if e.finished:
		return e.total_time()
	var left := (e.laps_done + 1) * _lap_length - e.distance
	return time + left / _winner_speed + e.penalty


## 玩家完賽後由 AI 接手繞場，才不會停在路中間。
func take_over_player() -> void:
	if player.ai:
		return
	player.car.auto_gearbox = true
	player.car.aero.auto = true
	_give_ai(player, 0.0)
	player.ai.pace = 0.8
	player.ai.power = 0.7


## AI 停住（撞牆、打轉、翻車）太久就放回賽道。
func _check_stuck(e: RaceEntry, delta: float) -> void:
	var flipped := e.car.global_basis.y.y < 0.3
	if absf(e.speed) > 4.0 and not flipped:
		_stuck[e] = 0.0
		return
	_stuck[e] = _stuck.get(e, 0.0) + delta
	if _stuck[e] > STUCK_TIME and rescue(e, false):
		_stuck[e] = 0.0


## 把車放回賽道上最近的空位。附近都有車時：force = 往後找空位，否則回傳 false 稍後再試。
func rescue(e: RaceEntry, force := true) -> bool:
	for back: float in [0.0, 9.0, 18.0, 27.0, 36.0, 50.0, 70.0]:
		for lat: float in [0.0, -line.limit * 0.6, line.limit * 0.6]:
			var p := e.progress - back
			if _is_clear(e, p, lat, force):
				e.car.teleport(track.geometry.transform_at_progress(p, lat, 0.4))
				return true
		if not force:
			return false
	e.car.teleport(track.geometry.transform_at_progress(e.progress, 0.0, 0.4))
	return true


func _is_clear(e: RaceEntry, p: float, lat: float, force: bool) -> bool:
	for o in entries:
		if o == e or o.retired:
			continue
		var g := line.gap(p, o.progress)   # > 0：對方在後面
		if absf(g) < 8.0 and absf(o.lateral - lat) < 3.0:
			return false
		# 後面有車高速接近時等它過去（玩家按重置不等）
		if not force and g > 0.0 and g < o.speed * 1.5:
			return false
	return true
