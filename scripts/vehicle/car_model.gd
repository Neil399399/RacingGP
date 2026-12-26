class_name CarModel
extends Node3D
## 把外部車模（glTF / GLB，例如 Sketchfab 下載的模型）變成能用的車：貼合、切出輪子、
## 貼胎壁、接方向盤。比賽車（CarModelLoader）和選車展示台（CarPreview）都用這一份。
##
## - 貼合：先用 yaw 把車頭轉到 -Z，再把最長的水平邊縮放到 target_length，最後左右前後
##   置中、底部貼地。本節點的座標系就是車身座標系。
## - 輪子：Sketchfab 的模型通常依材質合併網格（四顆輪胎在同一個網格裡），所以依材質
##   名稱把這些面切成前後左右四份，各自跟著懸吊上下、轉向、滾動。
## - 前輪的立柱、煞車導風罩、卡鉗等跟車身共用材質，所以改用位置判斷：整個三角形落在
##   輪子圓柱（含往內一點）裡的就切出來，跟輪子一起轉向，但不滾動。
## - 前翼（左右兩半）與尾翼：依位置切出來，撞壞時才能歪掉、脫落。
## - 方向盤：交給 CockpitRig 跟著轉向旋轉。
## - 本節點不知道車子的物理：由車子每幀呼叫 set_steer() / set_wheel() 告訴它姿態。
##
## 車模要有哪些材質，見 CarMaterials。

## 模型縮放後的車長（公尺）
@export var target_length := 5.6
## 縮放 / 置中後再加的位移（微調用）
@export var position_offset := Vector3.ZERO
## 模型最低點的高度（車身原點 y=0 就是輪胎接地面）
@export var ground_clearance := 0.0
## 前輪內側的立柱、煞車導風罩等（非輪子材質）往車身內縮多少公尺也算轉向組件
@export var carrier_inboard_margin := 0.1

const WHEEL_SLOTS := ["WheelFL", "WheelFR", "WheelRL", "WheelRR"]
## 會轉向的輪子（把輪圈內側的立柱等一起切出來）
const STEERED_SLOTS := ["WheelFL", "WheelFR"]

## 撞壞時會歪掉、脫落的翼片：前翼左半、前翼右半、尾翼
const WING_SLOTS := ["WingFL", "WingFR", "WingRear"]
## 翼片連在車身上的位置（歪掉時繞這裡轉）
const WING_HINGES: Array[Vector3] = [Vector3(-0.17, 0.3, -2.4), Vector3(0.17, 0.3, -2.4), Vector3(0.0, 0.66, 2.25)]
const MARKS_SHADER := "res://resources/shaders/car_marks.gdshader"

var model: Node3D
var cockpit: CockpitRig
## 切出來的輪子：slot -> {pivot, roll, center, axle}
var wheels := {}
## 切出來的翼片：slot -> MeshInstance3D
var wings := {}
var _camber := {}   # slot -> 懸吊撞歪的傾角（弧度）
var _steer := 0.0
var _marked := false
var _tyre: TyreCompound
var _tyre_materials: Array[ShaderMaterial] = []


## 換成這個車模。packed 無法使用時回傳 false，此時本節點是空的。
## animated = false：輪子和方向盤留在原本的網格裡、不能動，外觀相同但載入快很多。
func build(packed: PackedScene, yaw_degrees := 0.0, animated := true) -> bool:
	clear()
	model = packed.instantiate() as Node3D if packed else null
	if model == null:
		return false
	model.name = "Model"
	add_child(model)
	_fit_model(yaw_degrees)
	var skin := TyreSkin.apply_to_model(self, model)
	_tyre_materials = skin.materials
	if animated:
		_split_wheels(skin.axles)
		_split_wings()
		cockpit = CockpitRig.build(model, self)
	TyreSkin.set_compound(_tyre_materials, _tyre)
	return true


