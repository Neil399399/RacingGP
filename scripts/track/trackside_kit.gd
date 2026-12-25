@tool
class_name TracksideKit
extends RefCounted
## 賽道周邊物件的網格與材質（全部程序化產生，不依賴外部模型）：
## 看台、座椅、觀眾、樹木、城市大樓、旗幟，以及共用的網格工具。
## 擺放位置由 TrackEnvironment 決定；貼圖由 tools/make_trackside_textures.py 產生。

const TEX := "res://assets/textures/trackside/"
const PAINTED_MAT_PATH := "res://resources/materials/vertex_color.tres"
const FACADE_SHADER_PATH := "res://resources/shaders/facade.gdshader"
const FLAG_SHADER_PATH := "res://resources/shaders/flag.gdshader"
const FOLIAGE_SHADER_PATH := "res://resources/shaders/foliage.gdshader"
const FOLIAGE_HARD_EDGES_SHADER_PATH := "res://resources/shaders/foliage_hard_edges.gdshader"

## 廣告牌文字，順序 = ad_boards.png 的格子順序（改了要重跑貼圖工具）。
## 前 AD_GENERIC 個是虛構品牌，其餘是各賽道的地名（TrackDefinition.location 轉大寫）。
const AD_TEXTS: Array[String] = [
	"RACINGGP", "SLIPSTREAM ENERGY", "APEX HUNTER", "LATE BRAKE CLUB",
	"PADDOCK COFFEE", "BOX BOX BURGERS", "KERB & CO", "NORTHLINE AIR",
	"AUSTIN", "BAKU", "BARCELONA", "BUDAPEST", "JEDDAH", "LAS VEGAS", "LUSAIL", "MADRID",
	"MELBOURNE", "MEXICO CITY", "MIAMI", "MONACO", "MONTREAL", "MONZA", "SAKHIR", "SHANGHAI",
	"SILVERSTONE", "SINGAPORE", "SPA FRANCORCHAMPS", "SPIELBERG", "SUZUKA", "SÃO PAULO",
	"YAS MARINA", "ZANDVOORT",
]
const AD_GENERIC := 8
## 一塊廣告牌的長寬比（貼圖格子 1024 x 128）
const AD_ASPECT := 8.0

# 看台尺寸（公尺）：原點在前緣中央，+Z 往後，正面朝 -Z
const STAND_LENGTH := 40.0
const STAND_ROWS := 14
const STAND_RISE := 0.48
const STAND_RUN := 0.85
const STAND_BASE := 1.7
const STAND_DEPTH := 1.0 + STAND_ROWS * STAND_RUN
## 往地下延伸的深度，坡地上不會懸空
const STAND_FOOT := 6.0
const SEAT_PITCH := 0.55

enum Plant { BROADLEAF, TALL, CONIFER, PALM, SHRUB }


# ---------------------------------------------------------------- 材質

static func painted_material() -> Material:
	return load(PAINTED_MAT_PATH)


static func ad_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + "ad_boards.png")
	m.roughness = 0.45
	return m


static func fence_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + "chainlink.png")
	# 用混合而不是 alpha scissor：遠處 mipmap 會平均成淡淡的半透明，不會整片消失或閃爍
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.5
	return m


static func metal_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.metallic = 0.55
	m.roughness = 0.42
	return m


static func plain_material(double_sided := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.8
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func glass_material(night: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.28, 0.36, 0.42)
	m.metallic = 0.7
	m.roughness = 0.1
	if night:
		m.emission_enabled = true
		m.emission = Color(1.0, 0.82, 0.58)
		m.emission_energy_multiplier = 0.5
	return m


static func leaf_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(FOLIAGE_SHADER_PATH)
	m.set_shader_parameter(&"albedo_tex", load(TEX + "foliage.png"))
	return m


static func bark_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TEX + "bark.jpg")
	m.albedo_color = Color(0.72, 0.68, 0.64)
	m.roughness = 0.9
	return m


