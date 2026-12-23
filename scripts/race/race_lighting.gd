class_name RaceLighting
extends RefCounted
## 比賽場景的天空、太陽與夜賽照明；單人比賽和分割畫面共用。

## HDRI 天空（Poly Haven，CC0）。sun_uv = 全景圖中太陽（夜晚為月亮）的位置，
## 用 tools 量出來；執行時把天空轉到場景太陽的方位，並把 Sun 的仰角改成和 HDRI 一致，
## 讓陰影方向 / 長度和天空裡看到的太陽吻合。
const SKIES := {
	"day": {"path": "res://assets/sky/kloofendal_48d_partly_cloudy_puresky_4k.hdr", "sun_uv": Vector2(0.5952, 0.2340), "exposure": 1.05},
	"night": {"path": "res://assets/sky/qwantani_night_puresky_2k.hdr", "sun_uv": Vector2(0.7207, 0.0845), "exposure": 0.02},
}


## 依賽道設定日 / 夜、天空與太陽。
static func apply(def: TrackDefinition, we: WorldEnvironment, sun: DirectionalLight3D) -> void:
	var env := we.environment.duplicate(true) as Environment
	we.environment = env
	var cfg: Dictionary = SKIES["night" if def.night else "day"]
	var sky_mat := env.sky.sky_material as ShaderMaterial
	if sky_mat:
		sky_mat.set_shader_parameter(&"panorama", load(cfg.path))
		sky_mat.set_shader_parameter(&"exposure", cfg.exposure)
		_align_sun(sun, sky_mat, cfg.sun_uv)
	if def.night:
		sky_mat.set_shader_parameter(&"ground_color", Color(0.02, 0.02, 0.03))
		# 夜賽都是有大型照明的賽道：從月亮方向（接近正上方）照下的偏暖白光當補光，
		# 亮度依畫質在 set_floodlights() 決定（低畫質沒有逐盞照明，全靠它）
		sun.light_color = Color(1.0, 0.94, 0.86)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.55, 0.55, 0.62)
		env.fog_light_color = Color(0.08, 0.08, 0.12)
		env.fog_aerial_perspective = 0.0
		env.glow_intensity = 0.9
		env.glow_hdr_threshold = 0.9
	elif def.style == TrackDefinition.Style.DESERT:
		sky_mat.set_shader_parameter(&"ground_color", Color(0.55, 0.45, 0.32))
		env.fog_light_color = Color(0.9, 0.82, 0.7)
		sun.light_energy = 2.9


## 太陽方位沿用場景中 Sun 的方位（調好的陰影角度），仰角改用 HDRI 中的太陽仰角，
## 再旋轉天空讓 HDRI 的太陽剛好在這個方向。
static func _align_sun(sun: DirectionalLight3D, sky_mat: ShaderMaterial, sun_uv: Vector2) -> void:
	# hdri_sky.gdshader 的投影：u = atan(x, -z) / TAU + 0.5，v = acos(y) / PI
	var phi := (sun_uv.x - 0.5) * TAU
	var elev := (0.5 - sun_uv.y) * PI
	var tex_dir := Vector3(sin(phi) * cos(elev), sin(elev), -cos(phi) * cos(elev))
	var to_sun := sun.global_transform.basis.z.normalized()  # 光沿 -Z 照射
	var flat := Vector2(to_sun.x, to_sun.z)
	if flat.length() < 0.01:
		flat = Vector2(0.0, -1.0)
	flat = flat.normalized()
	var sun_dir := Vector3(flat.x * cos(elev), sin(elev), flat.y * cos(elev))
	sun.global_transform.basis = Basis.looking_at(-sun_dir)
	# 著色器把視線在 xz 平面上旋轉 rotation 後才查表
	var rot := Vector2(tex_dir.x, tex_dir.z).angle() - flat.angle()
	sky_mat.set_shader_parameter(&"rotation", rot)


## 夜賽：on = 逐盞照明，off = 全靠一片補光（省效能）。日賽沒有作用。
static func set_floodlights(def: TrackDefinition, tree: SceneTree, env: Environment, sun: DirectionalLight3D, on: bool) -> void:
	if def.night:
		for l: Node3D in tree.get_nodes_in_group(TrackEnvironment.FLOODLIGHT_GROUP):
			l.visible = on
		# 有逐盞照明時，整片的補光只留一點
		sun.light_energy = 0.22 if on else 0.9
		env.ambient_light_energy = 0.4 if on else 0.8
