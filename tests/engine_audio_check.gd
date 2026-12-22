extends Node
## Headless 測試：引擎與換檔音效有跟著轉速、油門與檔位變化。
## 用法：godot --headless --fixed-fps 120 res://tests/engine_audio_check.tscn

var _fail := 0


func _check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		_fail += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	get_node("/root/LapRecords").save_path = "user://smoke_test_lap_records.cfg"
	GameState.selected_track = load("res://resources/tracks/test_circuit.tres")
	var race: Race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	var car: CarController = race.get_node("Car")
	var audio: EngineAudio = car.get_node("EngineAudio")

	var bank := audio.engine.stream as AudioStreamSynchronized
	var lengths := {}
	var loops := true
	for i in bank.stream_count:
		var w := bank.get_sync_stream(i) as AudioStreamWAV
		loops = loops and w != null and w.loop_mode == AudioStreamWAV.LOOP_FORWARD
		if w:
			lengths[snappedf(w.get_length(), 0.0001)] = true
	_check(loops and lengths.size() == 1, "all engine layers loop and have the same length")

	await _frames(10)
	_check(not audio.engine.playing, "silent while the car is frozen (loading)")
	race.begin()
	await _frames(30)
	_check(audio.engine.playing and audio.turbo.playing and audio.ers.playing, "engine starts with the session")
	var idle_pitch := audio.engine.pitch_scale
	_check(audio.load_level < 0.05, "off-throttle layers at idle")

	Input.action_press(&"accelerate", 1.0)
	await _frames(120)
	_check(audio.engine.pitch_scale > idle_pitch * 1.3, "revving on the grid raises the pitch (%.2f -> %.2f)" % [idle_pitch, audio.engine.pitch_scale])
	_check(audio.load_level > 0.9, "full throttle uses the on-load layers")
	_check(audio.upshifts_played == 0, "no shift sound on the grid")

	car.launch_hold = false
	var lowest_load := 1.0
	var before := 0.0
	var after := 0.0
	var waited := 0
	while audio.upshifts_played < 2 and waited < 2400:
		before = audio.engine.pitch_scale
		await _frames(1)
		waited += 1
	_check(audio.upshifts_played == 2 and car.gear == 3, "each automatic upshift plays once (gear %d)" % car.gear)
	for i in 30:
		lowest_load = minf(lowest_load, audio.load_level)
		await _frames(1)
	after = audio.engine.pitch_scale
	_check(after < before * 0.92, "pitch drops with the gear ratio (%.2f -> %.2f)" % [before, after])
	_check(lowest_load < 0.2, "ignition cut during the upshift (load %.2f)" % lowest_load)

	Input.action_release(&"accelerate")
	Input.action_press(&"brake", 1.0)
	waited = 0
	while audio.downshifts_played < 1 and waited < 1200:
		await _frames(1)
		waited += 1
	_check(audio.downshifts_played >= 1, "downshift plays while braking")
	await _frames(8)
	_check(audio.load_level > 0.3, "throttle blip on the downshift (load %.2f)" % audio.load_level)
	Input.action_release(&"brake")

	get_tree().paused = true
	await _frames(5)
	_check(not audio.engine.can_process(), "engine is paused with the race")
	get_tree().paused = false

	print("ALL PASSED" if _fail == 0 else "%d FAILED" % _fail)
	get_tree().quit(1 if _fail else 0)
