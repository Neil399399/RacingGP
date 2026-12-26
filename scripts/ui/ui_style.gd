class_name UiStyle
## 共用的介面風格：深色圓角面板、單一主色、等寬數字。
## 字型：Saira ExtraBold Italic（標題 / 大數字）與 JetBrains Mono Bold（標籤 / 計時），皆為 OFL 授權。
## 中文字會自動退回系統字型。

const BG := Color("0c0b0a")
const PANEL := Color(0.1, 0.09, 0.08, 0.9)
const PANEL_SOLID := Color("1b1815")
const PANEL_INNER := Color(1, 1, 1, 0.06)
const LINE := Color(1, 1, 1, 0.1)
const TEXT := Color("f5f7fa")
const TEXT_DIM := Color(0.96, 0.97, 0.98, 0.5)
const TEXT_FAINT := Color(0.96, 0.97, 0.98, 0.28)
const ACCENT := Color("ff7a1a")            ## 主色：選取、主按鈕、標誌
const ON_ACCENT := Color("140a02")         ## 主色上的文字
const INFO := Color("4db5ff")              ## 次要強調：轉向、換檔提示
const RED := Color("ff2a3c")
const GOOD := Color("4db5ff")              ## 較快 / 油門
const NORMAL := Color("e8ecf2")            ## 正常範圍：低轉速、工作胎溫
const PURPLE := Color("b45cff")
const YELLOW := Color("ffd400")
const BATTERY := Color("39ff14")           ## 超車模式的電量；介面裡只有這裡用綠色
## S1 紅、S2 藍、S3 黃（同 F1 轉播的分段配色）
const SECTOR_COLORS := [Color("ff2a3c"), Color("2f80ff"), Color("ffd92e")]

const DISPLAY_FONT_PATH := "res://ui/fonts/Saira-ExtraBoldItalic.ttf"
const MONO_FONT_PATH := "res://ui/fonts/JetBrainsMono-Bold.ttf"

static var _display: Font
static var _mono: Font
static var _mono_wide: Font
static var _body: Font


static func _with_fallback(path: String) -> FontFile:
	var f := load(path) as FontFile
	f = f.duplicate() as FontFile
	f.fallbacks = [body()]
	return f


## 一般文字（系統字型，含中文）。
static func body() -> Font:
	if _body == null:
		var sf := SystemFont.new()
		sf.font_names = PackedStringArray(["Microsoft JhengHei UI", "Microsoft JhengHei", "PingFang TC", "Noto Sans CJK TC", "Noto Sans TC", "Segoe UI", "Helvetica Neue", "sans-serif"])
		sf.font_weight = 600
		_body = sf
	return _body


static func display() -> Font:
	if _display == null:
		_display = _with_fallback(DISPLAY_FONT_PATH)
	return _display


static func mono() -> Font:
	if _mono == null:
		_mono = _with_fallback(MONO_FONT_PATH)
	return _mono


## 字距加寬的等寬字（小標籤用，例如 "SECTOR 1"）。
static func mono_wide() -> Font:
	if _mono_wide == null:
		var fv := FontVariation.new()
		fv.base_font = mono()
		fv.spacing_glyph = 1 if I18n.is_zh() else 3
		_mono_wide = fv
	return _mono_wide


## 中文字距不需要拉那麼開。
static func update_language() -> void:
	if _mono_wide:
		(_mono_wide as FontVariation).spacing_glyph = 1 if I18n.is_zh() else 3


