class_name SceneLook
extends RefCounted
## 樣品用：在建立比賽場景之前套上不同的賽道 / 環境外觀，和現在的畫面比較。遊戲本身不會用到。
## - now：現在的樣子
## - dry：同樣的晴天，只換材質（路面、草地、樹葉、霧）
## - wet：dry 再加陰天的天空、溼的路面和較濃的霧
## - wet_ssr：wet 再加螢幕空間反射（只有「高」畫質考慮）

const MATS := "res://resources/materials/"
static var _keep: Array = []


static func before_race(look: String) -> void:
	if look == "now":
		return
	var wet := 1.0 if look.begins_with("wet") else 0.0
	var set_params := func(file: String, params: Dictionary) -> void:
		var m := load(MATS + file) as ShaderMaterial
		for k: String in params:
			m.set_shader_parameter(k, params[k])
		_keep.append(m)
	set_params.call("asphalt.tres", {"aged": 1.0, "wetness": wet})
	set_params.call("runoff.tres", {"wetness": wet, "ground_natural": 1.0})
	set_params.call("grass.tres", {"natural": 1.0, "wetness": wet})
	set_params.call("vertex_color.tres", {"wetness": wet})
	# 樹葉貼圖換成細葉版：同一張尺寸、同樣的網格
	var fine := load("res://assets/textures/trackside/foliage_fine.png") as Texture2D
	fine.take_over_path("res://assets/textures/trackside/foliage.png")
	_keep.append(fine)


static func after_race(look: String, race: Race) -> void:
	if look == "now":
		return
	var env := (race.get_node(^"WorldEnvironment") as WorldEnvironment).environment
	env.adjustment_saturation = 1.0
	env.fog_density = 0.0009
	if not look.begins_with("wet"):
		return
	var sun := race.get_node(^"Sun") as DirectionalLight3D
	var sky := env.sky.sky_material as ShaderMaterial
	sky.set_shader_parameter(&"panorama", load("res://assets/sky/overcast_soil_puresky_2k.hdr"))
	sky.set_shader_parameter(&"exposure", 1.0)
	sky.set_shader_parameter(&"ground_color", Color(0.2, 0.2, 0.2))
	sun.light_energy = 0.25
	sun.light_color = Color(0.9, 0.95, 1.0)
	sun.light_angular_distance = 6.0
	env.adjustment_saturation = 0.85
	env.ambient_light_energy = 1.0
	env.fog_density = 0.0028
	env.fog_light_color = Color(0.62, 0.65, 0.68)
	env.fog_aerial_perspective = 0.3
	env.fog_sky_affect = 0.25
	env.ssr_enabled = look == "wet_ssr"
