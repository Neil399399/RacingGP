class_name EngineVoice
extends Resource
## 一台車的引擎聲：引擎迴圈的資料夾，加上渦輪與換檔聲的個性。
## 迴圈由 tools/make_engine_sounds.py 依車款 id 產生，音色在那邊調；這裡調的不必重做音檔。

## assets/audio/engine/ 底下的資料夾（車款 id）
@export var folder := "gp1"
## 聽起來的轉速 = 遊戲轉速 × revs，需與產生音檔時用的設定一致
@export var revs := 0.8

@export_group("Turbo")
## 渦輪哨音在沒有增壓 / 全增壓時的音高倍率
@export var turbo_pitch_low := 0.5
@export var turbo_pitch_high := 1.15
@export var turbo_db := 0.0
## 建立增壓的時間常數（秒）
@export var turbo_spool := 0.45

@export_group("Shift")
@export var upshift_pitch := 1.0
@export var downshift_pitch := 1.0
## 換檔與回火聲的音量增減
@export var shift_db := 0.0
## 高轉收油時每秒大約回火幾次
@export var pops := 7.0


func loop(rpm: float, on_throttle: bool) -> AudioStream:
	return load(EngineAudio.DIR + "%s/engine_%s_%d.wav" % [folder, "on" if on_throttle else "off", int(rpm)])


## 洩壓聲跟著渦輪大小變高或變低
func bypass_pitch() -> float:
	return (turbo_pitch_low + turbo_pitch_high) / 1.65
