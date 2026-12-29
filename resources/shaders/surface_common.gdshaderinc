// 地面 / 路面共用的 PBR 取樣：世界座標 XZ 投影 + 反重複（見 terrain_pbr.gdshader 的說明）。

struct Surf {
	vec3 albedo;
	float rough;
	vec3 n;      // 世界 XZ 平面上的 x / z 傾斜 + y
	float macro; // 大尺度雜訊
};

vec2 rot(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

Surf surf_layer(sampler2D albedo_t, sampler2D normal_t, sampler2D rough_t, vec2 uv, float angle, float normal_str) {
	Surf o;
	vec2 ruv = rot(uv, angle);
	o.albedo = texture(albedo_t, ruv).rgb;
	o.rough = texture(rough_t, ruv).r;
	vec2 t = texture(normal_t, ruv).rg * 2.0 - 1.0;
	// 圖片的「上」（綠色 +）= uv 的 -v 方向；再把貼圖空間轉回世界（反向旋轉）
	vec2 w = rot(vec2(t.x, -t.y), -angle) * normal_str;
	o.n = vec3(w.x, sqrt(max(1.0 - dot(t, t), 0.0)), w.y);
	o.macro = 0.5;
	return o;
}

Surf surf_sample(sampler2D albedo_t, sampler2D normal_t, sampler2D rough_t, sampler2D variation_t, vec2 pos,
		float tile, float second_scale, float second_angle, float var_size, float macro_str, vec3 macro_col, float normal_str) {
	vec2 uv = pos / tile;
	Surf a = surf_layer(albedo_t, normal_t, rough_t, uv, 0.0, normal_str);
	Surf b = surf_layer(albedo_t, normal_t, rough_t, uv * second_scale + vec2(0.31, 0.57), second_angle, normal_str);
	vec2 vuv = pos / var_size;
	float m = texture(variation_t, vuv).r;
	float m2 = texture(variation_t, vuv * 0.23 + vec2(0.4, 0.1)).r;
	// 兩層的混合比例（平滑過渡，不會看到接縫）
	float k = smoothstep(0.3, 0.7, m);
	a.albedo = mix(a.albedo, b.albedo, k);
	a.rough = mix(a.rough, b.rough, k);
	a.n = normalize(mix(a.n, b.n, k));
	// 大尺度明暗與色偏
	a.albedo *= 1.0 + (m2 - 0.5) * 2.0 * macro_str;
	a.albedo = mix(a.albedo, a.albedo * macro_col, smoothstep(0.45, 0.75, m2));
	a.macro = m;
	return a;
}

// 以幾何法線為基準建切線空間（坡道時也正確）
vec3 surf_normal(vec3 nt, vec3 geo) {
	vec3 N = normalize(geo);
	vec3 T = normalize(vec3(1.0, 0.0, 0.0) - N * N.x);
	vec3 B = normalize(vec3(0.0, 0.0, 1.0) - N * N.z);
	return normalize(T * nt.x + N * nt.y + B * nt.z);
}

// 溼的表面：水膜讓顏色變深、變光滑，凹處積水成鏡面。pool = 積水程度 0~1。
void surf_wet(inout vec3 albedo, inout float rough, inout vec3 n, float wetness, float pool, float absorb) {
	float p = pool * wetness;
	albedo *= mix(1.0, mix(absorb, absorb * 0.75, pool), wetness);
	rough = mix(rough, mix(0.2, 0.04, pool), wetness);
	n = normalize(mix(n, vec3(0.0, 1.0, 0.0), wetness * mix(0.45, 0.97, p)));
}

// 草地的自然變化：枯黃、踩禿、深淺不一的草，三種尺度疊在一起，並降低整體飽和度。
vec3 surf_natural(vec3 albedo, sampler2D variation_t, vec2 pos, float amount) {
	float big = texture(variation_t, pos / 170.0 + 0.13).r;
	float mid = texture(variation_t, pos / 31.0 + 0.47).r;
	float small = texture(variation_t, pos / 4.7).r;
	float l = dot(albedo, vec3(0.3, 0.6, 0.1));
	vec3 a = mix(vec3(l), albedo, 0.8);
	float dry = smoothstep(0.42, 0.72, big * 0.45 + mid * 0.35 + small * 0.2 + 0.03);
	a = mix(a, l * vec3(1.42, 1.26, 0.62), dry * 0.5);
	float lush = smoothstep(0.5, 0.75, mid * 0.5 + (1.0 - big) * 0.5);
	a *= mix(1.12, 0.82, lush);
	a *= 0.8 + small * 0.4;
	return mix(albedo, a, amount);
}