static func facade_material(night: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(FACADE_SHADER_PATH)
	m.set_shader_parameter(&"lit_ratio", 0.3 if night else 0.0)
	return m


static func flag_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(FLAG_SHADER_PATH)
	return m


## 第 index 塊廣告牌在貼圖中的範圍。
static func ad_uv(index: int) -> Rect2:
	var rows := ceili((AD_TEXTS.size() + 1) / 2.0)
	# 內縮一點，避免 mipmap 取到隔壁格
	return Rect2((index % 2) * 0.5 + 0.002, floorf(index / 2.0) / rows + 0.0015, 0.496, 1.0 / rows - 0.003)


## 方形標示牌：0 = 150 m、1 = 100 m、2 = 50 m。
static func sign_uv(index: int) -> Rect2:
	var rows := ceili((AD_TEXTS.size() + 1) / 2.0)
	return Rect2(0.5 + index / 16.0 + 0.001, (rows - 1.0) / rows + 0.001, 1.0 / 16.0 - 0.002, 1.0 / rows - 0.002)


# ---------------------------------------------------------------- 看台

## 看台本體：表面 0 = 混凝土 / 鋼構，表面 1 = 前緣廣告牌。ads = 5 塊廣告牌的編號。
static func grandstand_mesh(ads: Array[int]) -> ArrayMesh:
	var st := _begin_flat()
	var concrete := Color(0.7, 0.7, 0.68)
	var steel := Color(0.88, 0.89, 0.9)
	for t in STAND_ROWS:
		var top := STAND_BASE + t * STAND_RISE
		box(st, Vector3(0, (top - STAND_FOOT) * 0.5, 0.6 + (t + 0.5) * STAND_RUN), Vector3(STAND_LENGTH, top + STAND_FOOT, STAND_RUN), concrete)
	var top_y := STAND_BASE + (STAND_ROWS - 1) * STAND_RISE
	# 前緣矮牆、背牆
	box(st, Vector3(0, (STAND_BASE + 0.7 - STAND_FOOT) * 0.5, 0.3), Vector3(STAND_LENGTH, STAND_BASE + 0.7 + STAND_FOOT, 0.6), Color(0.86, 0.86, 0.85))
	box(st, Vector3(0, (top_y + 1.6 - STAND_FOOT) * 0.5, STAND_DEPTH - 0.1), Vector3(STAND_LENGTH, top_y + 1.6 + STAND_FOOT, 0.3), steel)
	# 屋頂：前高後低的懸臂頂棚，柱子只在後方，不擋視線
	var roof_c := Vector3(0, top_y + 5.6, STAND_DEPTH - 5.2)
	var tilt := Basis(Vector3.RIGHT, 0.1)
	box_basis(st, roof_c, Vector3(STAND_LENGTH + 1.6, 0.18, 12.4), tilt, Color(0.93, 0.94, 0.95))
	box_basis(st, roof_c + tilt * Vector3(0, -0.12, -6.15), Vector3(STAND_LENGTH + 1.6, 0.55, 0.14), tilt, Color(0.1, 0.12, 0.16))
	for k in 5:
		var x := (k - 2) * STAND_LENGTH * 0.24
		box(st, Vector3(x, (roof_c.y - STAND_FOOT) * 0.5, STAND_DEPTH + 0.3), Vector3(0.35, roof_c.y + STAND_FOOT - 0.6, 0.35), steel)
		box_basis(st, roof_c + tilt * Vector3(x, -0.35, 0.0), Vector3(0.22, 0.5, 11.8), tilt, steel)
		# 斜撐
		var brace := Basis(Vector3.RIGHT, 0.62)
		box_basis(st, Vector3(x, roof_c.y - 1.9, STAND_DEPTH - 1.9), Vector3(0.2, 0.2, 5.4), brace, steel)
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, painted_material())
	var ad := _begin_flat()
	var w := STAND_LENGTH / ads.size()
	for k in ads.size():
		var x := -STAND_LENGTH * 0.5 + k * w
		# 從 -Z 側看過來，+X 在左邊
		quad_uv(ad, Vector3(x + w, 0.7, -0.02), Vector3(x, 0.7, -0.02), Vector3(x, 2.0, -0.02), Vector3(x + w, 2.0, -0.02), ad_uv(ads[k]), Vector3.FORWARD)
	ad.generate_normals()
	ad.commit(mesh)
	mesh.surface_set_material(1, ad_material())
	return mesh