static func panel(radius := 18, color := PANEL, border := true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 8
	if border:
		sb.set_border_width_all(1)
		sb.border_color = LINE
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 12
	sb.anti_aliasing = true
	return sb


static func label(text: String, font: Font, size: int, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override(&"font", font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func fmt_time(t: float) -> String:
	if t == INF or t <= 0.0:
		return "-:--.---"
	var m := int(t / 60.0)
	return "%d:%06.3f" % [m, fmod(t, 60.0)]


static func fmt_delta(d: float) -> String:
	if is_nan(d) or absf(d) > 99.0:
		return "--.---"
	return "%s%.3f" % ["+" if d >= 0.0 else "-", absf(d)]


## 在 CanvasItem 上畫圓角矩形（用 StyleBoxFlat，自訂 _draw 元件共用）。
## StyleBox 依參數快取，避免每幀配置記憶體。
static var _box_cache := {}


static func draw_round_rect(ci: CanvasItem, rect: Rect2, color: Color, radius := 10, border := Color(0, 0, 0, 0)) -> void:
	var key := [color, radius, border]
	var sb: StyleBoxFlat = _box_cache.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(radius)
		sb.corner_detail = 6
		sb.anti_aliasing = true
		if border.a > 0.0:
			sb.set_border_width_all(1)
			sb.border_color = border
		_box_cache[key] = sb
	ci.draw_style_box(sb, rect)


## 次要按鈕（例如「返回」）：深色底、白字，跟主色按鈕區分。
static func make_secondary(b: Button) -> void:
	var sb := panel(14, Color(1, 1, 1, 0.06))
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	for st in [&"normal", &"hover", &"pressed", &"focus"]:
		b.add_theme_stylebox_override(st, sb)
	for c in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		b.add_theme_color_override(c, TEXT)


## 選單用的 Theme（深色卡片、主色選取、主色主按鈕）。
static func menu_theme() -> Theme:
	var th := Theme.new()
	th.default_font = body()
	th.default_font_size = 20
	var list_bg := panel(18, PANEL_SOLID)
	list_bg.content_margin_left = 10
	list_bg.content_margin_right = 10
	list_bg.content_margin_top = 10
	list_bg.content_margin_bottom = 10
	th.set_stylebox(&"panel", &"ItemList", list_bg)
	th.set_stylebox(&"focus", &"ItemList", StyleBoxEmpty.new())
	var sel := StyleBoxFlat.new()
	sel.bg_color = ACCENT
	sel.set_corner_radius_all(10)
	th.set_stylebox(&"selected", &"ItemList", sel)
	th.set_stylebox(&"selected_focus", &"ItemList", sel)
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(1, 1, 1, 0.06)
	hov.set_corner_radius_all(10)
	th.set_stylebox(&"hovered", &"ItemList", hov)
	th.set_stylebox(&"hovered_selected", &"ItemList", sel)
	th.set_stylebox(&"hovered_selected_focus", &"ItemList", sel)
	th.set_stylebox(&"cursor", &"ItemList", StyleBoxEmpty.new())
	th.set_stylebox(&"cursor_unfocused", &"ItemList", StyleBoxEmpty.new())
	th.set_color(&"font_color", &"ItemList", TEXT_DIM)
	th.set_color(&"font_hovered_color", &"ItemList", TEXT)
	th.set_color(&"font_selected_color", &"ItemList", ON_ACCENT)
	th.set_color(&"font_hovered_selected_color", &"ItemList", ON_ACCENT)
	th.set_constant(&"v_separation", &"ItemList", 12)
	th.set_constant(&"h_separation", &"ItemList", 12)
	th.set_font_size(&"font_size", &"ItemList", 20)
	th.set_color(&"guide_color", &"ItemList", Color(0, 0, 0, 0))

	var btn := StyleBoxFlat.new()
	btn.bg_color = ACCENT
	btn.set_corner_radius_all(14)
	btn.content_margin_left = 24
	btn.content_margin_right = 24
	var btn_hover := btn.duplicate() as StyleBoxFlat
	btn_hover.bg_color = ACCENT.lightened(0.25)
	th.set_stylebox(&"normal", &"Button", btn)
	th.set_stylebox(&"hover", &"Button", btn_hover)
	th.set_stylebox(&"pressed", &"Button", btn_hover)
	th.set_stylebox(&"focus", &"Button", StyleBoxEmpty.new())
	th.set_color(&"font_color", &"Button", ON_ACCENT)
	th.set_color(&"font_hover_color", &"Button", ON_ACCENT)
	th.set_color(&"font_pressed_color", &"Button", ON_ACCENT)
	th.set_color(&"font_focus_color", &"Button", ON_ACCENT)
	th.set_font(&"font", &"Button", display())

	var opt := panel(14, Color(1, 1, 1, 0.06))
	opt.content_margin_left = 18
	opt.content_margin_right = 18
	for st in [&"normal", &"hover", &"pressed", &"focus"]:
		th.set_stylebox(st, &"OptionButton", opt)
	th.set_color(&"font_color", &"OptionButton", TEXT)
	th.set_color(&"font_hover_color", &"OptionButton", TEXT)
	th.set_color(&"font_focus_color", &"OptionButton", TEXT)
	return th
