class_name WingFlaps
extends Node3D
## 直線模式會動的翼片：把車模的前翼（左右各一組）和尾翼的襟翼切出來，各自繞鉸鏈放平。
## 前翼繞前緣轉、後緣往下降；尾翼繞後緣轉、前緣往上抬，跟主翼之間露出一道縫。
##
## 車模依材質合併網格，沒有單獨的翼片，但翼片本身是一塊塊相連的面，所以依位置找：
## 整塊落在 FRONT_ZONE / REAR_ZONE 裡的相連面就是翼片。主翼比較靠前，會超出範圍；
## 有些車（SF-26）的翼片兩端跟端板連在一起，所以 HALF_SPAN 以外的面不算、留在車身上。
## 車模都縮放到同樣的車長，五台車共用同一組範圍；新增車款由 tests/wing_flaps_check 檢查。

enum Flap { FRONT_LEFT, FRONT_RIGHT, REAR }

const FLAP_COUNT := 3
## 翼片端點離車身中線最遠多少（公尺），再外面是端板
const HALF_SPAN := 0.625
## 前後翼片的範圍（車身座標，車頭朝 -Z）
const FRONT_ZONE := AABB(Vector3(-HALF_SPAN, 0.15, -2.55), Vector3(HALF_SPAN * 2.0, 0.27, 0.62))
const REAR_ZONE := AABB(Vector3(-HALF_SPAN, 0.85, 2.395), Vector3(HALF_SPAN * 2.0, 0.21, 0.375))
## 一塊相連面橫向至少這麼寬才是翼片；更小的（貼紙、支架）要整個貼在翼片上才跟著動：
## 水平不超出翼片 ATTACHED 公尺，上方留 ON_TOP 公尺給裝在上面的攝影機（SF-26）
const MIN_WIDTH := 0.25
const ATTACHED := 0.01
const ON_TOP := 0.03
## 尾翼正中間的致動器和拉桿：離中線這麼近，而且比翼弦高出這麼多（公尺）
const ACTUATOR_HALF_WIDTH := 0.1
const ACTUATOR_ABOVE := 0.03
## 打開後翼弦還剩下的仰角（弧度）
const OPEN_SLOPE := 0.05
## 對手車的前翼片超過這個距離（公尺）就不畫，那時只剩一兩個像素
const RIVAL_FRONT_RANGE := 80.0
## 位置差不到這麼多（1 / WELD 公尺）的頂點視為同一點
const WELD := 10000.0

## 以下依 Flap 的順序。鉸鏈上的一點；轉軸 × 全開時轉的角度
var pivots := PackedVector3Array()
var turns := PackedVector3Array()
var _nodes: Array[Node3D] = []


## 從 model 切出翼片，掛到 parent 底下。找不齊前後翼片時回傳 null，車模不變。
static func build(model: Node3D, parent: Node3D) -> WingFlaps:
	var to_local := parent.global_transform.affine_inverse()
	var surfaces: Array[Dictionary] = []   # {mi, s, xf, arrays, positions, parts}
	for x in model.find_children("*", "MeshInstance3D", true, false):
		var mi := x as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var xf := to_local * mi.global_transform
		var box := xf * mi.get_aabb()
		if not box.intersects(FRONT_ZONE) and not box.intersects(REAR_ZONE):
			continue
		for s in mi.mesh.get_surface_count():
			if CarMaterials.is_wheel(mi.get_active_material(s)) or (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var found := _find_parts(mi.mesh.surface_get_arrays(s), xf)
			if not found.is_empty():
				found.merge({"mi": mi, "surface": s, "basis": xf.basis.orthonormalized()})
				surfaces.append(found)
	var points: Array[PackedVector3Array] = []
	var boxes: Array[AABB] = []
	for flap in FLAP_COUNT:
		var list := PackedVector3Array()
		for f in surfaces:
			for part: Dictionary in f.parts:
				if part.flap == flap and part.box.size.x >= MIN_WIDTH:
					list.append_array(part.points)
		if list.is_empty():
			return null
		points.append(list)
		var box := _box_of(list).grow(ATTACHED)
		box.size.y += ON_TOP
		boxes.append(box)
	var flaps := WingFlaps.new()
	flaps.name = "WingFlaps"
	parent.add_child(flaps)
	for flap in FLAP_COUNT:
		flaps._add_hinge(points[flap], flap == Flap.REAR)
	var meshes: Array[ArrayMesh] = [ArrayMesh.new(), ArrayMesh.new(), ArrayMesh.new()]
	var cut := {}   # MeshInstance3D -> {表面編號: 留在車身上的三角形}
	for f in surfaces:
		var mi: MeshInstance3D = f.mi
		var moving: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
		var taken := {}
		for part: Dictionary in f.parts:
			if part.box.size.x >= MIN_WIDTH or (boxes[part.flap].encloses(part.box) and not flaps._is_actuator(part)):
				moving[part.flap].append_array(part.triangles)
				for i: int in part.starts:
					taken[i] = true
		if taken.is_empty():
			continue
		for flap in FLAP_COUNT:
			if moving[flap].is_empty():
				continue
			var positions: PackedVector3Array = f.positions.duplicate()
			for i in moving[flap]:
				positions[i] = f.positions[i] - flaps.pivots[flap]
			meshes[flap].add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, CarModel.subset_arrays(f.arrays, positions, f.basis, moving[flap]))
			meshes[flap].surface_set_material(meshes[flap].get_surface_count() - 1, mi.get_active_material(f.surface))
		var rest := PackedInt32Array()
		var indices: PackedInt32Array = f.indices
		for t in range(0, indices.size() - 2, 3):
			if not taken.has(t):
				rest.append_array(indices.slice(t, t + 3))
		if not cut.has(mi):
			cut[mi] = {}
		cut[mi][f.surface] = rest
	for mi: MeshInstance3D in cut:
		_keep_only(mi, cut[mi])
	for flap in FLAP_COUNT:
		flaps._add_flap(meshes[flap])
	return flaps


