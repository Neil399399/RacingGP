extends Check
## 壓到路外時，HUD 的提示要跟著輪子實際壓到的路面，不是跟著賽道風格（沙漠賽道也有鋪面緩衝區）。
## 用法：godot --headless --fixed-fps 120 res://tests/surface_warning_check.tscn [-- 賽道檔名 ...]
## 開比賽場景，把車依序放到路面、緩衝區和緩衝區外的地形上，看 HUD 顯示什麼。

## 沒指定賽道時測這些：三條沙漠賽道，加一條草地賽道對照
const TRACKS: PackedStringArray = ["bh-2002", "qa-2004", "ae-2009", "it-1922"]
## 地形上的落點離斜坡外緣多遠（公尺）：四輪都在地形上，又還沒碰到護牆
const PAST_RAMP := 3.0


func _run() -> void:
	GameState.race_settings = RaceSettings.practice()
	var names := OS.get_cmdline_user_args()
	for def in tracks_to_check(TRACKS if names.is_empty() else names):
		await _check_track(def)


func _check_track(def: TrackDefinition) -> void:
	GameState.selected_track = def
	var race: Race = load("res://scenes/race.tscn").instantiate()
	add_child(race)
	race.car.freeze = false  # 起跑前車是固定住的，輪子不會落地
	var geo := race.track.geometry
	var desert := def.style == TrackDefinition.Style.DESERT
	await _expect_warning(race, 0.0, Surfaces.ASPHALT, "")
	for side: float in [-1.0, 1.0]:
		await _expect_warning(race, side * (geo.road_half_width + geo.runoff_width * 0.5), Surfaces.RUNOFF, "RUN-OFF")
		await _expect_warning(race, side * (geo.surface_edge + PAST_RAMP),
			Surfaces.SAND if desert else Surfaces.GRASS, "SAND · LOW GRIP" if desert else "GRASS · LOW GRIP")
	race.queue_free()
	await frames()


## 把車放到起跑線旁離中心線 lateral 公尺處，等四輪落地後看提示。text 空字串 = 不該有提示。
func _expect_warning(race: Race, lateral: float, surface: StringName, text: String) -> void:
	var where := "%s, %.1f m to the side" % [race.track.def.id, lateral]
	race.car.teleport(race.track.geometry.transform_at_progress(0.0, lateral, 0.4))
	await wait(2.0)
	await frames(2)
	var under := race.car._wheels.map(func(w) -> StringName: return w.surface if w.grounded else &"air")
	expect(under.all(func(s: StringName) -> bool: return s == surface), "%s: all four wheels on %s %s" % [where, surface, under])
	var shown := race.hud.warn_label.text if race.hud.warn_panel.visible else ""
	expect(shown == text, "%s: HUD shows \"%s\", expected \"%s\"" % [where, shown, text])
