class_name EngineAudio
extends Node
## 引擎與換檔音效（掛在 CarController 底下）。
##
## 引擎聲 = 多層迴圈：每個轉速錨點各有「有油門 / 收油門」兩層，依轉速與負載交叉淡化，
## 再用 rpm × 聲音設定的 revs / NOMINAL_RPM 調整音高。所有層的引擎循環數與相位都相同，放在同一個
## AudioStreamSynchronized 裡同步播放，淡化時不會互相抵消或產生拍頻。
## 換檔：轉速直接取自 CarController，所以音高會跟著齒比跳動；另外
## - 升檔：點火切斷（瞬間收掉負載層）+ 排氣爆裂聲
## - 降檔：補油（負載層短暫升起）+ 較悶的雙響
## 另有渦輪哨音、收油洩壓、MGU-K 嘯叫、收油回火與斷油跳動。
##
## 每台車的音色、渦輪與換檔聲不同，由 CarDefinition.engine_voice（EngineVoice）決定。
##
## 音檔全部由 tools/make_engine_sounds.py 合成，沒有使用錄音或第三方素材。

const DIR := "res://assets/audio/engine/"
const BUS := &"Engine"
## 車款沒有指定引擎聲時用的（例如測試直接放一台車）
const DEFAULT_VOICE := "res://resources/cars/gp1_voice.tres"
## 以下兩項需與 tools/make_engine_sounds.py 一致
const NOMINAL_RPM := 8000.0
const ANCHORS: Array[float] = [4000.0, 6000.0, 8500.0, 11000.0, 13000.0, 15000.0]

const SILENT_DB := -80.0
const ENGINE_DB := -6.0
const TURBO_DB := -27.0
const SHIFT_UP_DB := -7.0
const SHIFT_DOWN_DB := -10.0
const POP_DB := -13.0
## 換檔 / 補油對負載層的影響時間（秒）
const UPSHIFT_CUT_EXTRA := 0.012
const DOWNSHIFT_BLIP := 0.11
## 低於這個車速換檔（起步、倒車）不播爆裂聲
const MIN_SHIFT_SOUND_KMH := 12.0
## 紅線斷油時的跳動頻率
const LIMITER_HZ := 26.0

## 給測試 / 除錯看的狀態
var load_level := 0.0   ## 0 = 收油門層，1 = 全油門層
var boost := 0.0        ## 渦輪轉速（0~1）
var upshifts_played := 0
var downshifts_played := 0

var voice: EngineVoice
var engine: AudioStreamPlayer
var turbo: AudioStreamPlayer
var ers: AudioStreamPlayer
var _bank: AudioStreamSynchronized
var _shift_up: AudioStreamPlayer
var _shift_down: AudioStreamPlayer
var _pop: AudioStreamPlayer
var _bypass: AudioStreamPlayer

var _car: CarController
var _gear := 1
var _cut_timer := 0.0
var _blip_timer := 0.0
var _fade := 0.0
var _limiter_phase := 0.0
var _last_throttle := 0.0
var _boost_armed := false


func _ready() -> void:
	_car = get_parent() as CarController
	if _car == null:
		set_process(false)
		return
	ensure_bus()
	engine = _player(null, SILENT_DB)
	turbo = _player(load(DIR + "turbo.wav"), SILENT_DB)
	ers = _player(load(DIR + "ers.wav"), SILENT_DB)
	_shift_up = _player(_variants("shift_up", 2), SHIFT_UP_DB, 3)
	_shift_down = _player(_variants("shift_down", 2), SHIFT_DOWN_DB, 3)
	_pop = _player(_variants("pop", 3), POP_DB, 4)
	_bypass = _player(load(DIR + "bypass.wav"), -20.0, 2)
	set_voice(load(DEFAULT_VOICE))
	_gear = _car.gear
	_car.gear_changed.connect(_on_gear_changed)


## 換成某台車的引擎聲（進賽道前呼叫；播放中換會從頭播）。
func set_voice(new_voice: EngineVoice) -> void:
	if new_voice == null or new_voice == voice or engine == null:
		return
	voice = new_voice
	_bank = AudioStreamSynchronized.new()
	_bank.stream_count = ANCHORS.size() * 2
	for i in ANCHORS.size():
		_bank.set_sync_stream(i * 2, voice.loop(ANCHORS[i], true))
		_bank.set_sync_stream(i * 2 + 1, voice.loop(ANCHORS[i], false))
		_bank.set_sync_stream_volume(i * 2, SILENT_DB)
		_bank.set_sync_stream_volume(i * 2 + 1, SILENT_DB)
	engine.stream = _bank
	_shift_up.pitch_scale = voice.upshift_pitch
	_shift_up.volume_db = SHIFT_UP_DB + voice.shift_db
	_shift_down.pitch_scale = voice.downshift_pitch
	_shift_down.volume_db = SHIFT_DOWN_DB + voice.shift_db
	_pop.pitch_scale = voice.upshift_pitch
	_pop.volume_db = POP_DB + voice.shift_db
	_bypass.pitch_scale = voice.bypass_pitch()


## 引擎聲走自己的 bus（總音量在 Master，見 volume.gd）；限制器避免多個聲音疊加時破音。
static func ensure_bus() -> void:
	if AudioServer.get_bus_index(BUS) >= 0:
		return
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, BUS)
	AudioServer.set_bus_send(i, &"Master")
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(i, limiter)


func _player(stream: AudioStream, db: float, polyphony := 1) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	p.max_polyphony = polyphony
	p.bus = BUS
	add_child(p)
	return p


func _variants(base: String, count: int) -> AudioStreamRandomizer:
	var r := AudioStreamRandomizer.new()
	r.random_pitch = 1.08
	r.random_volume_offset_db = 1.5
	for i in count:
		r.add_stream(-1, load(DIR + "%s_%d.wav" % [base, i + 1]))
	return r


