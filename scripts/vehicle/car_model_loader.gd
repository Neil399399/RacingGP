class_name CarModelLoader
extends Node3D
## 把外部車模型（glTF / GLB，例如 Sketchfab 下載的模型）套到賽車上。
##
## - 模型檔不存在時什麼都不做，繼續使用場景裡的方塊車身（所以沒放模型也能跑）。
## - 自動縮放：把模型最長的水平邊縮放到 target_length（真實 F1 約 5.6 m），
##   並把底部對齊地面、前後左右置中。
## - 模型車頭方向不一定是 -Z：用 yaw 修正（常見值 0 / 90 / 180 / -90）。
## - 輪子：Sketchfab 的模型通常依材質合併網格（四顆輪胎在同一個網格裡），
##   所以依材質名稱（wheel_hub / sidewall / tread / tyre / discs …）把這些面
##   依前後左右切成四份，各自跟著懸吊上下、轉向、滾動。
## - 前輪的立柱、煞車導風罩、卡鉗等跟車身共用材質，所以改用位置判斷：整個
##   三角形落在輪子圓柱（含往內一點）裡的就切出來，跟輪子一起轉向，但不滾動。
## - 方向盤：交給 CockpitRig 跟著轉向旋轉，並把 CockpitMount 移到車手眼睛的位置。

## 預設模型（race 沒指定車款時使用）
@export_file("*.glb", "*.gltf", "*.tscn", "*.scn") var model_path := "res://assets/cars/2026_redbull_rb22/scene.gltf"
## 模型縮放後的車長（公尺）
@export var target_length := 5.6
## 預設模型繞 Y 軸的額外旋轉，用來讓車頭朝向 -Z
@export var yaw_offset_degrees := 180.0
## 縮放 / 置中後再加的位移（微調用）
@export var position_offset := Vector3.ZERO
## 模型最低點的高度（車身原點 y=0 就是輪胎接地面）
@export var ground_clearance := 0.0
## 把輪子相關材質的面切出來，接到懸吊上
@export var animate_wheels := true
## 材質名稱含這些字（不分大小寫）就當成輪子的一部分
@export var wheel_material_keywords: PackedStringArray = ["wheel_hub", "sidewall", "tread", "tyre", "tire", "disc", "rim"]

## 前輪內側的立柱、煞車導風罩等（非輪子材質）往車身內縮多少公尺也算轉向組件
@export var carrier_inboard_margin := 0.1

const WHEEL_SLOTS := ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]
## 會轉向的輪子（把輪圈內側的立柱等一起切出來）
const STEERED_SLOTS := ["WheelFL", "WheelFR"]

var model: Node3D
var _car: Node3D
var cockpit: CockpitRig
var _default_eye := Vector3.ZERO   ## 方塊車身的眼睛位置
var _wheels: Array[Dictionary] = []   ## {pivot, roll, node, spin, rest_center, axle}
var _requested := false
var _tyre: TyreCompound
var _tyre_materials: Array[ShaderMaterial] = []


func _ready() -> void:
	_car = get_parent() as Node3D
	var mount := _cockpit_mount()
	if mount:
		_default_eye = mount.position
	# 等 race 有機會指定車款；沒人指定就載入預設模型
	_load_default.call_deferred()


func _load_default() -> void:
	if not _requested:
		load_model(model_path, yaw_offset_degrees)


## 換成指定的模型。path 為空或檔案不存在時改回方塊車身。
func load_model(path: String, yaw_degrees := 0.0) -> bool:
	_requested = true
	_clear()
	if path.is_empty() or not ResourceLoader.exists(path):
		if not path.is_empty():
			push_warning("CarModelLoader: 找不到模型 %s，使用方塊車身" % path)
		_set_proxy_visible(true)
		return false
	var packed := load(path) as PackedScene
	model = packed.instantiate() as Node3D if packed else null
	if model == null:
		push_warning("CarModelLoader: 無法載入 %s" % path)
		_set_proxy_visible(true)
		return false
	model.name = "Model"
	add_child(model)
	_fit_model(yaw_degrees)
	if animate_wheels:
		_split_wheels()
	cockpit = CockpitRig.build(model, self)
	if cockpit:
		_set_eye(transform * cockpit.eye_position())
	_set_proxy_visible(false)
	return true


