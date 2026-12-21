shader_type spatial;
// 地面 / 路面用的 PBR 著色器（柏油、緩衝區、草地、沙地、混凝土）。
// - 以世界座標 XZ 投影貼圖，不依賴網格 UV（CSG 擠出的路面、超大地面都能用）。
// - 反重複（anti-tiling）：同一張貼圖再用旋轉 + 不同比例取樣一次，用低頻雜訊混合，
//   再加上大尺度明暗變化，遠看不會出現明顯的格子紋。
// - 法線貼圖用 OpenGL 慣例（Poly Haven nor_gl / ambientCG NormalGL）。
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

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

varying vec3 world_pos;
varying vec3 world_nrm;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec2 rot(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

// 取樣一層：回傳 albedo、粗糙度，並把法線（世界 XZ 平面上的 x/z 傾斜 + y）寫到 n
vec3 layer(vec2 uv, float angle, out float rough, out vec3 n) {
	vec2 ruv = rot(uv, angle);
	vec3 a = texture(albedo_tex, ruv).rgb;
	rough = texture(roughness_tex, ruv).r;
	vec2 t = texture(normal_tex, ruv).rg * 2.0 - 1.0;
	// 圖片的「上」（綠色 +）= uv 的 -v 方向；再把貼圖空間轉回世界（反向旋轉）
	vec2 w = rot(vec2(t.x, -t.y), -angle) * normal_strength;
	n = vec3(w.x, sqrt(max(1.0 - dot(t, t), 0.0)), w.y);
	return a;
}

void fragment() {
	vec2 uv = world_pos.xz / tile_size;
	float r1;
	float r2;
	vec3 n1;
	vec3 n2;
	vec3 a1 = layer(uv, 0.0, r1, n1);
	vec3 a2 = layer(uv * detail_scale + vec2(0.31, 0.57), detail_angle, r2, n2);

	vec2 vuv = world_pos.xz / variation_size;
	float m = texture(variation_tex, vuv).r;
	float m2 = texture(variation_tex, vuv * 0.23 + vec2(0.4, 0.1)).r;
	// 兩層的混合比例（平滑過渡，不會看到接縫）
	float k = smoothstep(0.3, 0.7, m);
	vec3 alb = mix(a1, a2, k);
	float rough = mix(r1, r2, k);
	vec3 nt = normalize(mix(n1, n2, k));

	// 大尺度明暗與色偏
	alb *= 1.0 + (m2 - 0.5) * 2.0 * macro_strength;
	alb = mix(alb, alb * macro_tint.rgb, smoothstep(0.45, 0.75, m2));
	ALBEDO = alb * tint.rgb;
	ROUGHNESS = clamp(rough * roughness_scale + roughness_offset, 0.04, 1.0);
	SPECULAR = specular_amount;

	// 以幾何法線為基準建切線空間（坡道時也正確）
	vec3 N = normalize(world_nrm);
	vec3 T = normalize(vec3(1.0, 0.0, 0.0) - N * N.x);
	vec3 B = normalize(vec3(0.0, 0.0, 1.0) - N * N.z);
	vec3 nw = normalize(T * nt.x + N * nt.y + B * nt.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
