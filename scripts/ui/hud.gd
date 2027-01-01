class_name Hud
extends CanvasLayer
## 駕駛介面。版面以 1920x1080 設計（canvas_items 自動縮放）：
## 左上計時卡、上方 Delta 條、右上地圖卡 + 狀態列、底部儀表、右下電子設定面板、左下輪胎卡 + 按鍵提示。

## 各面板畫的時候用自己的設計尺寸（HudXxx.W / H），放到畫面上再縮成這個倍率
const PANEL_SCALE := 0.8
## 地圖要看得出彎道和對手的位置，比其他面板大
const MAP_SCALE := 1.2
## 面板離畫面邊緣、面板之間的距離
const MARGIN := 24.0
const GAP := 12.0

var car: CarController
var timer: LapTimer
var camera: RaceCamera

var root: Control
var timing: HudTimingCard
var delta_bar: HudDeltaBar
var map_card: HudMapCard
var dash: HudDash
var elec: HudElecPanel
var hints: HudKeyHints
var straight_light: HudStraightLight
var overtake_light: HudOvertakeLight
var tyres: HudTyreCard
var lights: HudStartLights
var standings: HudStandingsCard   ## 有對手時才顯示
var results: RaceResults
var status_label: Label
var center_label: Label
var toast_panel: PanelContainer
var toast_label: Label
var warn_panel: PanelContainer
var warn_label: Label
var pause_menu: PauseMenu
var wheel_screen: HudWheelScreen   ## 方向盤螢幕；車模沒有螢幕時為 null

var _center_time := 0.0
var _toast_time := 0.0
## 等目前的提示結束後再顯示
var _next_toast := ""
var _fps_accum := 0.0
var _hud_visible_before_pause := true


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	timing = HudTimingCard.new()
	_place_panel(timing, Vector2(MARGIN, MARGIN), Control.PRESET_TOP_LEFT)

	delta_bar = HudDeltaBar.new()
	_place_panel(delta_bar, Vector2(-HudDeltaBar.W * 0.5 * PANEL_SCALE, MARGIN), Control.PRESET_CENTER_TOP)

	map_card = HudMapCard.new()
	_place_panel(map_card, Vector2(-HudMapCard.W * MAP_SCALE - MARGIN, MARGIN), Control.PRESET_TOP_RIGHT, MAP_SCALE)

	var status_panel := PanelContainer.new()
	status_panel.add_theme_stylebox_override(&"panel", _pill_style(16))
	status_panel.custom_minimum_size = Vector2(HudMapCard.W * MAP_SCALE / PANEL_SCALE, 0)  # 和地圖一樣寬
	_place_panel(status_panel, Vector2(map_card.offset_left, MARGIN + HudMapCard.H * MAP_SCALE + GAP), Control.PRESET_TOP_RIGHT)
	status_label = UiStyle.label("", UiStyle.mono(), 12, UiStyle.TEXT_DIM)
	status_panel.add_child(status_label)

	dash = HudDash.new()
	_place_panel(dash, Vector2.ZERO, Control.PRESET_CENTER_BOTTOM)

	straight_light = HudStraightLight.new()
	_place_panel(straight_light, Vector2.ZERO, Control.PRESET_CENTER_BOTTOM)

	overtake_light = HudOvertakeLight.new()
	_place_panel(overtake_light, Vector2.ZERO, Control.PRESET_CENTER_BOTTOM)

	elec = HudElecPanel.new()
	_place_panel(elec, Vector2(-HudElecPanel.W * PANEL_SCALE - MARGIN, -HudElecPanel.H * PANEL_SCALE - MARGIN), Control.PRESET_BOTTOM_RIGHT)

	hints = HudKeyHints.new()
	_place_panel(hints, Vector2(MARGIN, -HudKeyHints.H * PANEL_SCALE - MARGIN), Control.PRESET_BOTTOM_LEFT)

	tyres = HudTyreCard.new()
	_place_panel(tyres, Vector2(MARGIN, _tyres_top()), Control.PRESET_BOTTOM_LEFT)

	standings = HudStandingsCard.new()
	_place_panel(standings, Vector2(MARGIN, _below(HudTimingCard.H)), Control.PRESET_TOP_LEFT)

	lights = HudStartLights.new()
	lights.visible = false
	_place(lights, Vector2(-HudStartLights.W * 0.5, 40), Control.PRESET_CENTER_TOP)

	center_label = UiStyle.label("", UiStyle.display(), 72)
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.7))
	center_label.add_theme_constant_override(&"outline_size", 10)
	center_label.custom_minimum_size = Vector2(1200, 0)
	center_label.visible = false
	_place(center_label, Vector2(-600, 250), Control.PRESET_CENTER_TOP)

	toast_panel = PanelContainer.new()
	toast_panel.add_theme_stylebox_override(&"panel", _pill_style(24))
	toast_label = UiStyle.label("", UiStyle.body(), 22)
	toast_panel.add_child(toast_label)
	toast_panel.visible = false
	_place(toast_panel, Vector2(0, 360), Control.PRESET_CENTER_TOP)

	warn_panel = PanelContainer.new()
	warn_panel.add_theme_stylebox_override(&"panel", _pill_style(24, Color(0.35, 0.03, 0.06, 0.9)))
	warn_label = UiStyle.label("", UiStyle.mono_wide(), 18, UiStyle.TEXT)
	warn_panel.add_child(warn_label)
	warn_panel.visible = false
	_place(warn_panel, Vector2.ZERO, Control.PRESET_CENTER_BOTTOM)

	_place_dash(false)
	_build_pause()