## 座椅位置（看台局部座標），走道留空。
static func seat_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := int(STAND_LENGTH / SEAT_PITCH)
	for t in STAND_ROWS:
		for i in n:
			var x := -STAND_LENGTH * 0.5 + (i + 0.5) * SEAT_PITCH
			if absf(fposmod(x + 5.0, 10.0) - 5.0) < 0.6 or absf(x) > STAND_LENGTH * 0.5 - 0.6:
				continue
			out.append(Vector3(x, STAND_BASE + t * STAND_RISE, 0.6 + (t + 0.62) * STAND_RUN))
	return out


static func seat_mesh() -> ArrayMesh:
	var st := _begin_flat()
	st.set_color(Color.WHITE)
	var w := 0.23
	quad_out(st, Vector3(-w, 0.4, -0.2), Vector3(w, 0.4, -0.2), Vector3(w, 0.38, 0.2), Vector3(-w, 0.38, 0.2), Vector3.UP)
	quad_out(st, Vector3(-w, 0.38, 0.2), Vector3(w, 0.38, 0.2), Vector3(w, 0.82, 0.27), Vector3(-w, 0.82, 0.27), Vector3.FORWARD)
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, plain_material(true))
	return mesh


## 坐著的觀眾：上衣用 instance 顏色（頂點色為白），頭與腿是固定色。
static func spectator_mesh() -> ArrayMesh:
	var st := _begin_flat()
	box(st, Vector3(0, 0.72, 0.06), Vector3(0.4, 0.56, 0.24), Color.WHITE)
	box(st, Vector3(0, 0.5, -0.17), Vector3(0.34, 0.16, 0.4), Color(0.2, 0.22, 0.3))
	box(st, Vector3(0, 1.13, 0.04), Vector3(0.19, 0.24, 0.2), Color(0.72, 0.52, 0.4))
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, plain_material())
	return mesh


# ---------------------------------------------------------------- 樹

static func _crown_lobes(kind: Plant, rng: RandomNumberGenerator) -> Array[Vector4]:
	var lobes: Array[Vector4] = []
	if kind == Plant.TALL:
		for k in 7:
			var f := k / 6.0
			var a := k * 2.39996 + rng.randf_range(-0.4, 0.4)
			var out := rng.randf_range(0.35, 0.75) * sin(PI * (0.2 + f * 0.7))
			lobes.append(Vector4(cos(a) * out, lerpf(3.6, 10.4, f), sin(a) * out, lerpf(1.55, 0.95, f) * rng.randf_range(0.85, 1.15)))
		return lobes
	lobes.append(Vector4(rng.randf_range(-0.4, 0.4), rng.randf_range(6.6, 7.4), rng.randf_range(-0.4, 0.4), rng.randf_range(1.7, 2.1)))
	for k in 7:
		var a := k * TAU / 7.0 + rng.randf_range(-0.35, 0.35)
		var out := rng.randf_range(1.5, 2.4)
		lobes.append(Vector4(cos(a) * out, rng.randf_range(3.7, 6.4), sin(a) * out, rng.randf_range(1.25, 1.85)))
	return lobes


static func _crown_center(kind: Plant) -> Vector3:
	return Vector3(0, 7.0 if kind == Plant.TALL else 4.6, 0)


