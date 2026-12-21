extends Node
## In-game language (English / Traditional Chinese).
## English text is the key; ZH maps it to Chinese. Missing keys fall back to English.
## F2 (or the menu button) switches language anywhere, even while paused.
## The choice is saved to user://settings.cfg; the first run follows the OS language.

signal changed(lang: String)

const SAVE_PATH := "user://settings.cfg"
const EN := "en"
const ZH_TW := "zh"

const ZH := {
	# Menu
	"SELECT CIRCUIT": "選擇賽道",
	"START  ▶": "開始  ▶",
	"LENGTH  %.3f KM": "長度  %.3f 公里",
	"FIRST GP  %d": "首屆大獎賽  %d",
	"TYPE  %s%s": "類型  %s%s",
	"PERMANENT": "常設賽道",
	"STREET": "街道賽",
	"DESERT": "沙漠",
	"  ·  NIGHT RACE": "  ·  夜賽",
	"RWD · rear-wheel drive (higher top speed, easier to spin)": "RWD 後驅（極速高、易甩尾）",
	"AWD · all-wheel drive (stable on exit, more grip on grass)": "AWD 四驅（出彎穩、草地抓地好）",
	"↑↓ SELECT · ENTER / A NEXT · F2 LANGUAGE · CIRCUIT DATA: BACINGER/F1-CIRCUITS (MIT)":
		"↑↓ 選擇 · ENTER / A 下一步 · F2 語言 · 賽道資料：BACINGER/F1-CIRCUITS (MIT)",
	"NEXT  ▶": "下一步  ▶",
	# Pre-race setup (car & tyres)
	"PRE-RACE SETUP": "賽前設定",
	"TYRES": "輪胎配方",
	"◀  BACK": "◀  返回",
	"↑↓ CAR · ←→ TYRES · X DRIVETRAIN · ENTER / A START · ESC / B BACK · F2 LANGUAGE":
		"↑↓ 選車 · ←→ 輪胎 · X 驅動方式 · ENTER / A 開始 · ESC / B 返回 · F2 語言",
	"TOP SPEED": "極速",
	"CORNERING": "過彎",
	"ACCELERATION": "加速",
	"TYRE GRIP  μ %.2f × %.3f = %.2f": "輪胎抓地力  μ %.2f × %.3f = %.2f",
	"WORKING RANGE  %s  ·  WEAR ×%.2f": "工作溫度  %s  ·  磨耗 ×%.2f",
	"SOFT": "軟胎",
	"MEDIUM": "中性胎",
	"HARD": "硬胎",
	"Most grip and quick to warm up, but wears fast and lets go suddenly": "抓地力最高、升溫快，但磨耗快、超過極限時掉得突然",
	"The balance between grip, warm-up and tyre life": "抓地力、升溫與壽命之間的平衡",
	"Least grip and slow to warm up, but lasts longest and slides progressively": "抓地力最低、升溫慢，但最耐用、滑動時比較好救",
	"Balanced all-rounder, the reference car": "全方位均衡的基準車",
	"High downforce: quick in corners, slower on straights": "高下壓力：過彎快、直線較慢",
	"Low drag: highest top speed, nervous in fast corners": "低風阻：極速最高、高速彎較不穩",
	"Strongest power unit: brutal exits, easy to spin": "動力最強：出彎猛烈、容易甩尾",
	# Loading
	"  DESKTOP FORMULA RACING PROTOTYPE": "  桌面方程式賽車原型",
	"Loading": "載入中",
	"Loading circuit": "載入賽道",
	"Building circuit & surroundings": "生成賽道與周邊環境",
	"Warming up shaders": "預熱著色器",
	"Warming up shaders · %d materials · %d particle systems": "預熱著色器 · %d 個材質 · %d 組粒子",
	"Ready": "準備完成",
	"PRESS ANY KEY TO ENTER THE TRACK": "按任意鍵進入賽道",
	"Any key, mouse click or gamepad button": "任意鍵、滑鼠點擊或手把按鍵",
	"%s, %.2f km": "%s，%.2f 公里",
	"%s, %.2f km, %d turns": "%s，%.2f 公里，%d 個彎",
	"Could not start loading: %s": "無法開始載入：%s",
	"Loading failed: %s": "載入失敗：%s",
	# HUD
	"PAUSED": "暫停",
	"ESC  RESUME      BACKSPACE  MENU      R  RESET CAR      F2  中文 / EN":
		"ESC  繼續      BACKSPACE  回選單      R  重置車輛      F2  中文 / EN",
	"AUTO": "自排",
	"MANUAL": "手排",
	"CHASE": "追尾",
	"T-CAM": "T-CAM",
	"GRASS · LOW GRIP": "草地 · 抓地力低",
	"SAND · LOW GRIP": "沙地 · 抓地力低",
	"RUN-OFF": "緩衝區",
	"%s  INVALID": "%s  無效",
	"BEST LAP  %s": "最快圈  %s",
	"GO!": "出發！",
	"HOLD THE THROTTLE · GO WHEN THE LIGHTS GO OUT": "踩住油門 · 燈熄就出發",
	"PRACTICE": "練習",
	" · LAP %d": " · 第 %d 圈",
	" · OUT LAP": " · 出場圈",
	"INVALID": "無效",
	"CROSS THE LINE": "通過起點開始計時",
	"BEST": "最佳",
	"LAST": "上一圈",
	"PB": "個人",
	"RECORD": "賽道紀錄",
	"NEW TRACK RECORD": "新賽道紀錄",
	"NEW PERSONAL RECORD": "新個人紀錄",
	"Record saved": "紀錄已儲存",
	"Record saved · %.3f s faster than %s": "紀錄已儲存 · 快了 %.3f 秒（原紀錄 %s）",
	# Lap records (menus)
	"FASTEST LAP  NO RECORD YET": "最快圈  尚無紀錄",
	"FASTEST LAP  %s": "最快圈  %s",
	"NO RECORD YET": "尚無紀錄",
	"YOUR BEST (THIS SETUP)  %s": "此組合最快圈  %s",
	"TRACK RECORD  %s  (%s)": "賽道紀錄  %s（%s）",
	"SECTOR %d": "第 %d 區段",
	"T%d  TURN %d": "T%d  第 %d 彎",
	"STRAIGHT": "直線",
	"OFF": "關",
	"ON": "開",
	"BIAS": "煞車配比",
	"DELTA": "時間差",
	"TRACTION CONTROL": "循跡控制",
	"BRAKE BIAS": "煞車配比",
	"STEER DEADZONE": "轉向死區",
	"OF %d": "最高 %d",
	"FRONT %": "前輪 %",
	"CUT": "介入",
	"REAR": "後輪",
	"INPUT": "輸入",
	"KEYBOARD": "鍵盤",
	"GAMEPAD": "手把",
	"Pause": "暫停",
	"Camera": "視角",
	"Line": "參考線",
	"Reset": "重置",
	# Toasts
	"Camera: %s": "視角：%s",
	"Drivetrain: %s": "驅動：%s",
	"Gearbox: %s": "變速箱：%s",
	"Braking line: %s": "煞車參考線：%s",
	"Car reset (lap invalidated)": "車輛已重置（本圈不計）",
	"Language: English": "語言：中文",
}

var lang := EN


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		lang = str(cfg.get_value("general", "language", EN))
	else:
		lang = ZH_TW if OS.get_locale_language() == "zh" else EN
	if lang != ZH_TW:
		lang = EN


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_language"):
		toggle()
		get_viewport().set_input_as_handled()


## Translate a string (English key).
func t(text: String) -> String:
	if lang == EN:
		return text
	return ZH.get(text, text)


## Translate a format string, then apply the arguments.
func f(text: String, args) -> String:
	return t(text) % args


func is_zh() -> bool:
	return lang == ZH_TW


func set_language(value: String) -> void:
	value = ZH_TW if value == ZH_TW else EN
	if value == lang:
		return
	lang = value
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("general", "language", lang)
	cfg.save(SAVE_PATH)
	UiStyle.update_language()
	changed.emit(lang)


func toggle() -> void:
	set_language(EN if lang == ZH_TW else ZH_TW)
