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