## 對手車：掛上精簡車模（RivalModel）。網格與材質由所有同款車共用。
func load_rival(rival: RivalModel, compound: TyreCompound) -> void:
	_requested = true
	_clear()
	model = Node3D.new()
	model.name = "Model"
	add_child(model)
	_add_mesh(model, "Body", rival.body)
	for i in WHEEL_SLOTS.size():
		var slot: String = WHEEL_SLOTS[i]
		var pivot := Node3D.new()
		pivot.name = "ModelWheel_%s" % slot
		add_child(pivot)
		pivot.position = rival.centers[i]
		var roll := Node3D.new()
		roll.name = "Roll"
		pivot.add_child(roll)
		var wheel := _add_mesh(roll, "Wheel", rival.wheels[i])
		for s in wheel.mesh.get_surface_count():
			var mat := wheel.mesh.surface_get_material(s) as ShaderMaterial
			if mat and compound:
				wheel.set_surface_override_material(s, _rival_tyre(mat, compound))
		if rival.uprights[i]:
			_add_mesh(pivot, "Upright", rival.uprights[i])
		_attach_wheel(slot, pivot, roll, rival.centers[i], rival.axles[i])
	_set_proxy_visible(false)


func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	parent.add_child(mi)
	return mi


## 對手車的輪胎材質：每種配方一份，所有對手車共用。
static var _rival_tyres := {}


static func _rival_tyre(base: ShaderMaterial, compound: TyreCompound) -> ShaderMaterial:
	var key := [base, compound]
	if not _rival_tyres.has(key):
		var m := base.duplicate() as ShaderMaterial
		var list: Array[ShaderMaterial] = [m]
		TyreSkin.set_compound(list, compound)
		_rival_tyres[key] = m
	return _rival_tyres[key]


## 換上這個配方的胎壁貼圖。可以在載入模型之前或之後呼叫。
func set_tyre(compound: TyreCompound) -> void:
	_tyre = compound
	TyreSkin.set_compound(_tyre_materials, compound)


func _clear() -> void:
	_tyre_materials.clear()
	for w in _wheels:
		(w.pivot as Node).queue_free()
	_wheels.clear()
	if cockpit:
		cockpit.queue_free()
		cockpit = null
	_set_eye(_default_eye)
	if model:
		remove_child(model)
		model.queue_free()
		model = null


func _cockpit_mount() -> Node3D:
	return _car.get_node_or_null(^"CockpitMount") as Node3D if _car else null


func _set_eye(p: Vector3) -> void:
	var mount := _cockpit_mount()
	if mount:
		mount.position = p


func _set_proxy_visible(v: bool) -> void:
	if _car == null:
		return
	var body := _car.get_node_or_null("Body") as Node3D
	if body:
		body.visible = v
	for slot in WHEEL_SLOTS:
		var mesh := _car.get_node_or_null("%s/Spin/Mesh" % slot) as Node3D
		if mesh:
			mesh.visible = v


## 旋轉、縮放、置中，讓模型落在車身座標系裡。
func _fit_model(yaw_degrees: float) -> void:
	# 保留模型根節點本身的旋轉（glTF 常帶座標軸轉換），再加上 yaw 修正
	model.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_degrees)), Vector3.ZERO) * Transform3D(model.basis, Vector3.ZERO)
	var aabb := _aabb_of(model)
	if aabb.size == Vector3.ZERO:
		return
	var length := maxf(aabb.size.x, aabb.size.z)
	if length > 0.0:
		model.basis = model.basis.scaled(Vector3.ONE * (target_length / length))
	aabb = _aabb_of(model)
	var center := aabb.get_center()
	model.position = Vector3(-center.x, ground_clearance - aabb.position.y, -center.z) + position_offset