static func _leafy_lobe(st: SurfaceTool, lobe: Vector4, crown: Vector3, cards: int, size: float, rng: RandomNumberGenerator) -> void:
	var c := Vector3(lobe.x, lobe.y, lobe.z)
	for k in cards:
		var y := 1.0 - 2.0 * (k + 0.5) / cards
		var a := k * 2.39996 + lobe.x * 5.0
		var ring := sqrt(1.0 - y * y)
		var dir := Vector3(cos(a) * ring, y, sin(a) * ring)
		var pos := c + dir * lobe.w * rng.randf_range(0.6, 1.0) * Vector3(1.0, 0.8, 1.0)
		var outward := ((pos - crown).normalized() * 0.6 + dir * 0.6).normalized()
		var buried := clampf((pos - crown).length() / 3.4, 0.0, 1.0)
		var shade := lerpf(0.5, 1.0, buried) * lerpf(0.72, 1.12, clampf(outward.y * 0.5 + 0.5, 0.0, 1.0))
		_card(st, pos, outward, size * rng.randf_range(0.8, 1.2), rng, k % 2, shade)


## 近景樹：表面 0 = 樹幹、表面 1 = 樹葉卡片。材質由呼叫端共用傳入。
static func tree_mesh(kind: Plant, bark: Material, leaves: Material, tree_seed := 1) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var mesh := ArrayMesh.new()
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lf := SurfaceTool.new()
	lf.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		Plant.BROADLEAF, Plant.TALL:
			var tall := kind == Plant.TALL
			var lobes := _crown_lobes(kind, rng)
			var fork := Vector3(rng.randf_range(-0.12, 0.12), 2.6 if tall else 2.3, rng.randf_range(-0.12, 0.12))
			var crown_top := Vector3(rng.randf_range(-0.3, 0.3), 9.6 if tall else 6.8, rng.randf_range(-0.3, 0.3))
			_limb(trunk, Vector3(0, -0.6, 0), fork, 0.27, 0.2, 7)
			_limb(trunk, fork, crown_top, 0.2, 0.05, 5)
			for lobe in lobes:
				var tip := Vector3(lobe.x, lobe.y, lobe.z)
				_limb(trunk, fork.lerp(crown_top, clampf((lobe.y - fork.y) / (crown_top.y - fork.y) - 0.35, 0.0, 0.8)), tip, 0.09, 0.03, 4)
				_leafy_lobe(lf, lobe, _crown_center(kind), 12, 1.5 if tall else 2.0, rng)
		Plant.CONIFER:
			var h := 13.0
			_limb(trunk, Vector3(0, -0.6, 0), Vector3(0, h * 0.94, 0), 0.24, 0.03, 6)
			var tiers := 18
			for t in tiers:
				var f := float(t) / (tiers - 1)
				var y := lerpf(1.3, h * 0.92, pow(f, 0.92))
				var reach := lerpf(3.1, 0.75, f) * rng.randf_range(0.82, 1.1)
				var count := 7 if t < 11 else 5
				for k in count:
					var a := k * TAU / count + t * 1.1 + rng.randf_range(-0.2, 0.2)
					var dir := Vector3(cos(a), 0, sin(a))
					var length := reach * rng.randf_range(0.8, 1.1)
					_frond(lf, Vector3(0, y, 0), dir, length, length * 1.1, lerpf(-0.1, 0.35, f), 0.55, 2, lerpf(0.72, 1.12, f) * rng.randf_range(0.8, 1.12), rng.randf_range(-0.5, 0.5))
			_frond(lf, Vector3(0, h * 0.86, 0), Vector3(0.02, 1, 0).normalized(), 1.6, 1.0, 0.0, 0.0, 2, 1.1)
			_frond(lf, Vector3(0, h * 0.86, 0), Vector3(0.02, 1, 0).normalized(), 1.6, 1.0, 0.0, 0.0, 2, 1.1, PI * 0.5)
		Plant.PALM:
			_limb(trunk, Vector3(0, -0.6, 0), Vector3(0.25, 4.0, 0.1), 0.22, 0.16, 7)
			_limb(trunk, Vector3(0.25, 4.0, 0.1), Vector3(0.6, 7.6, 0.2), 0.16, 0.14, 7)
			for k in 15:
				var a := k * 2.39996
				var lift := lerpf(0.75, -0.25, k / 14.0)
				_frond(lf, Vector3(0.6, 7.6, 0.2), Vector3(cos(a), 0, sin(a)), 3.4, 1.7, lift, 1.5, 3, lerpf(1.1, 0.75, k / 14.0), 0.0, true)
		Plant.SHRUB:
			for k in 20:
				var y := (k + 0.5) / 20.0
				var a := k * 2.39996
				var r := sqrt(1.0 - y * y)
				var dir := Vector3(cos(a) * r, y, sin(a) * r)
				_card(lf, dir * Vector3(0.75, 0.7, 0.75), dir, rng.randf_range(0.9, 1.3), rng, k % 2, lerpf(0.6, 1.05, y))
	if kind != Plant.SHRUB:
		trunk.generate_normals()
		trunk.commit(mesh)
		mesh.surface_set_material(0, bark)
	lf.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, leaves)
	return mesh