func _place(c: Control, offset: Vector2, preset: Control.LayoutPreset) -> void:
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	c.set_anchors_preset(preset, true)
	# 位移以錨點為基準
	c.offset_left = offset.x
	c.offset_top = offset.y
	c.offset_right = offset.x + c.custom_minimum_size.x
	c.offset_bottom = offset.y + c.custom_minimum_size.y


## 縮小後的面板；offset 是左上角相對於錨點的位置。
func _place_panel(c: Control, offset: Vector2, preset: Control.LayoutPreset, factor := PANEL_SCALE) -> void:
	_place(c, offset, preset)
	c.scale = Vector2.ONE * factor


## 左上角，高度 height 的面板下面接著放的位置。
func _below(height: float) -> float:
	return MARGIN + height * PANEL_SCALE + GAP


## 輪胎卡在按鍵提示上方。
func _tyres_top() -> float:
	return -MARGIN - (HudKeyHints.H + HudTyreCard.H) * PANEL_SCALE - GAP


## 模式燈放在儀表裡；駕駛艙視角收起儀表時並排浮在方向盤上方。有對手才拿得到超車模式。
func _place_dash(on_wheel: bool) -> void:
	dash.visible = not on_wheel
	var corner := Vector2(-HudDash.W * 0.5 * PANEL_SCALE, -MARGIN - HudDash.H * PANEL_SCALE)
	_place_rect(dash, corner, Vector2(HudDash.W, HudDash.H))
	straight_light.docked = not on_wheel
	overtake_light.docked = not on_wheel
	overtake_light.enabled = dash.has_rivals
	var straight_size := Vector2(HudStraightLight.W, HudStraightLight.H)
	if not on_wheel:
		_place_rect(straight_light, corner + HudDash.STRAIGHT * PANEL_SCALE, straight_size)
		_place_rect(overtake_light, corner + HudDash.OVERTAKE * PANEL_SCALE, Vector2(HudOvertakeLight.W, HudOvertakeLight.H))
		return
	var floating := HudOvertakeLight.FLOATING
	straight_size.y = floating.y
	var total := HudStraightLight.W * PANEL_SCALE
	if dash.has_rivals:
		total += floating.x * PANEL_SCALE + GAP
	var top := corner.y - floating.y * PANEL_SCALE - GAP - 140.0
	_place_rect(overtake_light, Vector2(-total * 0.5, top), floating)
	_place_rect(straight_light, Vector2(total * 0.5 - HudStraightLight.W * PANEL_SCALE, top), straight_size)