## 以本節點座標計算 n（含子孫）所有可見網格的合併 AABB。
func _aabb_of(n: Node3D) -> AABB:
	var result := AABB()
	var first := true
	var to_local := global_transform.affine_inverse()
	var nodes: Array = [n] + n.find_children("*", "MeshInstance3D", true, false)
	for x in nodes:
		var m := x as MeshInstance3D
		if m == null or m.mesh == null or not m.visible:
			continue
		var box := (to_local * m.global_transform) * m.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	return result


func _is_wheel_material(mat: Material) -> bool:
	if mat == null:
		return false
	var n := mat.resource_name.to_lower()
	for k in wheel_material_keywords:
		if n.contains(k):
			return true
	return false


## 把輪子材質的面依前後左右切成四顆輪子，掛到各自的樞紐節點上。
## 前輪另外把輪圈內側的立柱、煞車導風罩、卡鉗等（不是輪子材質、但整塊落在
## 輪子圓柱範圍內的三角形）切成「轉向組件」，跟著轉向與懸吊，但不跟著滾動。
func _split_wheels() -> void:
	var to_local := global_transform.affine_inverse()
	var parts := {}   # slot -> Array of {arrays, material}
	for slot in WHEEL_SLOTS:
		parts[slot] = []
	# 第一輪：輪子材質的面
	var others: Array[Dictionary] = []   # 每個網格：{mi, mesh, xf, wheel_surfaces}
	var found := false
	for x in model.find_children("*", "MeshInstance3D", true, false):
		var mi := x as MeshInstance3D
		var mesh := mi.mesh as ArrayMesh
		if mesh == null:
			continue
		var xf := to_local * mi.global_transform
		var wheel_surfaces: Array[int] = []
		for s in mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			if not _is_wheel_material(mat) or mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			found = true
			wheel_surfaces.append(s)
			var split := _split_surface(mesh.surface_get_arrays(s), xf)
			for slot in split:
				(parts[slot] as Array).append({"arrays": split[slot], "material": mat})
		others.append({"mi": mi, "mesh": mesh, "xf": xf, "wheel_surfaces": wheel_surfaces})
	if not found:
		return
	var boxes := {}
	for slot in WHEEL_SLOTS:
		var list: Array = parts[slot]
		if not list.is_empty():
			boxes[slot] = _box_of_parts(list)
	# 第二輪：其他材質裡落在前輪轉向範圍內的三角形，以及把輪子的面從原網格拿掉
	var zones := {}
	for slot in STEERED_SLOTS:
		if boxes.has(slot):
			zones[slot] = _carrier_zone(slot, boxes[slot])
	var carriers := {}   # slot -> Array of {arrays, material}
	for o in others:
		var mi := o.mi as MeshInstance3D
		var mesh := o.mesh as ArrayMesh
		var xf: Transform3D = o.xf
		var wheel_surfaces: Array[int] = o.wheel_surfaces
		var rebuilt := []   # Array of {primitive, arrays, material}
		var changed := not wheel_surfaces.is_empty()
		for s in mesh.get_surface_count():
			if s in wheel_surfaces:
				continue
			var mat := mi.get_active_material(s)
			var arrays := mesh.surface_get_arrays(s)
			if zones.is_empty() or mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				rebuilt.append({"primitive": mesh.surface_get_primitive_type(s), "arrays": arrays, "material": mat})
				continue
			var carved := _carve_carriers(arrays, xf, zones)
			if carved.is_empty():
				rebuilt.append({"primitive": Mesh.PRIMITIVE_TRIANGLES, "arrays": arrays, "material": mat})
				continue
			changed = true
			for slot in carved:
				if slot == "":
					rebuilt.append({"primitive": Mesh.PRIMITIVE_TRIANGLES, "arrays": carved[slot], "material": mat})
				else:
					if not carriers.has(slot):
						carriers[slot] = []
					(carriers[slot] as Array).append({"arrays": carved[slot], "material": mat})
		if not changed:
			continue
		if rebuilt.is_empty():
			mi.visible = false
		else:
			var m := ArrayMesh.new()
			for r in rebuilt:
				m.add_surface_from_arrays(r.primitive, r.arrays)
				m.surface_set_material(m.get_surface_count() - 1, r.material)
			mi.mesh = m
	for slot in WHEEL_SLOTS:
		if not boxes.has(slot):
			continue
		var center: Vector3 = (boxes[slot] as AABB).get_center()
		var axle := _axle_of_parts(parts[slot])
		_skin_tyres(parts[slot], center, axle)
		var pivot := Node3D.new()
		pivot.name = "ModelWheel_%s" % slot
		add_child(pivot)
		pivot.position = center
		# pivot：懸吊 + 轉向；roll：滾動（只有輪胎、輪圈、碟盤）
		var roll := Node3D.new()
		roll.name = "Roll"
		pivot.add_child(roll)
		var inst := MeshInstance3D.new()
		inst.name = "Wheel"
		inst.mesh = _mesh_from_parts(parts[slot], center)
		roll.add_child(inst)
		if carriers.has(slot):
			var carrier := MeshInstance3D.new()
			carrier.name = "Upright"
			carrier.mesh = _mesh_from_parts(carriers[slot], center)
			pivot.add_child(carrier)
		_attach_wheel(slot, pivot, roll, center, axle)


