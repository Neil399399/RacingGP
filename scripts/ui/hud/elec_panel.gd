class_name HudElecPanel
extends Control
## 右下電子設定面板：TC（牽引力控制）、BIAS（煞車平衡）、DZ（轉向死區）。
## 煞車平衡在每一頁的底部都看得到。Tab 切換分頁，[ ] 或 -/= 調整（手把：按右搖桿切換，十字鍵上下調整）。

var car: CarController
var tab := 0
const TABS := ["TC", "BIAS", "DZ"]
const TITLES := ["TRACTION CONTROL", "BRAKE BIAS", "STEER DEADZONE"]

const W := 440.0
const H := 262.0


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


func next_tab() -> void:
	tab = (tab + 1) % TABS.size()


func adjust(dir: int) -> String:
	match tab:
		0:
			car.set_tc_level(car.tc_level + dir)
		1:
			car.set_brake_bias(car.setup.brake_bias_front + dir * 0.01)
		2:
			InputSetup.set_steer_deadzone(InputSetup.settings.steer_deadzone + dir * 0.01)
	return "%s %s" % [TABS[tab], _value_text()]


func _process(_d: float) -> void:
	queue_redraw()


func _value_text() -> String:
	match tab:
		0:
			return I18n.t("OFF") if car.tc_level == 0 else str(car.tc_level)
		1:
			return "%d" % int(round(car.setup.brake_bias_front * 100.0))
	return "%.2f" % InputSetup.settings.steer_deadzone


func _fraction() -> float:
	match tab:
		0:
			return float(car.tc_level) / CarController.TC_MAX
		1:
			return inverse_lerp(0.45, 0.7, car.setup.brake_bias_front)
	return InputSetup.settings.steer_deadzone / 0.5


func _draw() -> void:
	if car == null:
		return
	var disp := UiStyle.display()
	var mono := UiStyle.mono()
	var wide := UiStyle.mono_wide()
	UiStyle.draw_round_rect(self, Rect2(0, 0, W, H), UiStyle.PANEL, 20, UiStyle.LINE)
	# 分頁
	var x := 16.0
	for i in TABS.size():
		var tw := 84.0
		var r := Rect2(x, 16, tw, 32)
		if i == tab:
			UiStyle.draw_round_rect(self, r, UiStyle.TEXT, 16)
		else:
			UiStyle.draw_round_rect(self, r, Color(1, 1, 1, 0.05), 16)
		draw_string(wide, Vector2(r.position.x, r.position.y + 21), TABS[i], HORIZONTAL_ALIGNMENT_CENTER, tw, 13, UiStyle.BG if i == tab else UiStyle.TEXT_DIM)
		x += tw + 8.0
	draw_string(wide, Vector2(W - 20 - (80), 37), "TAB", HORIZONTAL_ALIGNMENT_RIGHT, 80, 12, UiStyle.TEXT_FAINT)

	# 內卡
	var card := Rect2(16, 62, W - 32, 150)
	UiStyle.draw_round_rect(self, card, Color(0, 0, 0, 0.35), 16, UiStyle.LINE)
	draw_string(wide, card.position + Vector2(18, 30), I18n.t(TITLES[tab]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiStyle.TEXT)
	var range_txt := I18n.f("OF %d", CarController.TC_MAX) if tab == 0 else (I18n.t("FRONT %") if tab == 1 else "0 - 0.50")
	draw_string(wide, card.position + Vector2(card.size.x - 18 - (200), 30), range_txt, HORIZONTAL_ALIGNMENT_RIGHT, 200, 12, UiStyle.TEXT_DIM)
	var cy := card.position.y + 82
	for k in 2:
		var cx := card.position.x + (36.0 if k == 0 else card.size.x - 36.0)
		draw_arc(Vector2(cx, cy), 20, 0, TAU, 28, Color(1, 1, 1, 0.3), 1.5, true)
		draw_string(mono, Vector2(cx - 20, cy + 8), "−" if k == 0 else "+", HORIZONTAL_ALIGNMENT_CENTER, 40, 22, UiStyle.TEXT)
	draw_string(disp, Vector2(card.position.x, cy + 22), _value_text(), HORIZONTAL_ALIGNMENT_CENTER, card.size.x, 58, UiStyle.TEXT)
	# 段落條
	var segs := 10
	var frac := _fraction()
	var sw := (card.size.x - 36.0 - (segs - 1) * 6.0) / segs
	for i in segs:
		var on := float(i) < frac * segs - 0.001
		UiStyle.draw_round_rect(self, Rect2(card.position.x + 18 + i * (sw + 6.0), card.end.y - 20, sw, 5), UiStyle.TEXT if on else Color(1, 1, 1, 0.1), 3)
	# 底部資訊
	var foot := ""
	var foot_val := ""
	match tab:
		0:
			foot = I18n.t("CUT")
			foot_val = "%d%%" % int(round(car.tc_cut * 100.0))
		1:
			foot = I18n.t("REAR")
			foot_val = "%d%%" % int(round((1.0 - car.setup.brake_bias_front) * 100.0))
		2:
			foot = I18n.t("INPUT")
			foot_val = I18n.t(InputSetup.device_label())
	draw_string(wide, Vector2(26, H - 20), foot, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiStyle.TEXT_DIM)
	# 煞車配比一直顯示在右邊；切到 BIAS 分頁時大字就是它，不重複
	var foot_w := W - 52.0
	if tab != 1:
		foot_w = 180.0
		draw_string(wide, Vector2(W * 0.5 + 14.0, H - 20), I18n.t("BIAS"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiStyle.TEXT_DIM)
		draw_string(mono, Vector2(W - 126.0, H - 20), "%d%%" % int(round(car.setup.brake_bias_front * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, 100, 14, UiStyle.TEXT)
	draw_string(mono, Vector2(26, H - 20), foot_val, HORIZONTAL_ALIGNMENT_RIGHT, foot_w, 14, UiStyle.ACCENT if tab == 0 and car.tc_cut > 0.03 else UiStyle.TEXT)