## 對手車：掛上精簡車模（RivalModel，已經貼合並切好輪子）。網格與材質由所有同款車共用。
func build_rival(rival: RivalModel, compound: TyreCompound) -> void:
	clear()
	model = Node3D.new()
	model.name = "Model"
	add_child(model)
	_add_mesh(model, "Body", rival.body)
	for i in WHEEL_SLOTS.size():
		var wheel := _add_wheel(WHEEL_SLOTS[i], rival.centers[i], rival.axles[i], rival.wheels[i], rival.uprights[i])
		for s in wheel.mesh.get_surface_count():
			var mat := wheel.mesh.surface_get_material(s) as ShaderMaterial
			if mat and compound:
				wheel.set_surface_override_material(s, _rival_tyre(mat, compound))
	for i in rival.wings.size():
		_add_wing(i, rival.wings[i])


## 換上這個配方的胎壁貼圖。可以在載入模型之前或之後呼叫。
func set_tyre(compound: TyreCompound) -> void:
	_tyre = compound
	TyreSkin.set_compound(_tyre_materials, compound)


## 前輪轉角（弧度），正值向右。前輪與方向盤一起轉。
func set_steer(angle: float) -> void:
	_steer = angle
	if cockpit:
		cockpit.set_steer(angle)
	for slot: String in STEERED_SLOTS:
		_turn_wheel(slot)


## 懸吊撞歪：輪子上緣往車身內側倒 angle 弧度。
func set_camber(slot: String, angle: float) -> void:
	_camber[slot] = angle
	_turn_wheel(slot)


func _turn_wheel(slot: String) -> void:
	if not wheels.has(slot):
		return
	var tilt: float = _camber.get(slot, 0.0) * (-1.0 if slot.ends_with("L") else 1.0)
	(wheels[slot].pivot as Node3D).basis = Basis(Vector3.UP, -_steer if slot in STEERED_SLOTS else 0.0) * Basis(Vector3.BACK, tilt)


## 翼片壞了多少（0~1）：越壞越歪；lost = 已經脫落。
func set_wing(slot: String, level: float, lost: bool) -> void:
	var wing: MeshInstance3D = wings.get(slot)
	if wing == null:
		return
	wing.visible = not lost
	if slot == "WingRear":
		wing.basis = Basis(Vector3.RIGHT, level * 0.45) * Basis(Vector3.BACK, level * 0.25)
	else:
		# 外側往下垂、往後折
		var side := -1.0 if slot == "WingFL" else 1.0
		wing.basis = Basis(Vector3.UP, -side * level * 0.4) * Basis(Vector3.BACK, -side * level * 0.22)


static func marks_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(MARKS_SHADER)
	return mat


## 脫落的碎片要用的網格；沒有切出翼片（方塊車身）時是 null。
func wing_mesh(slot: String) -> MeshInstance3D:
	return wings.get(slot)


## 車身上的刮痕（xyz = 車身座標，w = 強度）；空的 = 沒有刮痕，不多畫一層。
func set_marks(marks: PackedVector4Array) -> void:
	if marks.is_empty() and not _marked:
		return
	_marked = not marks.is_empty()
	if model == null:
		return
	var to_local := global_transform.affine_inverse()
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false) + wings.values():
		if not _marked:
			mi.material_overlay = null
			continue
		var mat := mi.material_overlay as ShaderMaterial
		if mat == null:
			mat = marks_material()
			# 翼片會歪，刮痕要跟著翼片，所以用沒歪時的位置換算
			var hinge := WING_SLOTS.find(wings.find_key(mi))
			mat.set_shader_parameter(&"to_car", Transform3D(Basis.IDENTITY, WING_HINGES[hinge]) if hinge >= 0 else to_local * mi.global_transform)
			mi.material_overlay = mat
		mat.set_shader_parameter(&"marks", marks)


