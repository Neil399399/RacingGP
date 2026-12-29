extends Check
## Headless 測試：引擎與換檔音效有跟著轉速、油門與檔位變化。
## 用法：godot --headless --fixed-fps 120 res://tests/engine_audio_check.tscn


func _init() -> void:
	with_sound = true


func _run() -> void:
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	_check_voices()
	var chosen: CarDefinition = GameState.get_garage().cars[-1]
	GameState.selected_car = chosen
	var race: Race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	var car: CarController = race.get_node("Car")
	var pedals := HeldPedals.new()
	car.driver = pedals
	var audio: EngineAudio = car.get_node("EngineAudio")

	expect(audio.voice == chosen.engine_voice, "the race car uses its own voice (%s)" % audio.voice.folder)
	var bank := audio.engine.stream as AudioStreamSynchronized
	var lengths := {}
	var loops := true
	for i in bank.stream_count:
		var w := bank.get_sync_stream(i) as AudioStreamWAV
		loops = loops and w != null and w.loop_mode == AudioStreamWAV.LOOP_FORWARD
		if w:
			lengths[snappedf(w.get_length(), 0.0001)] = true
	expect(loops and lengths.size() == 1, "all engine layers loop and have the same length")

	await frames(10)
	expect(not audio.engine.playing, "silent while the car is frozen (loading)")
	race.begin()
	await frames(30)
	expect(audio.engine.playing and audio.turbo.playing and audio.ers.playing, "engine starts with the session")
	var idle_pitch := audio.engine.pitch_scale
	expect(audio.load_level < 0.05, "off-throttle layers at idle")

	pedals.throttle = 1.0
	await frames(120)
	expect(audio.engine.pitch_scale > idle_pitch * 1.3, "revving on the grid raises the pitch (%.2f -> %.2f)" % [idle_pitch, audio.engine.pitch_scale])
	expect(audio.load_level > 0.9, "full throttle uses the on-load layers")
	expect(audio.upshifts_played == 0, "no shift sound on the grid")

	car.launch_hold = false
	var lowest_load := 1.0
	var before := 0.0
	var after := 0.0
	var waited := 0
	while audio.upshifts_played < 2 and waited < 2400:
		before = audio.engine.pitch_scale
		await frames(1)
		waited += 1
	expect(audio.upshifts_played == 2 and car.gear == 3, "each automatic upshift plays once (gear %d)" % car.gear)
	for i in 30:
		lowest_load = minf(lowest_load, audio.load_level)
		await frames(1)
	after = audio.engine.pitch_scale
	expect(after < before * 0.92, "pitch drops with the gear ratio (%.2f -> %.2f)" % [before, after])
	expect(lowest_load < 0.2, "ignition cut during the upshift (load %.2f)" % lowest_load)

	pedals.throttle = 0.0
	pedals.brake = 1.0
	waited = 0
	while audio.downshifts_played < 1 and waited < 1200:
		await frames(1)
		waited += 1
	expect(audio.downshifts_played >= 1, "downshift plays while braking")
	await frames(8)
	expect(audio.load_level > 0.3, "throttle blip on the downshift (load %.2f)" % audio.load_level)
	pedals.brake = 0.0

	get_tree().paused = true
	await frames(5)
	expect(not audio.engine.can_process(), "engine is paused with the race")
	get_tree().paused = false
	race.queue_free()
	await frames(2)
	await _check_rivals()


## 每台車都有自己的一組引擎迴圈，長度都相同、都能循環。
func _check_voices() -> void:
	var folders := {}
	for def in GameState.get_garage().cars:
		if not expect(def.engine_voice != null, "%s has an engine voice" % def.display_name):
			continue
		folders[def.engine_voice.folder] = true
		var complete := true
		for rpm in EngineAudio.ANCHORS:
			for on: bool in [true, false]:
				var w := def.engine_voice.loop(rpm, on) as AudioStreamWAV
				complete = complete and w != null and w.loop_mode == AudioStreamWAV.LOOP_FORWARD
		expect(complete, "%s has every engine loop" % def.display_name)
	expect(folders.size() == GameState.get_garage().cars.size(), "no two cars share a voice")


## AI 車用自己車款的引擎聲，不是玩家那台的。
func _check_rivals() -> void:
	GameState.race_settings = RaceSettings.new()
	GameState.race_settings.opponents = GameState.get_garage().cars.size()
	var race: Race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	await frames(5)
	var right := 0
	var voices := {}
	for e in race.director.entries:
		if e.is_player:
			continue
		var audio: RivalAudio = e.car.get_node(^"RivalAudio")
		if audio.stream == e.car_def.engine_voice.loop(11000.0, true):
			right += 1
		voices[audio.voice] = true
	expect(right == GameState.race_settings.opponents and voices.size() == right, "every AI car plays its own car's engine (%d of %d)" % [right, GameState.race_settings.opponents])
