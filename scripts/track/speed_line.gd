class_name SpeedLine
extends MeshInstance3D
## 賽道上的煞車參考線（虛線），畫在賽車線（外、內、外的建議走線）上，依目前車速即時變色：
## 綠 = 以目前車速過得去，黃 = 接近極限，紅 = 太快，到那裡之前必須減速。
##
## 每 STEP 公尺一個取樣點，先由賽車線的半徑、側傾與車輛的抓地力 / 下壓力算出過彎極速，
## 再從彎道往回推「現在開始煞車還來得及」的速度，得到每點的安全速度。
## 上色在 speed_line.gdshader 做，每幀只需要更新車速與輪胎狀態。

const STEP := 2.0
## 曲率看前後各幾個取樣點（8 m，和 RaceLine 相同）
const CURVE_REACH := 4
const HALF_WIDTH := 0.4
## 每 3 段（6 m）畫 2 段
const DASH := 3
const G := 9.81
## 沒有彎道限制時的安全速度（m/s），高於任何車款的極速
const NO_LIMIT := 130.0
## 過彎 / 煞車時算進多少理論抓地力（留給轉向修正與反應時間）
const CORNER_USE := 0.9
const BRAKE_USE := 0.8
## 坡頂的弧度看前後各幾公尺的坡度變化
const CREST_REACH := 12.0
## 輪胎狀態（溫度 × 磨耗）最差時的抓地力倍率；安全速度在這個值與 1.0 之間內插
const GRIP_LOW := 0.75

var _curvature := PackedFloat32Array()
## 下坡為正（sin）
var _downhill := PackedFloat32Array()
var _bank_sin := PackedFloat32Array()
## 每個取樣點的安全速度（m/s）：抓地力 GRIP_LOW 時、1.0 時
var _safe_low := PackedFloat32Array()
var _safe_high := PackedFloat32Array()
var _mat: ShaderMaterial


func build(geo: TrackGeometry) -> void:
	name = "SpeedLine"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var n := int(geo.length / STEP)
	if n < 10:
		return
	for arr: PackedFloat32Array in [_curvature, _downhill, _bank_sin]:
		arr.resize(n)
	var frames: Array[Transform3D] = []
	var path := PackedVector2Array()
	for i in n:
		var f := geo.transform_at_progress(i * STEP, geo.racing_line_at(i * STEP).x, Track.ROAD_TOP + 0.012)
		frames.append(f)
		path.append(Vector2(f.origin.x, f.origin.z))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var p := i * STEP
		var a := frames[i]
		var b := frames[(i + 1) % n]
		_curvature[i] = absf(TrackGeometry.path_curvature(path, i, CURVE_REACH))
		_downhill[i] = (a.origin.y - b.origin.y) / STEP
		_bank_sin[i] = sin(absf(geo.bank_at(p)))
		if i % DASH == DASH - 1:
			continue
		var ra := a.basis.x * HALF_WIDTH
		var rb := b.basis.x * HALF_WIDTH
		st.set_uv(Vector2(i, 0.0))
		for v: Vector3 in [a.origin - ra, b.origin - rb, b.origin + rb, a.origin - ra, b.origin + rb, a.origin + ra]:
			st.add_vertex(v)
	mesh = st.commit()
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://resources/shaders/speed_line.gdshader")
	mesh.surface_set_material(0, _mat)
	set_car(CarSetup.new(), 1.0)


## 依車款與輪胎配方重算每一點的安全速度。
func set_car(setup: CarSetup, tyre_grip_coef: float) -> void:
	if _mat == null:
		return
	var mu := base_mu(setup, tyre_grip_coef)
	_safe_low = solve(_curvature, _downhill, _bank_sin, STEP, setup, mu * GRIP_LOW)
	_safe_high = solve(_curvature, _downhill, _bank_sin, STEP, setup, mu)
	var n := _safe_high.size()
	var data := PackedFloat32Array()
	data.resize(n * 2)
	for i in n:
		data[i * 2] = _safe_low[i]
		data[i * 2 + 1] = _safe_high[i]
	var img := Image.create_from_data(n, 1, false, Image.FORMAT_RGF, data.to_byte_array())
	_mat.set_shader_parameter(&"safe_speed", ImageTexture.create_from_image(img))