## 讓 pivot / roll 跟著車輛場景裡對應的輪子（懸吊、轉向、滾動），見 _process()。
func _attach_wheel(slot: String, pivot: Node3D, roll: Node3D, center: Vector3, axle: Vector3) -> void:
	var wheel_node := _car.get_node_or_null(slot) as Node3D if _car else null
	var spin := wheel_node.get_node_or_null("Spin") as Node3D if wheel_node else null
	_wheels.append({"pivot": pivot, "roll": roll, "node": wheel_node, "spin": spin, "rest_center": center, "axle": axle})


## 把一顆輪子裡的輪胎材質換成 TyreSkin 的材質（_mesh_from_parts 會把頂點移到以 center 為原點）。
func _skin_tyres(list: Array, center: Vector3, axle: Vector3) -> void:
	var tyres := list.filter(func(p): return TyreSkin.is_tyre_material(p.material))
	if tyres.is_empty():
		return
	var box := _box_of_parts(tyres)
	box.position -= center
	var wheel: Array[Vector4] = [TyreSkin.wheel_from_box(box)]
	var axles: Array[Vector3] = [axle]
	for p in tyres:
		p.material = TyreSkin.make_material(p.material, Transform3D.IDENTITY, wheel, axles)
		_tyre_materials.append(p.material)
	TyreSkin.set_compound(_tyre_materials, _tyre)


## 這顆輪子的輪軸方向（含車模的外傾角）。沒有輪胎材質時當成水平。
func _axle_of_parts(list: Array) -> Vector3:
	var tris := PackedVector3Array()
	for p in list:
		if TyreSkin.is_tyre_material(p.material):
			tris.append_array(TyreSkin.triangle_vertices(p.arrays))
	return TyreSkin.fit_axle(tris)


func _box_of_parts(list: Array) -> AABB:
	var box := AABB()
	var first := true
	for p in list:
		var verts: PackedVector3Array = p.arrays[Mesh.ARRAY_VERTEX]
		for v in verts:
			if first:
				box = AABB(v, Vector3.ZERO)
				first = false
			else:
				box = box.expand(v)
	return box


