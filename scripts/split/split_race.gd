class_name SplitRace
extends Node3D
## 分割畫面試驗版：四台車、2 到 4 個畫面、一人一支手把。
## 目的是在 iPad 上看四個畫面跑不跑得動，所以畫質可以在比賽中直接切換，並顯示幀率。
## 誰坐哪一格、開什麼車由玩家入座頁（SplitSeats）決定，放在 GameState.split_players。
## 車子、名次與 AI 都沿用 RaceDirector；沒有人開的車由 AI 開，不接手把也能測效能。

const SCENE := "res://scenes/split_race.tscn"
const MAIN_MENU_SCENE := "res://scenes/menu/main_menu.tscn"
const CARS := 4
## 最後一位玩家完賽後幾秒顯示成績表
const RESULTS_DELAY := 2.5
const BAR_HEIGHT := 60.0
const GAP := 4.0

const SCALES: Array[float] = [1.0, 0.75, 0.6, 0.5]
const MSAA := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X]
const MSAA_NAMES: Array[String] = ["OFF", "2X", "4X"]
const DISTANCES: Array[float] = [2500.0, 1000.0, 500.0]

@onready var track: Track = $Track

var director: RaceDirector
var seats: Array[SplitSeat] = []
var screens := CARS
var scale_index := 1
var msaa_index := 1
var shadows := true
var distance_index := 0
var started := false
var results := SplitResults.new()

## 開賽時接著、但沒有入座的手把；不會搶別人斷線的位置，重新連線才算加入
var _idle_pads := []

var _ui := CanvasLayer.new()
var _grid := Control.new()
var _stats := UiStyle.label("", UiStyle.mono(), 18)
var _center := UiStyle.label("", UiStyle.display(), 96)
var _buttons := {}
var _frame_times := PackedFloat32Array()
var _stats_time := 0.0
var _done_time := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # 暫停時按鈕與暫停鍵仍可用
	track.process_mode = Node.PROCESS_MODE_PAUSABLE
	# 主畫面只畫介面，3D 全部由四個 SubViewport 畫
	get_tree().root.disable_3d = true
	var env := $WorldEnvironment as WorldEnvironment
	var sun := $Sun as DirectionalLight3D
	RaceLighting.apply(track.def, env, sun)
	RaceLighting.set_floodlights(track.def, get_tree(), env.environment, sun, false)
	GrassVerge.show_blades(get_tree(), false)
	track.environment.smooth_leaf_edges(false)
	if track.speed_line:
		track.speed_line.visible = false  # 只能依一台車的車速變色
	_setup_cars()
	_build_ui()
	_seat_players()
	_assign_pads()
	_apply_options()
	InputSetup.joypads_changed.connect(_assign_pads)
	I18n.changed.connect(func(_l): _update_buttons())
	if get_tree().current_scene == self:
		begin.call_deferred()


func _exit_tree() -> void:
	get_tree().root.disable_3d = false


func _setup_cars() -> void:
	var settings := RaceSettings.new()
	settings.opponents = CARS
	settings.laps = GameState.split_laps
	director = RaceDirector.new()
	director.name = "RaceDirector"
	director.process_mode = Node.PROCESS_MODE_PAUSABLE
	director.lineup = _lineup()
	add_child(director)
	director.setup(track, null, settings, -1, self)
	director.entry_finished.connect(_on_entry_finished)
	for e in director.entries:
		(e.car.get_node(^"RivalAudio") as RivalAudio).always = true


## 起跑：和單人比賽一樣亮五盞燈，用數字代替。
func begin() -> void:
	if started:
		return
	started = true
	director.arm()
	for n in [3, 2, 1]:
		_center.text = str(n)
		await get_tree().create_timer(1.0, false).timeout
	_center.text = I18n.t("GO!")
	director.start()
	await get_tree().create_timer(0.8, false).timeout
	_center.text = ""


## 每格的車：入座的人用自己選的，空位給 AI 開還沒有人選的車。
func _lineup() -> Array[SplitPlayer]:
	var out: Array[SplitPlayer] = []
	var players := GameState.split_players
	if players.is_empty():
		return out
	var garage := GameState.get_garage()
	var spare := garage.cars.filter(func(c: CarDefinition) -> bool:
		return not players.any(func(p: SplitPlayer) -> bool: return p != null and p.car == c))
	for p in players:
		if p == null:
			p = SplitPlayer.new()
			p.car = spare.pop_front() if not spare.is_empty() else garage.cars.pick_random()
			p.tyre = GameState.get_selected_tyre()
		out.append(p)
	return out