## 每幀呼叫：車速（m/s）與輪胎狀態倍率（1.0 = 最佳）。
func update_car(speed: float, tyre_condition: float) -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter(&"car_speed", maxf(speed, 0.0))
	_mat.set_shader_parameter(&"grip_blend", grip_blend(tyre_condition))


## 進度 progress（公尺）處的安全速度（m/s）；車速高於它時該處的線是紅色。
func safe_speed_at(progress: float, tyre_condition := 1.0) -> float:
	var n := _safe_high.size()
	if n == 0:
		return NO_LIMIT
	var i := posmod(int(progress / STEP), n)
	return lerpf(_safe_low[i], _safe_high[i], grip_blend(tyre_condition))


static func base_mu(setup: CarSetup, tyre_grip_coef: float) -> float:
	return setup.tyre_grip * tyre_grip_coef * minf(setup.front_grip_scale, setup.rear_grip_scale)


## 輪胎狀態 → 在 GRIP_LOW 與 1.0 兩組安全速度之間的內插比例。
static func grip_blend(tyre_condition: float) -> float:
	return clampf(inverse_lerp(GRIP_LOW, 1.0, tyre_condition), 0.0, 1.0)


## 閉合路線上每點的安全速度（m/s）。curvature 為曲率絕對值、downhill 下坡為正、
## bank_sin 為側傾的 sin，三者每 step 公尺一個。AI 的賽車線（RaceLine）也用這個計算。
static func solve(curvature: PackedFloat32Array, downhill: PackedFloat32Array, bank_sin: PackedFloat32Array, step: float,
		setup: CarSetup, mu: float) -> PackedFloat32Array:
	var n := curvature.size()
	var aero := setup.downforce_coef / setup.mass
	var drag := setup.drag_coef / setup.mass
	var v := PackedFloat32Array()
	v.resize(n)
	# 每 (m/s)² 增加多少垂直加速度：下壓力，減掉越過坡頂時車子變輕的部分（只算變輕，壓縮時不多算）
	var load_gain := PackedFloat32Array()
	load_gain.resize(n)
	var reach := maxi(1, roundi(CREST_REACH / step))
	for i in n:
		var crest := (downhill[(i + reach) % n] - downhill[posmod(i - reach, n)]) / (2.0 * reach * step)
		load_gain[i] = aero - maxf(crest, 0.0)
	# 過彎極速：v²·κ = μ(g + load_gain·v²) + g·sin(側傾)
	for i in n:
		var room := curvature[i] - CORNER_USE * mu * load_gain[i]
		v[i] = NO_LIMIT
		if room > 0.0:
			v[i] = minf(NO_LIMIT, sqrt((CORNER_USE * mu + bank_sin[i]) * G / room))
	# 從後往前推煞車；跑兩圈處理閉合
	for k in 2 * n:
		var i := n - 1 - (k % n)
		var next := v[(i + 1) % n]
		if v[i] <= next:
			continue
		var v2 := next * next
		var grip := maxf(mu * (G + load_gain[i] * v2), 0.1)
		# 摩擦圓：過彎用掉的抓地力不能拿來煞車
		var lat := clampf((v2 * curvature[i] - G * bank_sin[i]) / grip, 0.0, 1.0)
		var dec := minf(grip * sqrt(1.0 - lat * lat), setup.max_brake_force / setup.mass) * BRAKE_USE
		dec = maxf(1.0, dec + drag * v2 - G * downhill[i])
		v[i] = minf(v[i], sqrt(v2 + 2.0 * dec * step))
	return v