## 對手車：掛上已經切好的翼片。車模沒有翼片時回傳 null。
static func from_rival(rival: RivalModel, parent: Node3D) -> WingFlaps:
	if rival.flaps.is_empty():
		return null
	var flaps := WingFlaps.new()
	flaps.name = "WingFlaps"
	parent.add_child(flaps)
	flaps.pivots = rival.flap_pivots
	flaps.turns = rival.flap_turns
	# 對手車很多，省下看不出差別的繪製：翼片的影子、遠處的前翼片
	for flap in FLAP_COUNT:
		var node := flaps._add_flap(rival.flaps[flap])
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if flap != Flap.REAR:
			node.visibility_range_end = RIVAL_FRONT_RANGE
	return flaps


## amount：0 = 彎道模式（車模原本的樣子），1 = 直線模式（放平）。
func set_open(amount: float) -> void:
	for i in _nodes.size():
		_nodes[i].basis = Basis(turns[i].normalized(), turns[i].length() * amount)


func flap_node(flap: Flap) -> Node3D:
	return _nodes[flap]


func _add_flap(mesh: ArrayMesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = (Flap.keys()[_nodes.size()] as String).to_pascal_case()
	node.mesh = mesh
	add_child(node)
	node.position = pivots[_nodes.size()]
	_nodes.append(node)
	return node


## 從翼片的頂點量出鉸鏈和要轉多少。前翼後掠，鉸鏈要沿著前緣走，不然內外兩側會高低不一。
func _add_hinge(points: PackedVector3Array, rear: bool) -> void:
	var box := _box_of(points)
	var left := _profile(points, box.position.x, box.position.x + box.size.x * 0.15)
	var middle := _profile(points, box.position.x + box.size.x * 0.4, box.position.x + box.size.x * 0.6)
	var right := _profile(points, box.end.x - box.size.x * 0.15, box.end.x)
	var side := 1 if rear else 0
	var axis := (right[side] - left[side]).normalized()
	var chord := middle[1] - middle[0]
	# 正的角度讓後緣往下（鉸鏈在前緣）或前緣往上（鉸鏈在後緣）
	var angle := atan2(chord.y, chord.z * axis.x) - OPEN_SLOPE
	pivots.append((left[side] + right[side]) * 0.5)
	turns.append(axis * maxf(angle, 0.0))


## 致動器裝在尾翼支柱上，轉了會從翼片上方戳出來，所以留在車身上。
func _is_actuator(part: Dictionary) -> bool:
	var center: Vector3 = part.box.get_center()
	if part.flap != Flap.REAR or absf(center.x) > ACTUATOR_HALF_WIDTH:
		return false
	var slope := tan(turns[Flap.REAR].length() + OPEN_SLOPE)
	var chord_y := pivots[Flap.REAR].y + (center.z - pivots[Flap.REAR].z) * slope
	return part.box.end.y > chord_y + ACTUATOR_ABOVE


## 橫向 from ~ to 之間的 [前緣, 後緣]。
static func _profile(points: PackedVector3Array, from: float, to: float) -> PackedVector3Array:
	var lead := Vector3(0.0, 0.0, INF)
	var trail := Vector3(0.0, 0.0, -INF)
	for p in points:
		if p.x < from or p.x > to:
			continue
		if p.z < lead.z:
			lead = p
		if p.z > trail.z:
			trail = p
	return PackedVector3Array([lead, trail])


static func _box_of(points: PackedVector3Array) -> AABB:
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	return box


## 一個表面裡整塊落在翼片範圍內的相連面：
## {arrays, indices, positions, parts: [{flap, box, points, triangles（頂點編號）, starts（在 indices 的位置）}]}
static func _find_parts(arrays: Array, xf: Transform3D) -> Dictionary:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		indices = arrays[Mesh.ARRAY_INDEX]
	if indices.is_empty():
		indices = PackedInt32Array(range(verts.size()))
	# 接縫處的頂點會重複，位置相同的視為同一點；範圍外的頂點不用編號
	var positions := xf * verts
	var ids := PackedInt32Array()
	ids.resize(verts.size())
	ids.fill(-1)
	var welded := {}
	var points := PackedVector3Array()
	for i in verts.size():
		var p := positions[i]
		if FRONT_ZONE.has_point(p) or REAR_ZONE.has_point(p):
			var key := Vector3i((p * WELD).round())
			if not welded.has(key):
				welded[key] = points.size()
				points.append(p)
			ids[i] = welded[key]
	if points.is_empty():
		return {}
	var parent := PackedInt32Array(range(points.size()))
	var outside := PackedByteArray()   # 跟範圍外的面相連的點
	outside.resize(points.size())
	var inside := PackedInt32Array()   # 整個在範圍內的三角形
	for t in range(0, indices.size() - 2, 3):
		var a := ids[indices[t]]
		var b := ids[indices[t + 1]]
		var c := ids[indices[t + 2]]
		if a < 0 and b < 0 and c < 0:
			continue
		var pa := positions[indices[t]]
		var pb := positions[indices[t + 1]]
		var pc := positions[indices[t + 2]]
		var lo := minf(pa.x, minf(pb.x, pc.x))
		var hi := maxf(pa.x, maxf(pb.x, pc.x))
		# 端板，以及前翼穿過鼻錐、連接左右兩側的面：留在車身上，兩邊因此分開
		if lo < -HALF_SPAN or hi > HALF_SPAN or (pa.z < 0.0 and lo < 0.0 and hi > 0.0):
			continue
		if a >= 0 and b >= 0 and c >= 0:
			var root := _root(parent, a)
			parent[_root(parent, b)] = root
			parent[_root(parent, c)] = root
			inside.append(t)
		else:
			for v: int in [a, b, c]:
				if v >= 0:
					outside[v] = 1
	var rejected := {}
	for i in points.size():
		if outside[i] == 1:
			rejected[_root(parent, i)] = true
	var parts := {}
	for t in inside:
		var root := _root(parent, ids[indices[t]])
		if rejected.has(root):
			continue
		if not parts.has(root):
			parts[root] = {"points": PackedVector3Array(), "triangles": PackedInt32Array(), "starts": PackedInt32Array()}
		var part: Dictionary = parts[root]
		part.starts.append(t)
		for k in 3:
			part.triangles.append(indices[t + k])
			part.points.append(positions[indices[t + k]])
	for part: Dictionary in parts.values():
		part.box = _box_of(part.points)
		var center: Vector3 = part.box.get_center()
		part.flap = Flap.REAR if center.z > 0.0 else (Flap.FRONT_LEFT if center.x < 0.0 else Flap.FRONT_RIGHT)
	if parts.is_empty():
		return {}
	return {"arrays": arrays, "indices": indices, "positions": positions, "parts": parts.values()}


static func _root(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


## 重建網格：cut 裡的表面只留下列出的三角形，其他表面照舊。
static func _keep_only(mi: MeshInstance3D, cut: Dictionary) -> void:
	var old := mi.mesh as ArrayMesh
	var mesh := ArrayMesh.new()
	for s in old.get_surface_count():
		var arrays := old.surface_get_arrays(s)
		if cut.has(s):
			if (cut[s] as PackedInt32Array).is_empty():
				continue
			arrays = CarModel.subset_arrays(arrays, arrays[Mesh.ARRAY_VERTEX], Basis.IDENTITY, cut[s])
		mesh.add_surface_from_arrays(old.surface_get_primitive_type(s), arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mi.get_active_material(s))
	# 表面編號會變，換材質的設定不能留在原本的編號上
	for s in old.get_surface_count():
		mi.set_surface_override_material(s, null)
	mi.mesh = mesh
	mi.visible = mesh.get_surface_count() > 0