## 遠景樹：不透明的深色內芯（遠看不會因為 alpha mipmap 而變稀疏）+ 少量大張樹葉卡片打散輪廓。
static func tree_far_mesh(kind: Plant, core_mat: Material, leaves: Material, tree_seed := 1) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lf := SurfaceTool.new()
	lf.begin(Mesh.PRIMITIVE_TRIANGLES)
	if kind == Plant.CONIFER:
		cone(st, Vector3(0, -0.4, 0), 0.5, 11.6, 5, Color(0.1, 0.15, 0.09))
		for t in 8:
			for k in 4:
				var a := (k + t * 0.4) * TAU / 4.0
				var f := t / 7.0
				_frond(lf, Vector3(0, lerpf(1.6, 11.4, f), 0), Vector3(cos(a), 0, sin(a)), lerpf(3.2, 0.9, f), lerpf(4.2, 1.5, f), -0.12, 0.0, 1, lerpf(0.75, 1.1, f), 0.55 if (k + t) % 2 == 0 else -0.55)
	else:
		var tall := kind == Plant.TALL
		prism(st, Vector3(0, -0.6, 0), 0.26, 0.2, 5.0, 4, Color(0.36, 0.32, 0.27))
		_blob(st, Vector3(0, 7.0, 0) if tall else Vector3(0, 5.0, 0), Vector3(0.8, 3.0, 0.8) if tall else Vector3(2.0, 1.7, 2.0))
		for lobe in _crown_lobes(kind, rng):
			_leafy_lobe(lf, lobe, _crown_center(kind), 5, 2.0 if tall else 2.8, rng)
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, core_mat)
	lf.commit(mesh)
	mesh.surface_set_material(1, leaves)
	return mesh


## 不規則橢球（頂部較亮、底部較暗）。
static func _blob(st: SurfaceTool, c: Vector3, r: Vector3) -> void:
	var rings := 5
	var segs := 8
	var pt := func(i: int, j: int) -> Vector3:
		var v := PI * i / rings
		var u := TAU * (j % segs) / segs
		var bump := 1.0 + 0.13 * sin(u * 3.0 + i * 2.1) * sin(v)
		return Vector3(sin(v) * cos(u), cos(v), sin(v) * sin(u)) * bump
	for i in rings:
		for j in segs:
			var a: Vector3 = pt.call(i, j)
			var b: Vector3 = pt.call(i, j + 1)
			var d: Vector3 = pt.call(i + 1, j)
			var e: Vector3 = pt.call(i + 1, j + 1)
			var out := a + b + d + e
			st.set_color(Color(0.13, 0.18, 0.08).lerp(Color(0.24, 0.31, 0.13), 1.0 - float(i) / (rings - 1)))
			if i > 0:
				tri_out(st, c + a * r, c + b * r, c + e * r, out)
			if i < rings - 1:
				tri_out(st, c + a * r, c + e * r, c + d * r, out)