## 頂點移到以 center 為原點，合成一個網格。
func _mesh_from_parts(list: Array, center: Vector3) -> ArrayMesh:
	var m := ArrayMesh.new()
	for p in list:
		var arrays: Array = p.arrays
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i] -= center
		arrays[Mesh.ARRAY_VERTEX] = verts
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		m.surface_set_material(m.get_surface_count() - 1, p.material)
	return m


## 轉向組件的範圍：以輪軸（X 軸）為中心、半徑 = 輪胎半徑的圓柱，
## 橫向從輪胎外側一路到輪胎內側再往車身內縮 carrier_inboard_margin。
func _carrier_zone(slot: String, box: AABB) -> Dictionary:
	var center := box.get_center()
	var radius := maxf(box.size.y, box.size.z) * 0.5
	var lo := box.position.x
	var hi := box.end.x
	var margin := carrier_inboard_margin
	if slot.ends_with("L"):   # 左輪在 -X，內側是 +X
		hi += margin
		lo -= 0.02
	else:
		lo -= margin
		hi += 0.02
	return {"center": center, "radius": radius, "lo": lo, "hi": hi}


func _in_zone(p: Vector3, z: Dictionary) -> bool:
	if p.x < z.lo or p.x > z.hi:
		return false
	var c: Vector3 = z.center
	return Vector2(p.y - c.y, p.z - c.z).length() <= z.radius