# ---------------------------------------------------------------- 完賽

func _on_entry_finished(e: RaceEntry) -> void:
	seats[director.entries.find(e)].retire()


## 拿著手把的人都完賽就結束，不等 AI；沒有人在玩時等四台車都跑完。
func _everybody_done() -> bool:
	if not director.leader_finished:
		return false
	var playing := seats.filter(func(s: SplitSeat) -> bool: return s.pad() >= 0)
	if playing.is_empty():
		playing = seats
	return playing.all(func(s: SplitSeat) -> bool: return s.entry.finished)


## 同樣的人、車和圈數再跑一場。
func restart() -> void:
	# 手把可能中途重新連線（編號會變），也可能有人比賽中才接上手把
	var players := GameState.split_players
	for i in players.size():
		if seats[i].last_pad < 0:
			continue
		if players[i] == null:
			players[i] = SplitPlayer.new()
			players[i].car = seats[i].entry.car_def
			players[i].tyre = seats[i].entry.tyre
		players[i].device = seats[i].last_pad
	get_tree().paused = false
	get_tree().reload_current_scene()


func go_to_players() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(SplitSeats.SCENE)


# ---------------------------------------------------------------- 手把

## 依入座頁的結果發手把，畫面數 = 最後一位玩家的位置（至少 2 個）。
func _seat_players() -> void:
	var players := GameState.split_players
	if players.is_empty():
		return
	var last := 0
	for i in players.size():
		if players[i]:
			seats[i].give_to(players[i].device)
			last = i + 1
	if last == 0:
		return
	screens = maxi(last, 2)
	_idle_pads = InputSetup.gamepads().filter(func(d: int) -> bool:
		return not players.any(func(p: SplitPlayer) -> bool: return p != null and p.device == d))


## 一人一支：已經在開的手把不動，新接上的手把給第一個空位。
func _assign_pads() -> void:
	var pads := InputSetup.gamepads()
	_idle_pads = _idle_pads.filter(func(d: int) -> bool: return d in pads)
	for i in seats.size():
		if seats[i].pad() >= 0 and (not seats[i].pad() in pads or i >= screens):
			seats[i].give_to(-1)
	var used := seats.map(func(s: SplitSeat) -> int: return s.pad())
	for device: int in pads:
		if device in used or device in _idle_pads:
			continue
		var free := seats.slice(0, screens).filter(func(s: SplitSeat) -> bool: return s.pad() < 0)
		# 原本就坐這裡的優先，再來是剛斷線的位置（重新連線後編號可能不同），最後才是空位
		var own := free.filter(func(s: SplitSeat) -> bool: return s.last_pad == device)
		var dropped := free.filter(func(s: SplitSeat) -> bool: return s.lost)
		for choice: Array in [own, dropped, free]:
			if not choice.is_empty():
				(choice[0] as SplitSeat).give_to(device)
				break


# ---------------------------------------------------------------- 畫面

func _build_ui() -> void:
	add_child(_ui)
	var bg := ColorRect.new()
	bg.color = UiStyle.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(bg)
	_grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grid.offset_top = BAR_HEIGHT
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.resized.connect(_layout)
	_ui.add_child(_grid)
	for i in director.entries.size():
		var seat := SplitSeat.new()
		seat.process_mode = Node.PROCESS_MODE_ALWAYS
		seat.setup(i + 1, director.entries[i], director)
		_grid.add_child(seat)
		seats.append(seat)

	var bar := HBoxContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 28
	bar.offset_right = -28
	bar.offset_top = 6
	bar.offset_bottom = BAR_HEIGHT - 6
	bar.add_theme_constant_override(&"separation", 8)
	_ui.add_child(bar)
	_stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stats.size_flags_vertical = Control.SIZE_FILL
	bar.add_child(_stats)
	for it: Array in [
		[&"screens", _next_screens], [&"scale", _next_scale], [&"msaa", _next_msaa],
		[&"shadows", _toggle_shadows], [&"distance", _next_distance],
		[&"pause", _toggle_pause], [&"menu", go_to_main_menu],
	]:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE  # 手把的 A 鍵不能按到這些按鈕
		b.add_theme_font_override(&"font", UiStyle.body())
		b.add_theme_font_size_override(&"font_size", 17)
		UiStyle.make_secondary(b)
		b.pressed.connect(it[1])
		bar.add_child(b)
		_buttons[it[0]] = b

	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_center.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.7))
	_center.add_theme_constant_override(&"outline_size", 14)
	_ui.add_child(_center)
	results.offset_top = BAR_HEIGHT
	results.again_requested.connect(restart)
	results.players_requested.connect(go_to_players)
	results.main_menu_requested.connect(go_to_main_menu)
	_ui.add_child(results)


