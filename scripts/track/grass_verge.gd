@tool
class_name GrassVerge
extends RefCounted

const GROUP := &"grass_blades"
const SHADER_PATH := "res://resources/shaders/grass_blades.gdshader"
const PATCH_LENGTH := 4.0
const PATCHES_PER_CHUNK := 6
const BLADES_NEAR := 1100
const BLADES_FAR := 420
const NEAR_RANGE := 38.0
const FAR_RANGE := 95.0
const MOWN_HEIGHT := 0.055
const ROUGH_HEIGHT := 0.26
const ROUGH_WIDTH := 4.2
const RAMP_DROP := 0.5
const MAX_TERRAIN_GAP := 0.3
const GROUND_PARAMS: Array[String] = ["albedo_tex", "variation_tex", "tint", "macro_tint", "tile_size", "variation_size", "macro_strength"]


class Row:
	var inner: float
	var outer: float
	var height: float
	var on_terrain: bool

	func _init(p_inner: float, p_outer: float, p_height: float, p_on_terrain := true) -> void:
		inner = p_inner
		outer = p_outer
		height = p_height
		on_terrain = p_on_terrain

	func middle() -> float:
		return (inner + outer) * 0.5


var _env: TrackEnvironment
var _geo: TrackGeometry
var _ramp_meets_terrain := 0.0


static func show_blades(tree: SceneTree, on: bool) -> void:
	for n: Node3D in tree.get_nodes_in_group(GROUP):
		n.visible = on


func build(env: TrackEnvironment, ground: ShaderMaterial) -> void:
	_env = env
	_geo = env.geo
	_ramp_meets_terrain = _geo.runoff_width + TrackGeometry.RUNOFF_RAMP * TrackEnvironment.TERRAIN_UNDER_ROAD / RAMP_DROP
	var holder := Node3D.new()
	holder.name = "Grass"
	holder.add_to_group(GROUP)
	env.add_child(holder)
	var mat := _material(ground)
	var near := _patch_mesh(BLADES_NEAR, 1.0, mat)
	var far := _patch_mesh(BLADES_FAR, 1.9, mat)
	var steps := int(_geo.length / PATCH_LENGTH)
	for side: float in [-1.0, 1.0]:
		var rows := _rows()
		var xforms: Array[Transform3D] = []
		var data: Array[Color] = []
		var prev := _cross_section(0.0, side, rows)
		for i in steps:
			var o := (i + 1) * _geo.length / steps
			var cur := _cross_section(o, side, rows)
			for r in rows.size():
				_add_patch(xforms, data, prev[r], cur[r], rows[r], o)
			prev = cur
			if (i + 1) % PATCHES_PER_CHUNK == 0 or i == steps - 1:
				_add_chunk(holder, near, xforms, data, 0.0, NEAR_RANGE)
				_add_chunk(holder, far, xforms, data, NEAR_RANGE, FAR_RANGE)
				xforms.clear()
				data.clear()


func _rows() -> Array[Row]:
	var wall := _geo.wall_offset - _geo.road_half_width
	var first := _ramp_meets_terrain
	var third := (wall - 0.1 - first) / 3.0
	return [
		Row.new(_geo.runoff_width - (first - _geo.runoff_width), first, MOWN_HEIGHT, false),
		Row.new(first, first + third, MOWN_HEIGHT),
		Row.new(first + third, first + third * 2.0, MOWN_HEIGHT),
		Row.new(first + third * 2.0, wall - 0.1, MOWN_HEIGHT),
		Row.new(wall + 0.55, wall + 0.55 + ROUGH_WIDTH, ROUGH_HEIGHT),
		Row.new(wall + 0.55 + ROUGH_WIDTH, wall + 0.55 + ROUGH_WIDTH * 2.0, ROUGH_HEIGHT),
	]


