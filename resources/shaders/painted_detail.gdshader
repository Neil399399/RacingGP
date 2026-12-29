shader_type spatial;
// 有頂點色的程序化物件（路緣石、起終點線、護牆、看台、維修區）用的著色器：
// 顏色來自頂點色，表面細節（顆粒、髒污、法線、粗糙度）來自真實的混凝土 PBR 貼圖，
// 以世界座標三平面投影（triplanar），不需要 UV。
render_mode blend_mix, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_roughness : hint_roughness_gray, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_size = 2.0;
// 細節貼圖的平均亮度（用來把細節正規化成 1 左右的乘數）
uniform float detail_mean = 0.45;
uniform float detail_strength : hint_range(0.0, 1.0) = 0.45;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.6;
// 漆面粗糙度：最終 = mix(paint_roughness, 貼圖粗糙度, roughness_detail)
uniform float paint_roughness : hint_range(0.0, 1.0) = 0.55;
uniform float roughness_detail : hint_range(0.0, 1.0) = 0.5;

uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec2 nm(vec2 uv) {
	return (texture(detail_normal, uv).rg * 2.0 - 1.0) * normal_strength;
}

void fragment() {
	vec3 N = normalize(world_nrm);
	vec3 w = pow(abs(N), vec3(4.0));
	w /= (w.x + w.y + w.z);
	vec3 p = world_pos / tile_size;
	vec2 uvx = p.zy;
	vec2 uvy = p.xz;
	vec2 uvz = p.xy;
	float lum = 0.0;
	float rough = 0.0;
	vec3 nw = vec3(0.0);
	// 每個投影面只在權重夠大時取樣（省下大部分像素的貼圖讀取）
	if (w.x > 0.01) {
		lum += dot(texture(detail_albedo, uvx).rgb, vec3(0.333)) * w.x;
		rough += texture(detail_roughness, uvx).r * w.x;
		vec2 t = nm(uvx);
		nw += vec3(0.0, -t.y, t.x) * w.x;
	}
	if (w.y > 0.01) {
		lum += dot(texture(detail_albedo, uvy).rgb, vec3(0.333)) * w.y;
		rough += texture(detail_roughness, uvy).r * w.y;
		vec2 t = nm(uvy);
		nw += vec3(t.x, 0.0, -t.y) * w.y;
	}
	if (w.z > 0.01) {
		lum += dot(texture(detail_albedo, uvz).rgb, vec3(0.333)) * w.z;
		rough += texture(detail_roughness, uvz).r * w.z;
		vec2 t = nm(uvz);
		nw += vec3(t.x, -t.y, 0.0) * w.z;
	}
	float d = mix(1.0, clamp(lum / detail_mean, 0.4, 1.6), detail_strength);
	ALBEDO = COLOR.rgb * d * mix(1.0, 0.75, wetness);
	SPECULAR = 0.35;
	ROUGHNESS = mix(mix(paint_roughness, rough, roughness_detail), 0.16, wetness * 0.85);
	// 擾動量只保留與表面垂直的分量，加回幾何法線
	nw -= N * dot(nw, N);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(N + nw), 0.0)).xyz);
}