## 三個頂點都在某前輪範圍內的三角形切成該輪的轉向組件（頂點轉到本節點座標），
## 其餘留在原網格（原座標）的 "" 這一份。沒有任何三角形落在範圍內時回傳空字典。
func _carve_carriers(src: Array, xf: Transform3D, zones: Dictionary) -> Dictionary:
	var verts: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var count := verts.size()
	var pos := PackedVector3Array()
	pos.resize(count)
	for i in count:
		pos[i] = xf * verts[i]
	var indices := PackedInt32Array()
	if src[Mesh.ARRAY_INDEX] != null:
		indices = src[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		indices.resize(count)
		for i in count:
			indices[i] = i
	var lists := {"": PackedInt32Array()}
	var any := false
	for t in range(0, indices.size() - 2, 3):
		var key := ""
		for slot in zones:
			var z: Dictionary = zones[slot]
			if _in_zone(pos[indices[t]], z) and _in_zone(pos[indices[t + 1]], z) and _in_zone(pos[indices[t + 2]], z):
				key = slot
				any = true
				break
		if not lists.has(key):
			lists[key] = PackedInt32Array()
		var l: PackedInt32Array = lists[key]
		l.append(indices[t])
		l.append(indices[t + 1])
		l.append(indices[t + 2])
		lists[key] = l
	if not any:
		return {}
	var result := {}
	var nbasis := xf.basis.orthonormalized()
	for key in lists:
		var tris: PackedInt32Array = lists[key]
		if tris.is_empty():
			continue
		if key == "":
			result[key] = subset_arrays(src, verts, Basis.IDENTITY, tris)
		else:
			result[key] = subset_arrays(src, pos, nbasis, tris)
	return result


## 依每個三角形重心的前後 / 左右，把一個表面切成四份（頂點轉到本節點座標）。
func _split_surface(src: Array, xf: Transform3D) -> Dictionary:
	var verts: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var count := verts.size()
	var pos := PackedVector3Array()
	pos.resize(count)
	for i in count:
		pos[i] = xf * verts[i]
	var indices := PackedInt32Array()
	if src[Mesh.ARRAY_INDEX] != null:
		indices = src[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		indices.resize(count)
		for i in count:
			indices[i] = i
	var tri_lists := {}
	for slot in WHEEL_SLOTS:
		tri_lists[slot] = PackedInt32Array()
	for t in range(0, indices.size() - 2, 3):
		var c: Vector3 = (pos[indices[t]] + pos[indices[t + 1]] + pos[indices[t + 2]]) / 3.0
		var slot: String = "Wheel%s%s" % ["F" if c.z < 0.0 else "R", "L" if c.x < 0.0 else "R"]
		var l: PackedInt32Array = tri_lists[slot]
		l.append(indices[t])
		l.append(indices[t + 1])
		l.append(indices[t + 2])
		tri_lists[slot] = l
	var nbasis := xf.basis.orthonormalized()
	var result := {}
	for slot in WHEEL_SLOTS:
		var tris: PackedInt32Array = tri_lists[slot]
		if not tris.is_empty():
			result[slot] = subset_arrays(src, pos, nbasis, tris)
	return result


## 只保留 tris 用到的頂點，重新編索引。
static func subset_arrays(src: Array, pos: PackedVector3Array, nbasis: Basis, tris: PackedInt32Array) -> Array:
	var remap := PackedInt32Array()
	remap.resize(pos.size())
	remap.fill(-1)
	var used := PackedInt32Array()
	var new_idx := PackedInt32Array()
	new_idx.resize(tris.size())
	for i in tris.size():
		var o := tris[i]
		if remap[o] < 0:
			remap[o] = used.size()
			used.append(o)
		new_idx[i] = remap[o]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var v := PackedVector3Array()
	v.resize(used.size())
	for i in used.size():
		v[i] = pos[used[i]]
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_INDEX] = new_idx
	if src[Mesh.ARRAY_NORMAL] != null:
		var sn: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
		var n := PackedVector3Array()
		n.resize(used.size())
		for i in used.size():
			n[i] = (nbasis * sn[used[i]]).normalized()
		out[Mesh.ARRAY_NORMAL] = n
	if src[Mesh.ARRAY_TANGENT] != null:
		var st: PackedFloat32Array = src[Mesh.ARRAY_TANGENT]
		var tg := PackedFloat32Array()
		tg.resize(used.size() * 4)
		for i in used.size():
			var o := used[i] * 4
			var t := (nbasis * Vector3(st[o], st[o + 1], st[o + 2])).normalized()
			tg[i * 4] = t.x
			tg[i * 4 + 1] = t.y
			tg[i * 4 + 2] = t.z
			tg[i * 4 + 3] = st[o + 3]
		out[Mesh.ARRAY_TANGENT] = tg
	for k in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		if src[k] != null:
			var su: PackedVector2Array = src[k]
			var u := PackedVector2Array()
			u.resize(used.size())
			for i in used.size():
				u[i] = su[used[i]]
			out[k] = u
	if src[Mesh.ARRAY_COLOR] != null:
		var sc: PackedColorArray = src[Mesh.ARRAY_COLOR]
		var col := PackedColorArray()
		col.resize(used.size())
		for i in used.size():
			col[i] = sc[used[i]]
		out[Mesh.ARRAY_COLOR] = col
	return out


func _process(_delta: float) -> void:
	if cockpit and _car and "steer_angle" in _car:
		cockpit.set_steer(_car.get("steer_angle"))
	if _wheels.is_empty():
		return
	var rest := 0.3
	var setup = _car.get("setup") if _car else null
	if setup:
		rest = setup.rest_length
	for w in _wheels:
		var node := w.node as Node3D
		var spin := w.spin as Node3D
		if node == null or spin == null:
			continue
		# 懸吊行程：Spin 相對靜止長度的位移；轉向與滾動直接沿用方塊輪胎的角度
		var travel := spin.position.y + rest
		var pivot := w.pivot as Node3D
		pivot.position = (w.rest_center as Vector3) + Vector3(0.0, travel, 0.0)
		pivot.basis = Basis(Vector3.UP, node.rotation.y)
		# 繞輪子自己的輪軸滾動：前輪有外傾角，繞車身 X 軸轉會左右擺、偏離輪轂
		(w.roll as Node3D).basis = Basis(w.axle as Vector3, spin.rotation.x)