func _cross_section(o: float, side: float, rows: Array[Row]) -> Array:
	var f := _geo.frame_at(o)
	var out := []
	for row in rows:
		out.append([_surface_point(f, side, row.inner, row.on_terrain), _surface_point(f, side, row.outer, row.on_terrain)])
	return out


func _surface_point(f: Array, side: float, from_road_edge: float, on_terrain: bool) -> Vector3:
	var p: Vector3 = f[0] + f[2] * side * (_geo.road_half_width + from_road_edge)
	if on_terrain:
		p.y = _env.terrain_surface_height(Vector2(p.x, p.z))
	return p


func _add_patch(xforms: Array[Transform3D], data: Array[Color], a: Array, b: Array, row: Row, o: float) -> void:
	var a_in: Vector3 = a[0]
	var a_out: Vector3 = a[1]
	var b_in: Vector3 = b[0]
	var b_out: Vector3 = b[1]
	var center := (a_in + a_out + b_in + b_out) * 0.25
	var across := (a_out + b_out - a_in - b_in) * 0.5
	var along := (b_in + b_out - a_in - a_out) * 0.5
	var forward: Vector3 = _geo.frame_at(o)[1]
	if along.dot(forward) < PATCH_LENGTH * 0.2 or _env.track.bounds.on_bridge(o):
		return
	var flat := Vector2(center.x, center.z)
	var lateral := _geo.road_half_width + row.middle()
	if _env.dist_to_track(flat, lateral + 1.0) < lateral - 0.6 or not _env._is_free(flat, 1.0):
		return
	var terrain_gap := center.y - _env.terrain_surface_height(flat)
	if terrain_gap < -MAX_TERRAIN_GAP or (row.on_terrain and terrain_gap > MAX_TERRAIN_GAP):
		return
	var twist := a_in.y + b_out.y - a_out.y - b_in.y
	xforms.append(Transform3D(Basis(across, Vector3.UP, along), center))
	data.append(Color(row.middle(), row.outer - row.inner, twist, row.height))


func _add_chunk(holder: Node3D, mesh: Mesh, xforms: Array[Transform3D], data: Array[Color], from: float, to: float) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_custom_data(i, data[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 1.0
	mmi.visibility_range_begin = from
	mmi.visibility_range_end = to
	holder.add_child(mmi)


func _material(ground: ShaderMaterial) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER_PATH)
	for param in GROUND_PARAMS:
		m.set_shader_parameter(param, ground.get_shader_parameter(param))
	m.set_shader_parameter(&"runoff_width", _geo.runoff_width)
	m.set_shader_parameter(&"runoff_blend_start", _geo.runoff_width * Track.RUNOFF_BLEND_START)
	m.set_shader_parameter(&"ramp_slope", RAMP_DROP / TrackGeometry.RUNOFF_RAMP)
	m.set_shader_parameter(&"ramp_end", _ramp_meets_terrain)
	m.set_shader_parameter(&"fade_end", FAR_RANGE - 12.0)
	return m


func _patch_mesh(blades: int, width_scale: float, mat: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var verts := PackedVector3Array()
	var blade := PackedVector2Array()
	var local := PackedVector2Array()
	var look := PackedColorArray()
	var tuft := Vector2.ZERO
	for i in blades:
		if i % 5 == 0:
			tuft = Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5))
		var root := (tuft + Vector2(rng.randf_range(-0.03, 0.03), rng.randf_range(-0.03, 0.03))).clamp(Vector2(-0.5, -0.5), Vector2(0.5, 0.5))
		var traits := Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
		for corner: Vector2 in [Vector2(-width_scale, 0), Vector2(width_scale, 0), Vector2(0, 1)]:
			verts.append(Vector3(root.x, 0, root.y))
			blade.append(corner)
			local.append(root)
			look.append(traits)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = blade
	arrays[Mesh.ARRAY_TEX_UV2] = local
	arrays[Mesh.ARRAY_COLOR] = look
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	return mesh
