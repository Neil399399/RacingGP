extends Node
## 畫質設定（低 / 中 / 高），存在 user://settings.cfg。
## - 低：iPad（Mobile 渲染器）固定用這一級；電腦上給內顯用。
## - 中：接觸陰影（SSAO）、四段陰影、夜賽逐盞照明、動態模糊。
## - 高：再加間接光（SSIL）、更細的陰影與更平滑的動態模糊。
## 玩家沒有自己選過時，依顯示卡種類決定預設值，跑不動時 Race 會自動降一級。

signal changed(quality: int)

enum Quality { LOW, MEDIUM, HIGH }

const SAVE_FILE := "settings.cfg"
const NAMES: Array[String] = ["LOW", "BALANCED", "HIGH"]

var quality: int = Quality.LOW:
	set(v):
		v = clampi(v, Quality.LOW, Quality.HIGH if supports_effects() else Quality.LOW)
		if v == quality:
			return
		quality = v
		changed.emit(quality)

## 玩家自己選過畫質：不再自動降級
var user_chosen := false


func _enter_tree() -> void:
	load_saved()


func load_saved() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SaveFolder.file(SAVE_FILE)) == OK and cfg.has_section_key("graphics", "quality"):
		user_chosen = true
		quality = int(cfg.get_value("graphics", "quality"))
	else:
		user_chosen = false
		var discrete := RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
		quality = Quality.HIGH if discrete else Quality.MEDIUM


## SSAO、逐盞照明等效果需要 Forward+；Mobile / Compatibility 只有「低」。
static func supports_effects() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


func quality_name() -> String:
	return NAMES[quality]


## 選單用：切到下一級並記住。
func cycle() -> void:
	quality = (quality + 1) % NAMES.size()
	user_chosen = true
	var cfg := ConfigFile.new()
	cfg.load(SaveFolder.file(SAVE_FILE))
	cfg.set_value("graphics", "quality", quality)
	cfg.save(SaveFolder.file(SAVE_FILE))


## 把目前畫質套到比賽場景。
func apply(viewport: Viewport, env: Environment, sun: DirectionalLight3D) -> void:
	var effects := quality > Quality.LOW
	var high := quality == Quality.HIGH
	viewport.msaa_3d = Viewport.MSAA_4X if effects or not supports_effects() else Viewport.MSAA_2X
	env.ssao_enabled = effects
	env.ssil_enabled = high
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if effects else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 260.0 if effects else 180.0
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 8192][quality], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if high else (RenderingServer.SHADOW_QUALITY_SOFT_LOW if effects else RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW))
