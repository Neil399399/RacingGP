shader_type spatial;
// 緩衝區：柏油往外不規則地被草 / 沙蓋過，和外面的地面自然相接。
// UV = (離路面邊緣的距離, 沿線距離) 公尺。
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://resources/shaders/surface_common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_gray, filter_linear_mipmap_anisotropic, repeat_enable;
// 大尺度變化用的無縫雜訊（R 通道）
uniform sampler2D variation_tex : filter_linear_mipmap, repeat_enable;

uniform vec4 tint : source_color = vec4(1.0);
// 貼圖一格代表的實際尺寸（公尺）
uniform float tile_size = 2.0;
// 第二層取樣的比例與旋轉（反重複）
uniform float detail_scale = 0.37;
uniform float detail_angle = 0.9;
uniform float variation_size = 90.0;
// 大尺度明暗起伏幅度（0 = 無）
uniform float macro_strength : hint_range(0.0, 1.0) = 0.25;
// 大尺度色偏（例如草地局部偏黃）
uniform vec4 macro_tint : source_color = vec4(1.0);
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_scale : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_offset : hint_range(-1.0, 1.0) = 0.0;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;

// 外側的地面（草地 / 沙地）；參數由 Track 從該賽道的地面材質複製過來
uniform sampler2D ground_albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ground_roughness_tex : hint_roughness_gray, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 ground_tint : source_color = vec4(1.0);
uniform vec4 ground_macro_tint : source_color = vec4(1.0);
uniform float ground_tile_size = 2.0;
uniform float ground_detail_scale = 0.37;
uniform float ground_variation_size = 90.0;
uniform float ground_macro_strength = 0.25;
uniform float ground_normal_strength = 1.0;
uniform float ground_specular = 0.5;
// 從路邊算起多遠開始變成地面；0 = 不混合（街道賽）
uniform float blend_start = 0.0;

// 潮溼程度（0 = 乾）、地面的自然變化（見 terrain_pbr.gdshader）
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float ground_natural : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	Surf s = surf_sample(albedo_tex, normal_tex, roughness_tex, variation_tex, world_pos.xz,
			tile_size, detail_scale, detail_angle, variation_size, macro_strength, macro_tint.rgb, normal_strength);
	vec3 alb = s.albedo * tint.rgb;
	float rough = s.rough * roughness_scale + roughness_offset;
	float spec = specular_amount;
	float grassy = 0.0;
	if (blend_start > 0.0) {
		float ragged = texture(variation_tex, world_pos.xz / 7.0).r - 0.5 + (texture(variation_tex, world_pos.xz / 1.3).r - 0.5) * 0.5;
		float k = smoothstep(-0.12, 0.12, (UV.x - blend_start) * 0.35 + ragged);
		if (k > 0.001) {
			Surf g = surf_sample(ground_albedo_tex, ground_normal_tex, ground_roughness_tex, variation_tex, world_pos.xz,
					ground_tile_size, ground_detail_scale, detail_angle, ground_variation_size, ground_macro_strength,
					ground_macro_tint.rgb, ground_normal_strength);
			vec3 ga = g.albedo * ground_tint.rgb;
			if (ground_natural > 0.0) {
				ga = surf_natural(ga, variation_tex, world_pos.xz, ground_natural);
			}
			grassy = k;
			alb = mix(alb, ga, k);
			rough = mix(rough, g.rough, k);
			s.n = normalize(mix(s.n, g.n, k));
			spec = mix(spec, ground_specular, k);
		}
	}
	if (wetness > 0.0) {
		float pool = smoothstep(0.52, 0.68, texture(variation_tex, world_pos.xz / 23.0).r) * (1.0 - grassy);
		vec3 wa = alb;
		float wr = rough;
		vec3 wn = s.n;
		surf_wet(wa, wr, wn, wetness, pool, 0.55);
		alb = mix(wa, alb * mix(1.0, 0.85, wetness), grassy);
		rough = mix(wr, mix(rough, 0.55, wetness), grassy);
		s.n = normalize(mix(wn, s.n, grassy));
	}
	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	SPECULAR = spec;
	NORMAL = normalize((VIEW_MATRIX * vec4(surf_normal(s.n, world_nrm), 0.0)).xyz);
}