## 有 UV 的錐狀枝幹。
static func _limb(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, sides: int) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	var vlen := a.distance_to(b) / 1.6
	for i in sides:
		var d0 := u * cos(i * TAU / sides) + v * sin(i * TAU / sides)
		var d1 := u * cos((i + 1) * TAU / sides) + v * sin((i + 1) * TAU / sides)
		quad_uv(st, a + d0 * r0, a + d1 * r0, b + d1 * r1, b + d0 * r1, Rect2(float(i) / sides, 0, 1.0 / sides, vlen), d0 + d1)


## 樹葉卡片（雙面）：中心 pos、大致面向 dir，再隨機傾斜。cell 0 / 1 = 兩種葉叢。
static func _card(st: SurfaceTool, pos: Vector3, dir: Vector3, size: float, rng: RandomNumberGenerator, cell: int, shade: float) -> void:
	var facing := (dir + Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))).normalized()
	var x := facing.cross(Vector3.UP if absf(facing.y) < 0.95 else Vector3.RIGHT).normalized()
	var y := x.cross(facing)
	var spin := rng.randf() * TAU
	var ex := (x * cos(spin) + y * sin(spin)) * size * 0.5
	var ey := (y * cos(spin) - x * sin(spin)) * size * 0.5
	st.set_color(Color(shade, shade, shade))
	st.set_normal((dir + Vector3.UP * 0.25).normalized())
	_leaf_quad(st, pos - ex - ey, pos + ex - ey, pos + ex + ey, pos - ex + ey, Rect2(cell * 0.5, 0.0, 0.5, 0.5))


## 從 root 沿水平方向 dir 伸出的枝條 / 棕櫚葉，segs 段往下彎。lift = 起始仰角（弧度），droop = 全長彎下的角度，roll = 繞枝條軸的翻轉。
static func _frond(st: SurfaceTool, root: Vector3, dir: Vector3, length: float, width: float, lift: float, droop: float, segs: int, shade: float, roll := 0.0, palm := false) -> void:
	var cell := Rect2(0.5 if palm else 0.0, 0.5, 0.5, 0.5)
	var up := Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT
	var side := dir.cross(up).normalized().rotated(dir, roll) * width * 0.5
	var p := root
	for k in segs:
		var ang := lift - droop * (k + 0.5) / segs
		var step := (dir * cos(ang) + up * sin(ang)) * length / segs
		var n := (side.cross(step).normalized())
		if n.y < 0.0:
			n = -n
		st.set_color(Color(shade, shade, shade))
		st.set_normal((n + dir * 0.6).normalized())
		var v1 := cell.end.y - cell.size.y * k / segs
		var v0 := cell.end.y - cell.size.y * (k + 1) / segs
		var full_width := palm or segs == 1
		var w0 := 1.0 if full_width else _needle_outline(float(k) / segs)
		var w1 := 1.0 if full_width else _needle_outline(float(k + 1) / segs)
		_leaf_strip(st, p - side * w0, p + side * w0, p + step + side * w1, p + step - side * w1, cell.get_center().x, cell.size.x * 0.5 * w0, cell.size.x * 0.5 * w1, v0, v1)
		p += step


static func _needle_outline(along: float) -> float:
	return lerpf(0.45, 1.0, along * 2.0) if along < 0.5 else lerpf(1.0, 0.2, along * 2.0 - 1.0)


static func _leaf_strip(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, u: float, near_half: float, far_half: float, v_far: float, v_near: float) -> void:
	var ua := Vector2(u - near_half, v_near)
	var ub := Vector2(u + near_half, v_near)
	var uc := Vector2(u + far_half, v_far)
	var ud := Vector2(u - far_half, v_far)
	for pair in [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]]:
		st.set_uv(pair[1])
		st.add_vertex(pair[0])


## 不改變繞向的四邊形（a 左下、b 右下、c 右上、d 左上），法線沿用 set_normal 的值。
static func _leaf_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv: Rect2) -> void:
	var ua := Vector2(uv.position.x, uv.end.y)
	var ub := uv.end
	var uc := Vector2(uv.end.x, uv.position.y)
	var ud := uv.position
	for pair in [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]]:
		st.set_uv(pair[1])
		st.add_vertex(pair[0])


# ---------------------------------------------------------------- 旗幟

