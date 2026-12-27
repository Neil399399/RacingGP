extends Node
## In-game language (English / Traditional Chinese).
## English text is the key; ZH maps it to Chinese. Missing keys fall back to English.
## F2 (or the menu button) switches language anywhere, even while paused.
## The choice is saved to user://settings.cfg; the first run follows the OS language.

signal changed(lang: String)

const SAVE_FILE := "settings.cfg"
const EN := "en"
const ZH_TW := "zh"

const ZH := {
	# Home menu
	"START RACE": "開始比賽",
	"QUIT GAME": "離開遊戲",
	"PLAY TIME": "遊玩時數",
	"%d min": "%d 分",
	"%d h %d min": "%d 小時 %d 分",
	"SPLIT SCREEN (TEST)": "分割畫面（試驗版）",
	# Split screen
	"PLAYERS": "玩家入座",
	"PRESS  %s  TO JOIN": "按  %s  加入",
	"CONNECT A GAMEPAD TO JOIN": "接上手把就能加入",
	"EMPTY SEATS ARE DRIVEN BY THE AI": "沒有人加入的車由 AI 開",
	"READY": "準備好了",
	"←→ CAR  ·  ↑↓ TYRES  ·  %s READY  ·  %s LEAVE": "←→ 選車  ·  ↑↓ 輪胎  ·  %s 準備  ·  %s 退出",
	"%s  CHANGE": "%s  修改",
	"%d / %d READY": "%d / %d 位準備好",
	"STARTING IN %d": "%d 秒後開始",
	"START NOW  ▶": "直接開始  ▶",
	"SCREENS  %d": "畫面  %d",
	"3D SCALE  %d%%": "3D 解析度  %d%%",
	"SMOOTHING  %s": "反鋸齒  %s",
	"SHADOWS  %s": "陰影  %s",
	"VIEW  %d M": "視野  %d 公尺",
	"PAUSE": "暫停",
	"MENU": "選單",
	"CONNECT A GAMEPAD · AI DRIVING": "請接上手把 · AI 代開",
	"GAMEPAD LOST · AI DRIVING": "手把斷線 · AI 代開",
	"%d FPS   %.1f MS   SLOWEST %.0f MS": "%d FPS   %.1f 毫秒   最慢 %.0f 毫秒",
	"LAP %d": "第 %d 圈",
	"LAP %d/%d": "第 %d/%d 圈",
	"P%d WINS": "P%d 獲勝",
	"CHANGE CARS": "換車 / 圈數",
	"GAMEPADS  %d": "手把  %d",
	"↑↓ SELECT · ENTER CONFIRM": "↑↓ 選擇 · ENTER 確定",
	"D-PAD SELECT · A CONFIRM": "十字鍵選擇 · A 確定",
	# Career
	"CAREER": "生涯模式",
	"NEW SEASON": "開新賽季",
	"START SEASON  ▶": "開始賽季  ▶",
	"SEASON": "賽季",
	"SHORT": "短",
	"FULL": "完整",
	"%d RACES": "%d 站",
	"LAPS PER RACE": "每站圈數",
	"Race the same %d rivals all season. The top ten score points. These choices stay fixed until the season ends.":
		"整季和同樣 %d 位對手比賽，每站前十名得分。這些設定整季固定。",
	"Starting replaces your current season (%d of %d races done).": "開始後會取代目前的賽季（已完成 %d / %d 站）。",
	"ROUND %d OF %d": "第 %d 站 / 共 %d 站",
	"YOU START P%d": "你從第 %d 位起跑",
	"SEASON COMPLETE": "賽季結束",
	"YOU ARE THE CHAMPION!": "你是年度總冠軍！",
	"CHAMPION: %s": "年度總冠軍：%s",
	"You finished the season P%d with %d points and %d wins.": "你的年度排名第 %d，共 %d 分、%d 場分站冠軍。",
	"RACE  ▶": "出賽  ▶",
	"DRIVETRAIN": "驅動方式",
	"WINS": "冠軍",
	"PTS": "積分",
	"CONTINUE": "繼續",
	"BACK TO CAREER": "回生涯頁",
	# Track select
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
	"↑↓ SELECT · ENTER / A NEXT · ESC / B BACK · F2 LANGUAGE · CIRCUIT DATA: BACINGER/F1-CIRCUITS (MIT)":
		"↑↓ 選擇 · ENTER / A 下一步 · ESC / B 返回 · F2 語言 · 賽道資料：BACINGER/F1-CIRCUITS (MIT)",
	"NEXT  ▶": "下一步  ▶",
	# Pre-race setup (car & tyres)
	"PRE-RACE SETUP": "賽前設定",
	"TYRES": "輪胎配方",
	"NO 3D MODEL": "沒有 3D 模型",
	"LOADING 3D MODEL…": "3D 模型載入中…",
	"DRAG TO ROTATE": "拖曳旋轉",
	"◀  BACK": "◀  返回",
	"↑↓ CAR · ←→ TYRES · X DRIVETRAIN · ENTER / A NEXT · ESC / B BACK · F2 LANGUAGE":
		"↑↓ 選車 · ←→ 輪胎 · X 驅動方式 · ENTER / A 下一步 · ESC / B 返回 · F2 語言",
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
	"Strongest power unit, gives a little away in fast corners": "動力最強、直線快，高速彎稍慢",
	"Sharp chassis and strong launches, down on power": "底盤靈敏、起步快，但動力不足",
	"Fastest overall: strong everywhere, forgiving on the limit": "整體最快：沒有弱項，極限邊緣也好控制",
	"New power unit: short on power and downforce": "全新動力單元：動力與下壓力都落後",
	"Superb in fast corners, but draggy and on a knife edge": "高速彎極強，但風阻大、操控像走在刀鋒上",
	# Race settings
	"RACE SETTINGS": "比賽設定",
	"OPPONENTS": "AI 車手",
	"LAPS": "圈數",
	"AI LEVEL": "AI 難度",
	"STARTING POSITION": "起跑位置",
	"CAR CONTACT": "車輛碰撞",
	"CRASH DAMAGE": "撞車損傷",
	"FRONT WING BROKEN": "前翼撞壞了",
	"REAR WING BROKEN": "尾翼撞壞了",
	"SUSPENSION BROKEN": "懸吊撞壞了",
	"%s · reset the car to repair it": "%s，重置車輛就會修好",
	"STRAIGHT MODE": "直線模式",
	"STRAIGHT MODE: %s": "直線模式：%s",
	"SPACE": "空白鍵",
	"AUTOMATIC": "自動",
	"BUTTON": "按鍵",
	"DRIVER NAME": "車手名稱",
	"ENTER A NAME": "輸入名稱",
	"NONE": "無",
	"UNLIMITED": "不限",
	"ROOKIE": "新手",
	"AMATEUR": "一般",
	"PRO": "職業",
	"ELITE": "頂尖",
	"POLE POSITION": "桿位",
	"MIDFIELD": "中段",
	"BACK OF THE GRID": "最後一位",
	"RANDOM": "隨機",
	"FREE PRACTICE": "自由練習",
	"%d CARS": "%d 台車",
	"%d LAPS": "%d 圈",
	"UNLIMITED LAPS": "不限圈數",
	"Drive alone for as long as you like. Lap times are recorded.": "自己一個人開，不限時間，會記錄圈速。",
	"No finish line: race until you leave from the pause menu.": "沒有終點，從暫停選單離開才結束。",
	"No opponents: a timed run over the set number of laps.": "沒有對手，跑完設定的圈數並計算總時間。",
	"The first car to complete the laps wins. Everyone else finishes the next time they cross the line.":
		"最先跑完圈數的人獲勝，其他車在下一次通過終點線時完賽。",
	"↑↓ SELECT · ←→ CHANGE · ENTER / A START · ESC / B BACK · F2 LANGUAGE":
		"↑↓ 選擇 · ←→ 調整 · ENTER / A 開始 · ESC / B 返回 · F2 語言",
	# Race standings & results
	"RACE": "正賽",
	" · LAP %d/%d": " · 第 %d/%d 圈",
	"YOU": "你",
	"LEADER": "領先",
	"FIN": "完賽",
	"+%d LAP": "+%d 圈",
	"FINAL LAP": "最後一圈",
	"FINISH · P%d": "完賽 · 第 %d 名",
	"YOU FINISHED P%d": "你獲得第 %d 名",
	"RACE FINISHED": "比賽結束",
	"POS": "名次",
	"DRIVER": "車手",
	"CAR": "車款",
	"TIME": "時間",
	"BEST LAP": "最快圈",
	"ON TRACK": "比賽中",
	"+%d s": "+%d 秒",
	"LIMITS %d/%d": "出界 %d/%d",
	"RACE AGAIN": "再比一場",
	"←→ SELECT · ENTER CONFIRM · CLICK OR TAP": "←→ 選擇 · ENTER 確定 · 也可以直接點選",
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
	"VOLUME": "音量",
	"GRAPHICS: %s": "畫質：%s",
	"LOW": "低",
	"BALANCED": "中",
	"HIGH": "高",
	"Graphics lowered to %s for a smoother frame rate": "為了讓畫面順暢，畫質已降為「%s」",
	# Pause menu (ESC)
	"RESUME": "繼續比賽",
	"RESTART RACE": "重新開始",
	"RESET CAR": "重置車輛",
	"CHANGE CAR / TYRES": "更換車輛 / 輪胎",
	"MAIN MENU": "返回主選單",
	"↑↓ SELECT · ENTER CONFIRM · ESC RESUME · CLICK OR TAP": "↑↓ 選擇 · ENTER 確定 · ESC 繼續 · 也可直接點選",
	"D-PAD SELECT · A CONFIRM · B / %s RESUME": "十字鍵選擇 · A 確定 · B / %s 繼續",
	"AUTO": "自排",
	"MANUAL": "手排",
	"CHASE": "追尾",
	"COCKPIT": "駕駛艙",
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
	"START / FINISH": "起點 / 終點",
	"T%d  TURN %d": "T%d  第 %d 彎",
	"STRAIGHT": "直線",
	"OFF": "關",
	"BIAS": "煞車配比",
	"BATT": "電量",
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
	# Controllers / wheel (F3)
	"WHEEL": "方向盤",
	"CONTROLLERS": "控制器設定",
	"CONTROLLERS  F3": "控制器  F3",
	"Controllers": "控制器",
	"No gamepad or wheel connected (keyboard only)": "沒有連接手把或方向盤（僅鍵盤）",
	"ACTIVE INPUT  %s": "目前輸入  %s",
	"WHEEL ROTATION (G HUB / HARDWARE)": "方向盤硬體角度（G HUB 設定）",
	"STEERING LOCK (IN GAME)": "遊戲內轉向角度",
	"INVERT STEERING": "轉向反向",
	"GAMEPAD RUMBLE": "手把震動",
	"ON": "開",
	"CALIBRATE WHEEL": "校正方向盤",
	"SET #%d AS GAMEPAD": "把 #%d 當成手把",
	"SET #%d AS WHEEL": "把 #%d 當成方向盤",
	"CLOSE": "關閉",
	"ESC / F3  CLOSE   ·   ENTER  SKIP OPTIONAL STEP   ·   F2  中文 / EN": "ESC / F3  關閉   ·   ENTER  略過可選步驟   ·   F2  中文 / EN",
	"No wheel found": "找不到方向盤",
	"Connect the wheel (USB), wait a second, then try again.": "請接上方向盤（USB），稍等一下再試一次。",
	"Wheel ready": "方向盤已就緒",
	"Wheel detected · pedals not calibrated": "偵測到方向盤 · 踏板尚未校正",
	"Steering works right away. Calibrate once so the game learns your pedals and paddles; it is saved for next time.":
		"轉向可直接使用。校正一次讓遊戲認得踏板與撥片，設定會保存到下次。",
	"Gamepad & keyboard": "手把與鍵盤",
	"Gamepads work without setup. For a wheel (e.g. Logitech G923), plug it in and press CALIBRATE WHEEL.":
		"手把不需設定即可使用。方向盤（例如 Logitech G923）請接上後按「校正方向盤」。",
	"1 · Turn the wheel to the RIGHT (about 90°) and hold": "1 · 把方向盤向右轉（約 90°）並停住",
	"Keep your feet off the pedals.": "腳先不要踩踏板。",
	"2 · Return the wheel to CENTER and let go": "2 · 把方向盤轉回正中並放手",
	"3 · Press the %s pedal all the way down and hold": "3 · 把%s踏板踩到底並停住",
	"3 · Release the %s pedal": "3 · 放開%s踏板",
	"THROTTLE": "油門",
	"BRAKE": "煞車",
	"CLUTCH": "離合器",
	"STEER": "轉向",
	"No clutch pedal? Press ENTER to skip.": "沒有離合器踏板？按 ENTER 略過。",
	"4 · %s": "4 · %s",
	"Pull the RIGHT paddle (shift up)": "撥右側換檔撥片（升檔）",
	"Pull the LEFT paddle (shift down)": "撥左側換檔撥片（降檔）",
	"Press the button for OVERTAKE MODE": "按下要用來啟動「超車模式」的按鈕",
	"Press the button for STRAIGHT MODE": "按下要用來切換「直線模式」的按鈕",
	"Press the button for CAMERA": "按下要用來切換「視角」的按鈕",
	"Press the button for RESET CAR": "按下要用來「重置車輛」的按鈕",
	"Press the button for PAUSE": "按下要用來「暫停」的按鈕",
	"Press ENTER to skip.": "按 ENTER 略過。",
	"Calibration saved ✓": "校正已儲存 ✓",
	"Tip: G923 hardware rotation is 900° by default. Set STEERING LOCK to taste (an F1 car is about 360°).":
		"提示：G923 硬體角度預設 900°。遊戲內轉向角度可自行調整（F1 實車約 360°）。",
	"Shift": "換檔",
	"PADDLES": "撥片",
	"Wheel detected · press F3 to calibrate pedals": "偵測到方向盤 · 按 F3 校正踏板",
	# Gamepad buttons (F3)
	"GAMEPAD BUTTONS": "手把按鍵",
	"Throttle": "油門",
	"Brake / reverse": "煞車 / 倒車",
	"Steer left": "左轉",
	"Steer right": "右轉",
	"Shift up": "升檔",
	"Shift down": "降檔",
	"Overtake mode (hold)": "超車模式（按住）",
	"Straight mode": "直線模式",
	"Auto / manual gearbox": "自排 / 手排",
	"Change camera": "切換視角",
	"Reset car": "重置車輛",
	"RWD / AWD": "後驅 / 四驅",
	"Braking line": "煞車參考線",
	"Show / hide HUD": "顯示 / 隱藏 HUD",
	"Electronics: next tab": "電子設定：下一頁",
	"Electronics: value −": "電子設定：數值 −",
	"Electronics: value +": "電子設定：數值 +",
	"LS PRESS": "按下左搖桿",
	"RS PRESS": "按下右搖桿",
	"D-PAD ↑": "十字鍵 ↑",
	"D-PAD ↓": "十字鍵 ↓",
	"D-PAD ←": "十字鍵 ←",
	"D-PAD →": "十字鍵 →",
	"L STICK ↑": "左搖桿 ↑",
	"L STICK ↓": "左搖桿 ↓",
	"L STICK ←": "左搖桿 ←",
	"L STICK →": "左搖桿 →",
	"R STICK ↑": "右搖桿 ↑",
	"R STICK ↓": "右搖桿 ↓",
	"R STICK ←": "右搖桿 ←",
	"R STICK →": "右搖桿 →",
	"RESTORE DEFAULTS": "恢復預設",
	"DONE": "完成",
	"MENUS ALWAYS USE D-PAD / STICK, A AND B   ·   ESC / B  BACK": "選單固定用十字鍵 / 搖桿、A 和 B   ·   ESC / B  返回",
	"No gamepad connected": "沒有連接手把",
	"Connect a gamepad, then choose the action again.": "請接上手把，再選一次要更改的動作。",
	"These are the current buttons. Connect a gamepad to change them.": "這是目前的按鍵對應，接上手把後即可更改。",
	"Choose an action to change its button": "選擇要更改按鍵的動作",
	"Hold any button to see which action it controls.": "按住手把任一按鍵，可看到它對應的動作。",
	"Press the new button for: %s": "請按下新的按鍵：%s",
	"Buttons, triggers and sticks all work. ESC cancels, DELETE clears (%d s)": "按鍵、扳機、搖桿都可以。ESC 取消，DELETE 清除（%d 秒）",
	"Saved.": "已儲存。",
	"Saved. %s used it before and is now: %s": "已儲存。原本使用這個鍵的「%s」改為：%s",
	# Toasts
	"Camera: %s": "視角：%s",
	"Drivetrain: %s": "驅動：%s",
	"Drivetrain: %s (lap invalidated)": "驅動：%s（本圈不計）",
	"Gearbox: %s": "變速箱：%s",
	"Braking line: %s": "煞車參考線：%s",
	"Car reset (lap invalidated)": "車輛已重置（本圈不計）",
	"Track limits (lap invalidated)": "四輪超出賽道（本圈不計）",
	"Track limits %d/%d (lap invalidated)": "四輪超出賽道 %d/%d（本圈不計）",
	"WARNING · Track limits %d/%d · next time +%d s": "警告 · 四輪超出賽道 %d/%d · 再一次加罰 %d 秒",
	"Track limits: +%d s penalty (total +%d s)": "四輪超出賽道：加罰 %d 秒（共 +%d 秒）",
	"Language: English": "語言：中文",
	# Touch controls (iPad)
	"◀  STEER  ▶": "◀  轉向  ▶",
	"CAM": "視角",
	"RESET": "重置",
}

var lang := EN


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := ConfigFile.new()
	if cfg.load(SaveFolder.file(SAVE_FILE)) == OK:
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
	cfg.load(SaveFolder.file(SAVE_FILE))
	cfg.set_value("general", "language", lang)
	cfg.save(SaveFolder.file(SAVE_FILE))
	UiStyle.update_language()
	changed.emit(lang)


func toggle() -> void:
	set_language(EN if lang == ZH_TW else ZH_TW)