func _process(delta: float) -> void:
	# 載入 / 預熱期間車子是凍結的：進賽道後才發動
	var running := not _car.freeze
	if running != engine.playing:
		for p in [engine, turbo, ers]:
			p.playing = running
		_fade = 0.0
	if not running:
		return
	_fade = move_toward(_fade, 1.0, delta / 0.4)
	_gear = _car.gear  # teleport() 會直接改檔位，不發訊號

	var setup := _car.setup
	var rpm := _car.rpm
	var rev := clampf(inverse_lerp(setup.idle_rpm, setup.redline_rpm, rpm), 0.0, 1.0)
	var throttle := _engine_throttle()

	_update_load(delta, throttle, rpm)
	engine.pitch_scale = rpm * voice.revs / NOMINAL_RPM
	engine.volume_db = ENGINE_DB + linear_to_db(maxf(_fade, 0.0001))
	_mix_layers(rpm)
	_update_turbo(delta, throttle, rev)
	_update_ers(throttle, rev)
	_update_overrun(delta, throttle, rev)
	_last_throttle = throttle


## 倒車檔時煞車踏板是油門（見 CarController._resolve_pedals）。
func _engine_throttle() -> float:
	return _car.command.brake if _car.gear < 0 else _car.command.throttle


func _update_load(delta: float, throttle: float, rpm: float) -> void:
	_cut_timer = maxf(0.0, _cut_timer - delta)
	_blip_timer = maxf(0.0, _blip_timer - delta)
	var target := pow(throttle, 0.7)
	target *= 1.0 - 0.4 * _car.tc_cut  # TC 介入時引擎聲變悶
	var rate := 28.0
	if _blip_timer > 0.0:
		target = maxf(target, 0.75)
		rate = 60.0
	if throttle > 0.3 and rpm > _car.setup.redline_rpm - 80.0:
		_limiter_phase = fposmod(_limiter_phase + delta * LIMITER_HZ, 1.0)
		if _limiter_phase > 0.5:
			target = 0.1
		rate = 90.0
	else:
		_limiter_phase = 0.0
	if _cut_timer > 0.0:
		target = 0.0
		rate = 120.0
	load_level = lerpf(load_level, target, 1.0 - exp(-delta * rate))


## 各層音量：相位一致，所以用線性（而非等功率）交叉淡化。
func _mix_layers(rpm: float) -> void:
	var last := ANCHORS.size() - 1
	for i in ANCHORS.size():
		var w := 0.0
		if (i == 0 and rpm <= ANCHORS[0]) or (i == last and rpm >= ANCHORS[last]):
			w = 1.0
		elif i > 0 and rpm > ANCHORS[i - 1] and rpm <= ANCHORS[i]:
			w = inverse_lerp(ANCHORS[i - 1], ANCHORS[i], rpm)
		elif i < last and rpm > ANCHORS[i] and rpm < ANCHORS[i + 1]:
			w = 1.0 - inverse_lerp(ANCHORS[i], ANCHORS[i + 1], rpm)
		_bank.set_sync_stream_volume(i * 2, _db(w * load_level))
		_bank.set_sync_stream_volume(i * 2 + 1, _db(w * (1.0 - load_level)))


func _update_turbo(delta: float, throttle: float, rev: float) -> void:
	var target := throttle * (0.35 + 0.65 * rev)
	boost = lerpf(boost, target, 1.0 - exp(-delta / (voice.turbo_spool if target > boost else 0.3)))
	turbo.pitch_scale = lerpf(voice.turbo_pitch_low, voice.turbo_pitch_high, boost)
	turbo.volume_db = _db(boost * boost * _fade) + TURBO_DB + voice.turbo_db + _onboard_db()
	# 全油門建立增壓後突然收油 → 洩壓聲
	if boost > 0.55 and throttle > 0.6:
		_boost_armed = true
	elif _boost_armed and throttle < 0.15 and _last_throttle >= throttle:
		_boost_armed = false
		_bypass.play()


## MGU-K 與曲軸連動：出力與煞車回收時都有嘯叫。
func _update_ers(throttle: float, rev: float) -> void:
	var harvest := _car.command.brake * clampf(_car.speed_kmh / 120.0, 0.0, 1.0) if _car.gear > 0 else 0.0
	var amount := maxf(throttle * 0.6, harvest) * rev
	ers.pitch_scale = maxf(0.3, _car.rpm / 12000.0)
	ers.volume_db = _db(amount * _fade) - 27.0 + _onboard_db()


## 高轉收油時隨機回火。
func _update_overrun(delta: float, throttle: float, rev: float) -> void:
	if throttle > 0.05 or rev < 0.45 or _car.launch_hold:
		return
	if randf() < delta * voice.pops * rev:
		_pop.play()


## 車載視角離引擎較近，渦輪與電機聲更明顯。
func _onboard_db() -> float:
	var cam := get_viewport().get_camera_3d() as RaceCamera
	return 5.0 if cam and cam.is_onboard() else 0.0


func _on_gear_changed(gear: int) -> void:
	var prev := _gear
	_gear = gear
	if _car.freeze or gear < 1 or prev < 1 or _car.speed_kmh < MIN_SHIFT_SOUND_KMH:
		return
	if gear > prev:
		_cut_timer = _car.setup.shift_time + UPSHIFT_CUT_EXTRA
		_shift_up.play()
		upshifts_played += 1
	elif gear < prev:
		_blip_timer = DOWNSHIFT_BLIP
		_shift_down.play()
		downshifts_played += 1


static func _db(linear: float) -> float:
	return maxf(SILENT_DB, linear_to_db(maxf(linear, 0.0001)))