## corner：左上角相對於錨點的位置；box：縮小前的大小。
func _place_rect(c: Control, corner: Vector2, box: Vector2) -> void:
	c.offset_left = corner.x
	c.offset_top = corner.y
	c.offset_right = corner.x + box.x
	c.offset_bottom = corner.y + box.y


func _pill_style(radius: int, color := UiStyle.PANEL) -> StyleBoxFlat:
	var sb := UiStyle.panel(radius, color)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _build_pause() -> void:
	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	I18n.changed.connect(func(_l): _update_pause_info())
	add_child(pause_menu)  # 不放在 root 底下：按 H 隱藏 HUD 時暫停選單仍要能顯示
	results = RaceResults.new()
	results.name = "RaceResults"
	add_child(results)


func bind(p_car: CarController, p_timer: LapTimer, p_camera: RaceCamera) -> void:
	car = p_car
	timer = p_timer
	camera = p_camera
	timing.timer = timer
	timing.car = car
	delta_bar.timer = timer
	map_card.setup(timer.track, timer, car)
	dash.car = car
	dash.timer = timer
	elec.car = car
	straight_light.car = car
	overtake_light.car = car
	tyres.car = car
	_setup_wheel_screen()
	timer.lap_completed.connect(_on_lap_completed)
	timer.record_broken.connect(_on_record_broken)
	Leaderboard.ranked.connect(_on_ranked)


## 有名次的比賽：計時卡顯示圈數 / 名次、地圖標出對手、顯示名次表。
func bind_race(director: RaceDirector) -> void:
	timing.director = director
	map_card.director = director
	if director.entries.size() > 1:
		standings.setup(director)
		dash.has_rivals = true


## 完賽：收起駕駛介面，顯示成績表。
func show_results(director: RaceDirector) -> void:
	root.visible = false
	results.open(director)


## 把檔位與車速畫到車模的方向盤螢幕上。
func _setup_wheel_screen() -> void:
	var model := car.get_node_or_null(^"ExternalModel") as CarModelLoader
	if model == null or model.cockpit == null or not model.cockpit.has_screen():
		return
	wheel_screen = HudWheelScreen.new()
	wheel_screen.name = "WheelScreen"
	wheel_screen.car = car
	wheel_screen.camera = camera
	add_child(wheel_screen)
	model.cockpit.show_on_screen(wheel_screen.get_texture())


## 起跑燈：n = 0~5 亮幾組；n < 0 隱藏。
func set_start_lights(n: int) -> void:
	lights.visible = n >= 0
	delta_bar.visible = n < 0
	if n >= 0:
		lights.set_lit(n)


func show_center(text: String, duration: float, color := UiStyle.TEXT) -> void:
	center_label.text = text
	center_label.add_theme_color_override(&"font_color", color)
	center_label.visible = true
	_center_time = duration


func toast(text: String, duration := 1.8) -> void:
	toast_label.text = text
	toast_panel.visible = true
	toast_panel.reset_size()
	toast_panel.offset_left = -toast_panel.size.x * 0.5
	toast_panel.offset_right = toast_panel.size.x * 0.5
	_toast_time = duration


## 暫停時把駕駛介面藏起來，選單畫面比較乾淨；繼續時恢復原本的顯示狀態（H 鍵）。
func set_paused(p: bool) -> void:
	if not p:
		if pause_menu.visible:
			root.visible = _hud_visible_before_pause
		pause_menu.close()
		return
	if not pause_menu.visible:
		_hud_visible_before_pause = root.visible
	root.visible = false
	_update_pause_info()
	pause_menu.open()


func _update_pause_info() -> void:
	var track_name := ""
	if timer and timer.track and timer.track.def:
		track_name = I18n.t(timer.track.def.display_name).to_upper()
	var best := ""
	if timer and timer.best_lap < INF:
		best = I18n.f("BEST LAP  %s", UiStyle.fmt_time(timer.best_lap))
	pause_menu.show_info(track_name, best)


