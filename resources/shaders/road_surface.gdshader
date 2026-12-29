shader_type spatial;
// 賽道柏油：terrain_pbr 的柏油，再依路面座標疊上白色邊線、賽車線上的胎膠與胎痕、鋪設接縫、路邊砂塵。
// UV = (距中心線的橫向距離, 沿線距離) 公尺；UV2 = (賽車線的橫向位置, 胎膠濃度 0~1)。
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

uniform float half_width = 7.0;
uniform float line_width = 0.15;
uniform float line_inset = 0.12;
// 胎膠把柏油染黑的程度
uniform float rubber_strength : hint_range(0.0, 1.0) = 0.75;
// 左右輪距的一半
uniform float wheel_offset = 0.8;
// 舊化：分幅鋪設的色差、補過的路面、骨材磨白（0 = 關）
uniform float aged : hint_range(0.0, 1.0) = 0.0;
// 路面的潮溼程度（0 = 乾）
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// 反鋸齒的細線：中心 c、半寬 h
float stripe(float x, float c, float h) {
	float w = fwidth(x) + 0.004;
	return clamp((h - abs(x - c)) / w + 0.5, 0.0, 1.0) * min(1.0, 2.0 * h / w);
}

float gauss(float x, float s) {
	return exp(-0.5 * x * x / (s * s));
}

void fragment() {
	Surf s = surf_sample(albedo_tex, normal_tex, roughness_tex, variation_tex, world_pos.xz,
			tile_size, detail_scale, detail_angle, variation_size, macro_strength, macro_tint.rgb, normal_strength);
	vec3 alb = s.albedo * tint.rgb;
	float rough = s.rough * roughness_scale + roughness_offset;
	float lat = UV.x;
	float dist = UV.y;
	float off = lat - UV2.x;

	if (aged > 0.0) {
		// 三幅鋪設，每幅、每一段（約 90 m）的灰階略有不同；交界處略為不規則
		float lane = floor((lat + half_width) / (half_width * 0.667) + (s.macro - 0.5) * 0.06);
		float batch = fract(sin(dot(vec2(lane, floor(dist / 90.0 + lane * 0.37)), vec2(12.9898, 78.233))) * 43758.5453);
		alb *= 1.0 + (batch - 0.5) * 0.30 * aged;
		// 磨白的骨材：路面偏中性灰、亮部更亮
		float grey = dot(alb, vec3(0.333));
		alb = mix(alb, vec3(grey) * vec3(1.0, 1.0, 1.02) * 1.12, 0.75 * aged);
		// 油漬 / 水漬的中尺度斑駁
		float stain = texture(variation_tex, world_pos.xz / 11.0).r;
		alb *= 1.0 + (stain - 0.5) * 0.5 * aged;
		rough += (stain - 0.5) * 0.25 * aged;
	}

	// 沿行駛方向拉長的雜訊 → 一條條的胎痕
	float streak = texture(variation_tex, vec2(lat * 0.21, dist * 0.0021)).r;
	float fine = texture(variation_tex, vec2(lat * 0.83 + 0.37, dist * 0.0067)).r;
	float tracks = gauss(off - wheel_offset, 0.34) + gauss(off + wheel_offset, 0.34);
	float groove = gauss(off, 1.7);
	float rubber = UV2.y * clamp(groove * 0.6 + tracks * 0.45, 0.0, 1.0);
	rubber *= mix(0.55, 1.25, smoothstep(0.3, 0.7, streak)) * mix(0.8, 1.15, fine);
	rubber = clamp(rubber, 0.0, 1.0);
	alb *= 1.0 - rubber * rubber_strength;
	rough = mix(rough, rough * 0.72, rubber);
	s.n = normalize(mix(s.n, vec3(0.0, 1.0, 0.0), rubber * 0.45));

	// 沒人走的路邊：細砂與橡膠屑，顏色偏淡
	float dusty = smoothstep(half_width * 0.45, half_width, abs(lat)) * (1.0 - groove) * smoothstep(0.25, 0.75, s.macro);
	alb = mix(alb, vec3(0.2, 0.185, 0.165), dusty * 0.3);

	// 鋪設時的縱向接縫
	float seam = stripe(abs(lat + 0.35), half_width * 0.36, 0.018) * 0.4;
	alb *= 1.0 - seam;

	// 白色邊線（略有磨損）
	float edge = stripe(abs(lat), half_width - line_inset - line_width * 0.5, line_width * 0.5);
	edge *= mix(0.7, 1.0, smoothstep(0.2, 0.5, fine));
	alb = mix(alb, vec3(0.74, 0.74, 0.71), edge);
	rough = mix(rough, 0.6, edge);

	if (wetness > 0.0) {
		// 積水：路邊低處、輪胎壓出的溝；賽車線上的水被輪胎帶走，比較乾
		float low = texture(variation_tex, vec2(lat * 0.045, dist * 0.011) + 0.21).r * 0.65 + s.macro * 0.35;
		float pool = smoothstep(0.42, 0.60, low + smoothstep(half_width * 0.4, half_width, abs(lat)) * 0.12 - groove * 0.07);
		surf_wet(alb, rough, s.n, wetness, pool, 0.55);
	}
	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	SPECULAR = specular_amount;
	NORMAL = normalize((VIEW_MATRIX * vec4(surf_normal(s.n, world_nrm), 0.0)).xyz);
}
