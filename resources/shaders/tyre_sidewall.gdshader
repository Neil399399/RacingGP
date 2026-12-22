shader_type spatial;
render_mode cull_disabled;
// 輪胎：胎壁用配方貼圖（assets/tyres），胎面保留車模原本的貼圖。
// 胎壁 UV 由幾何算出，與車模的 UV 無關：半徑 → U，繞輪軸的角度 → V。
// 輪軸不一定沿 X：車模的前輪有外傾角。

uniform sampler2D sidewall_tex : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_albedo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 base_color : source_color = vec4(1.0);
uniform float base_roughness = 0.6;
/// 網格座標 → 車身座標（車頭 -Z、車身右側 +X）
uniform mat4 to_car = mat4(1.0);
/// 四顆輪胎的中心（xyz）與半徑（w）；同一個網格裡可能有四顆，取最近的
uniform vec4 wheels[4];
/// 四顆輪胎的輪軸方向（單位向量，朝 +X 那一側）
uniform vec3 axles[4];

varying vec3 car_pos;

void vertex() {
	car_pos = (to_car * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 wheel = wheels[0];
	vec3 axle = axles[0];
	for (int i = 1; i < 4; i++) {
		if (distance(car_pos, wheels[i].xyz) < distance(car_pos, wheel.xyz)) {
			wheel = wheels[i];
			axle = axles[i];
		}
	}
	vec3 p = car_pos - wheel.xyz;
	// 換成輪子自己的座標：along 沿輪軸，radial 垂直輪軸
	float along = dot(p, axle);
	vec3 radial = p - along * axle;
	vec3 up = normalize(cross(vec3(0.0, 0.0, 1.0), axle));
	vec3 back = cross(axle, up);
	float r = length(radial) / wheel.w;

	// 素材包剖面：r 0.70 → U 0.080，r 0.90 → U 0.131；內側胎壁對稱（U 和為 0.458）
	float u = 0.080 + (r - 0.70) * 0.2455;
	if (along < 0.0) {
		u = 0.458 - u;
	}
	// 貼圖只保留原圖左側 1792 / 4096
	u /= 0.4375;
	float v = atan(dot(radial, back), dot(radial, up)) / TAU + 0.5;
	vec2 uv = vec2(u, v);
	// atan 在 ±π 會跳一圈，微分要扣掉，否則接縫會取到最小的 mipmap
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	dx.y -= round(dx.y);
	dy.y -= round(dy.y);
	vec3 side = textureGrad(sidewall_tex, uv, dx, dy).rgb;

	vec3 tread = texture(base_albedo, UV).rgb * base_color.rgb;
	float is_tread = smoothstep(0.885, 0.905, r);
	ALBEDO = mix(side, tread, is_tread);
	ROUGHNESS = base_roughness;
	SPECULAR = 0.3;
	// 車模的法線貼圖在胎壁上壓有原本的字樣，只用在胎面
	NORMAL_MAP = texture(base_normal, UV).rgb;
	NORMAL_MAP_DEPTH = is_tread;
}