## 觸控版面（iPad）：藏起鍵盤提示與電子設定面板（位置被踏板佔用），輪胎卡移到計時卡下方。
func set_touch_layout(on: bool) -> void:
	hints.visible = not on
	elec.visible = not on
	overtake_light.names_button = -1 if on else 0  # 觸控有自己的 OT 按鈕
	pause_menu.set_key_hints_visible(not on)  # 觸控不需要鍵盤提示
	var y := _below(HudTimingCard.H) if on else _tyres_top()
	tyres.set_anchors_preset(Control.PRESET_TOP_LEFT if on else Control.PRESET_BOTTOM_LEFT, true)
	tyres.offset_left = MARGIN
	tyres.offset_top = y
	tyres.offset_right = MARGIN + tyres.custom_minimum_size.x
	tyres.offset_bottom = y + tyres.custom_minimum_size.y
	# 名次表：觸控時排在輪胎卡下方、少顯示幾列，不擋到轉向搖桿
	standings.max_rows = 5 if on else 11
	standings.position.y = _below(HudTimingCard.H) + (HudTyreCard.H * PANEL_SCALE + GAP if on else 0.0)


func toggle_visible() -> void:
	root.visible = not root.visible


func _process(delta: float) -> void:
	if car == null:
		return
	_fps_accum += delta
	if _fps_accum > 0.25:
		_fps_accum = 0.0
		status_label.text = "%s · %s · %s · %d FPS" % [car.setup.drivetrain_name(), I18n.t("AUTO" if car.auto_gearbox else "MANUAL"), I18n.t(camera.mode_name()), Engine.get_frames_per_second()]

	# 駕駛艙視角：檔位與車速改由方向盤螢幕顯示，收起底部儀表；警告往上移，不擋方向盤
	var on_wheel := wheel_screen != null and camera.mode == RaceCamera.Mode.COCKPIT
	_place_dash(on_wheel)
	warn_panel.offset_bottom = (straight_light if on_wheel else dash).offset_top - GAP
	warn_panel.offset_top = warn_panel.offset_bottom - warn_panel.get_combined_minimum_size().y

	var off := car.wheels_off_track >= 2
	warn_panel.visible = off
	if off:
		var txt := I18n.t("GRASS · LOW GRIP" if car.wheels_on_grass >= 2 else ("SAND · LOW GRIP" if car.wheels_on_sand >= 2 else "RUN-OFF"))
		if warn_label.text != txt:
			warn_label.text = txt
			warn_panel.reset_size()
		warn_panel.offset_left = -warn_panel.size.x * 0.5
		warn_panel.offset_right = warn_panel.size.x * 0.5

	if _center_time > 0.0:
		_center_time -= delta
		if _center_time <= 0.0:
			center_label.visible = false
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			toast_panel.visible = false
	elif _next_toast != "":
		toast(_next_toast, 3.0)
		_next_toast = ""


func _on_lap_completed(lap_time: float, is_best: bool, valid: bool) -> void:
	var msg := UiStyle.fmt_time(lap_time)
	if not valid:
		show_center(I18n.f("%s  INVALID", msg), 2.0, UiStyle.RED)
	elif is_best:
		show_center(I18n.f("BEST LAP  %s", msg), 2.5, UiStyle.PURPLE)
	else:
		show_center(msg, 2.0)


func _on_record_broken(lap_time: float, previous: float, is_track_record: bool) -> void:
	var head := I18n.t("NEW TRACK RECORD") if is_track_record else I18n.t("NEW PERSONAL RECORD")
	show_center("%s  %s" % [head, UiStyle.fmt_time(lap_time)], 3.0, UiStyle.PURPLE)
	if previous < INF:
		toast(I18n.f("Record saved · %.3f s faster than %s", [previous - lap_time, UiStyle.fmt_time(previous)]))
	else:
		toast(I18n.t("Record saved"))


func _on_ranked(track_id: String, place: int, total: int) -> void:
	if track_id == timer.record_track_id:
		_next_toast = I18n.f("Online leaderboard: P%d of %d", [place, total])