## 一顆輪子的姿態。travel：相對靜止位置的懸吊行程（公尺，正值向上）；roll：滾動角（弧度）。
func set_wheel(slot: String, travel: float, roll: float) -> void:
	if not wheels.has(slot):
		return
	var w: Dictionary = wheels[slot]
	(w.pivot as Node3D).position = (w.center as Vector3) + Vector3(0.0, travel, 0.0)
	# 繞輪子自己的輪軸滾動：前輪有外傾角，繞車身 X 軸轉會左右擺、偏離輪轂
	(w.roll as Node3D).basis = Basis(w.axle as Vector3, roll)


func clear() -> void:
	_tyre_materials = []
	# 先移出再釋放：不然同一幀換車時，新的節點會因為撞名被改名
	var old: Array[Node] = []
	for slot in wheels:
		old.append(wheels[slot].pivot)
	if cockpit:
		old.append(cockpit)
	if model:
		old.append(model)
	old.append_array(wings.values())
	for n in old:
		remove_child(n)
		n.queue_free()
	wheels.clear()
	wings.clear()
	_marked = false
	cockpit = null
	model = null


## 掛上一顆輪子。pivot：懸吊 + 轉向；roll：滾動（只有輪胎、輪圈、碟盤）。
func _add_wheel(slot: String, center: Vector3, axle: Vector3, mesh: Mesh, upright: Mesh) -> MeshInstance3D:
	var pivot := Node3D.new()
	pivot.name = "ModelWheel_%s" % slot
	add_child(pivot)
	pivot.position = center
	var roll := Node3D.new()
	roll.name = "Roll"
	pivot.add_child(roll)
	var wheel := _add_mesh(roll, "Wheel", mesh)
	if upright:
		_add_mesh(pivot, "Upright", upright)
	wheels[slot] = {"pivot": pivot, "roll": roll, "center": center, "axle": axle}
	return wheel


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


## 把輪子材質的面依前後左右切成四顆輪子，掛到各自的樞紐節點上。
## 前輪另外把輪圈內側的立柱、煞車導風罩、卡鉗等（不是輪子材質、但整塊落在
## 輪子圓柱範圍內的三角形）切成「轉向組件」，跟著轉向與懸吊，但不跟著滾動。
## axles：TyreSkin 量到的輪軸方向（slot -> Vector3）。
func _split_wheels(axles: Dictionary) -> void:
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
			if not CarMaterials.is_wheel(mat) or mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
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
		_replace_surfaces(mi, rebuilt)
	_tyre_materials = []
	for slot in WHEEL_SLOTS:
		if not boxes.has(slot):
			continue
		var center: Vector3 = (boxes[slot] as AABB).get_center()
		_recenter_tyres(parts[slot], center)
		var upright := _mesh_from_parts(carriers[slot], center) if carriers.has(slot) else null
		_add_wheel(slot, center, axles.get(slot, Vector3.RIGHT), _mesh_from_parts(parts[slot], center), upright)


## 把前翼左右兩半和尾翼從車身網格切出來，各自成為一個可以歪掉、拿掉的節點。
## 依三角形重心的位置切；車庫裡的車都縮放到同一個車長，翼片位置幾乎一樣。
func _split_wings() -> void:
	var to_local := global_transform.affine_inverse()
	var parts := {}   # slot -> Array of {arrays, material}
	for x in model.find_children("*", "MeshInstance3D", true, false):
		var mi := x as MeshInstance3D
		var mesh := mi.mesh as ArrayMesh
		if mesh == null or not mi.visible:
			continue
		var xf := to_local * mi.global_transform
		var nbasis := xf.basis.orthonormalized()
		var rebuilt := []   # Array of {primitive, arrays, material}
		var changed := false
		for s in mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			var arrays := mesh.surface_get_arrays(s)
			var primitive := mesh.surface_get_primitive_type(s)
			var lists := {}
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if primitive == Mesh.PRIMITIVE_TRIANGLES:
				var pos: PackedVector3Array = xf * verts
				lists = _wing_triangles(pos, arrays[Mesh.ARRAY_INDEX])
				for slot in WING_SLOTS:
					if lists.has(slot):
						if not parts.has(slot):
							parts[slot] = []
						(parts[slot] as Array).append({"arrays": subset_arrays(arrays, pos, nbasis, lists[slot]), "material": mat})
						changed = true
			if lists.is_empty():
				rebuilt.append({"primitive": primitive, "arrays": arrays, "material": mat})
			elif lists.has(""):
				rebuilt.append({"primitive": primitive, "arrays": subset_arrays(arrays, verts, Basis.IDENTITY, lists[""]), "material": mat})
		if changed:
			_replace_surfaces(mi, rebuilt)
	for i in WING_SLOTS.size():
		if parts.has(WING_SLOTS[i]):
			_add_wing(i, _mesh_from_parts(parts[WING_SLOTS[i]], WING_HINGES[i]))