## 兩人上下、三四人田字形；三人時右下角空著。
func _layout() -> void:
	var cols := 1 if screens == 2 else 2
	var cell := Vector2((_grid.size.x - GAP * (cols - 1)) / cols, (_grid.size.y - GAP) * 0.5)
	for i in seats.size():
		seats[i].position = Vector2(i % cols, i / cols) * (cell + Vector2(GAP, GAP))
		seats[i].size = cell


func _apply_options() -> void:
	for i in seats.size():
		var s := seats[i]
		s.show_view(i < screens)
		s.view.scaling_3d_scale = SCALES[scale_index]
		s.view.msaa_3d = MSAA[msaa_index]
		s.camera.far = DISTANCES[distance_index]
	($Sun as DirectionalLight3D).shadow_enabled = shadows
	_layout()
	_update_buttons()
	_frame_times.clear()  # 換設定後重新計算幀率


func _update_buttons() -> void:
	_buttons[&"screens"].text = I18n.f("SCREENS  %d", screens)
	_buttons[&"scale"].text = I18n.f("3D SCALE  %d%%", roundi(SCALES[scale_index] * 100.0))
	_buttons[&"msaa"].text = I18n.f("SMOOTHING  %s", I18n.t(MSAA_NAMES[msaa_index]))
	_buttons[&"shadows"].text = I18n.f("SHADOWS  %s", I18n.t("ON" if shadows else "OFF"))
	_buttons[&"distance"].text = I18n.f("VIEW  %d M", int(DISTANCES[distance_index]))
	_buttons[&"pause"].text = I18n.t("RESUME" if get_tree().paused else "PAUSE")
	_buttons[&"menu"].text = I18n.t("MENU")


func _next_screens() -> void:
	screens = CARS if screens == 2 else screens - 1
	_apply_options()
	_assign_pads()


func _next_scale() -> void:
	scale_index = (scale_index + 1) % SCALES.size()
	_apply_options()


func _next_msaa() -> void:
	msaa_index = (msaa_index + 1) % MSAA.size()
	_apply_options()


func _toggle_shadows() -> void:
	shadows = not shadows
	_apply_options()


func _next_distance() -> void:
	distance_index = (distance_index + 1) % DISTANCES.size()
	_apply_options()


func _toggle_pause() -> void:
	if results.visible:
		return
	get_tree().paused = not get_tree().paused
	_update_buttons()


func go_to_main_menu() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


## 任何一支手把的暫停鍵都暫停整場。
func _unhandled_input(event: InputEvent) -> void:
	if started and event.is_action_pressed(&"pause") and not InputSetup.is_controller_setup_open():
		_toggle_pause()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- 幀率

func _process(delta: float) -> void:
	if not results.visible and not get_tree().paused:
		_done_time = _done_time + delta if _everybody_done() else 0.0
		if _done_time > RESULTS_DELAY:
			results.open(director, seats)
	_measure(delta)


## 最近 2 秒的平均幀率與最慢的一幀，每 0.5 秒更新。
func _measure(delta: float) -> void:
	_frame_times.append(delta)
	_stats_time += delta
	if _stats_time < 0.5:
		return
	_stats_time = 0.0
	var total := 0.0
	var slowest := 0.0
	var count := 0
	for i in range(_frame_times.size() - 1, -1, -1):
		total += _frame_times[i]
		slowest = maxf(slowest, _frame_times[i])
		count += 1
		if total >= 2.0:
			break
	_frame_times = _frame_times.slice(-count)
	_stats.text = "%s   ·   %s" % [
		I18n.f("%d FPS   %.1f MS   SLOWEST %.0f MS", [roundi(count / total), total / count * 1000.0, slowest * 1000.0]),
		I18n.f("GAMEPADS  %d", InputSetup.gamepads().size())]