## 旗面：從旗桿（x = 0）往 +X 展開，頂點隨時間飄動（flag.gdshader）。
static func flag_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color.WHITE)
	st.set_normal(Vector3.BACK)
	var n := 8
	var w := 2.6
	for i in n:
		var x0 := w * i / n
		var x1 := w * (i + 1) / n
		_leaf_quad(st, Vector3(x0, 7.2, 0), Vector3(x1, 7.2, 0), Vector3(x1, 8.8, 0), Vector3(x0, 8.8, 0), Rect2(float(i) / n, 0, 1.0 / n, 1))
	var mesh := st.commit()
	mesh.surface_set_material(0, flag_material())
	return mesh


# ---------------------------------------------------------------- 網格工具

static func _begin_flat() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # 平面著色：方塊邊緣不要被平滑成圓弧
	return st


static func box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
	box_basis(st, c, s, Basis.IDENTITY, col)


static func box_basis(st: SurfaceTool, c: Vector3, s: Vector3, b: Basis, col: Color) -> void:
	st.set_color(col)
	var h := s * 0.5
	var v: Array[Vector3] = []
	for corner in [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(-1, 1, -1),
			Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]:
		v.append(c + b * (corner * h))
	var faces := [[0, 3, 2, 1], [4, 5, 6, 7], [0, 4, 7, 3], [1, 2, 6, 5], [3, 7, 6, 2], [0, 1, 5, 4]]
	for f in faces:
		var fc: Vector3 = (v[f[0]] + v[f[2]]) * 0.5
		quad_out(st, v[f[0]], v[f[1]], v[f[2]], v[f[3]], fc - c)


static func prism(st: SurfaceTool, base: Vector3, r0: float, r1: float, h: float, sides: int, col: Color) -> void:
	st.set_color(col)
	for i in sides:
		var a0 := i * TAU / sides
		var a1 := (i + 1) * TAU / sides
		var p0 := base + Vector3(cos(a0) * r0, 0, sin(a0) * r0)
		var p1 := base + Vector3(cos(a1) * r0, 0, sin(a1) * r0)
		var q0 := base + Vector3(cos(a0) * r1, h, sin(a0) * r1)
		var q1 := base + Vector3(cos(a1) * r1, h, sin(a1) * r1)
		var out := Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))
		quad_out(st, p0, q0, q1, p1, out)


static func cone(st: SurfaceTool, base: Vector3, r: float, h: float, sides: int, col: Color) -> void:
	st.set_color(col)
	var tip := base + Vector3(0, h, 0)
	for i in sides:
		var a0 := i * TAU / sides
		var a1 := (i + 1) * TAU / sides
		var p0 := base + Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := base + Vector3(cos(a1) * r, 0, sin(a1) * r)
		var out := Vector3(cos((a0 + a1) * 0.5), r / h, sin((a0 + a1) * 0.5))
		tri_out(st, p0, tip, p1, out)
		tri_out(st, p0, p1, base, Vector3.DOWN)


## 加一個三角形，並讓正面朝向 out（Godot 以順時針為正面）。
static func tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	if (b - a).cross(c - a).dot(out) > 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


static func quad_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	tri_out(st, a, b, c, out)
	tri_out(st, a, c, d, out)


## 有 UV 的四邊形，正面朝 out。a 左下、b 右下、c 右上、d 左上（從正面看）；uv 的上緣對應 c / d。
static func quad_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv: Rect2, out: Vector3) -> void:
	var ua := Vector2(uv.position.x, uv.end.y)
	var ub := uv.end
	var uc := Vector2(uv.end.x, uv.position.y)
	var ud := uv.position
	var order := [[a, ua], [c, uc], [b, ub], [a, ua], [d, ud], [c, uc]]
	if (c - a).cross(b - a).dot(out) > 0.0:
		order = [[a, ua], [b, ub], [c, uc], [a, ua], [c, uc], [d, ud]]
	for pair in order:
		st.set_uv(pair[1])
		st.add_vertex(pair[0])