func _add_wing(i: int, mesh: Mesh) -> void:
	var wing := _add_mesh(self, WING_SLOTS[i], mesh)
	wing.position = WING_HINGES[i]
	wings[WING_SLOTS[i]] = wing


## 依翼片分組的三角形索引；"" = 留在車身上。沒有任何翼片時回傳空字典。
func _wing_triangles(pos: PackedVector3Array, index: Variant) -> Dictionary:
	var indices: PackedInt32Array = index if index != null else PackedInt32Array()
	if indices.is_empty():
		indices = PackedInt32Array(range(pos.size()))
	var body := PackedInt32Array()
	var lists := {}
	for t in range(0, indices.size() - 2, 3):
		var a := indices[t]
		var b := indices[t + 1]
		var c := indices[t + 2]
		var center := (pos[a] + pos[b] + pos[c]) / 3.0
		var slot := "" if center.z > -1.85 and center.z < 2.15 else wing_at(center)
		var list := body
		if slot != "":
			if not lists.has(slot):
				lists[slot] = PackedInt32Array()
			list = lists[slot]
		list.append(a)
		list.append(b)
		list.append(c)
		if slot != "":
			lists[slot] = list
	if not lists.is_empty() and not body.is_empty():
		lists[""] = body
	return lists


## 車身座標上的這個點屬於哪一片翼片，不是翼片就是 ""。
static func wing_at(p: Vector3) -> String:
	var side := absf(p.x)
	# 鼻錐留在車上；鼻錐兩側靠後的小攝影機也不是前翼
	if p.z < (-2.0 if side < 0.35 else -1.85) and side > 0.17:
		return "WingFL" if p.x < 0.0 else "WingFR"
	# 尾翼：主翼與支架，加上兩側往下延伸的端板；中間下方是撞擊緩衝結構
	if (p.z > 2.15 and p.y > 0.66) or (p.z > 2.35 and p.y > 0.42 and side > 0.2):
		return "WingRear"
	return ""


## 用這些表面換掉網格。表面編號會變，換材質的設定不能留在原本的編號上。
func _replace_surfaces(mi: MeshInstance3D, surfaces: Array) -> void:
	for s in mi.mesh.get_surface_count():
		mi.set_surface_override_material(s, null)
	if surfaces.is_empty():
		mi.visible = false
		return
	var m := ArrayMesh.new()
	for r in surfaces:
		m.add_surface_from_arrays(r.primitive, r.arrays)
		m.surface_set_material(m.get_surface_count() - 1, r.material)
	mi.mesh = m


## 切出來的輪子以 center 為原點，每顆的輪胎材質要各自一份，才能換算回車身座標。
func _recenter_tyres(list: Array, center: Vector3) -> void:
	for p in list:
		if CarMaterials.is_tyre(p.material):
			p.material = TyreSkin.recentered(p.material, center)
			_tyre_materials.append(p.material)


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


## 車身座標上的這個點屬於哪一顆輪子（車頭朝 -Z，左側是 -X）。
static func slot_at(p: Vector3) -> String:
	# 每個頂點都會呼叫，不要在這裡組字串
	if p.z < 0.0:
		return "WheelFL" if p.x < 0.0 else "WheelFR"
	return "WheelRL" if p.x < 0.0 else "WheelRR"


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
		var slot := slot_at(c)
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
