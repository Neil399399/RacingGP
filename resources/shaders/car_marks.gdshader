shader_type spatial;
// 車身上的刮痕：疊在車身材質上面再畫一層，只在撞擊點附近看得到。由 CarModel.set_marks 設定。
render_mode blend_mix, cull_back, depth_draw_never;

const int MAX_MARKS = 8;

// 網格座標 -> 車身座標
uniform mat4 to_car = mat4(1.0);
// xyz = 撞擊點（車身座標），w = 強度 0~1（0 = 沒有）
uniform vec4 marks[8];

varying vec3 car_pos;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

void vertex() {
	car_pos = (to_car * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float wear = 0.0;
	for (int i = 0; i < MAX_MARKS; i++) {
		if (marks[i].w > 0.0) {
			// 沿車長方向拉長，像擦過去的痕跡
			vec3 d = (car_pos - marks[i].xyz) * vec3(1.0, 1.0, 0.6);
			wear = max(wear, marks[i].w * (1.0 - smoothstep(0.1, 0.35 + 0.75 * marks[i].w, length(d))));
		}
	}
	if (wear <= 0.01) {
		discard;
	}
	vec3 p = car_pos + 10.0;
	float streaks = noise(p * vec3(70.0, 70.0, 5.0));
	float patches = noise(p * 9.0);
	float cut = 1.0 - wear * 0.75;
	float scratch = smoothstep(cut, cut + 0.08, streaks * 0.6 + patches * 0.4 + 0.12);
	float dust = wear * 0.45 * patches;
	// 底漆灰的刮痕，旁邊一層黑灰
	ALBEDO = mix(vec3(0.03), vec3(0.32, 0.31, 0.3), scratch * streaks);
	ALPHA = clamp(max(scratch * 0.95, dust), 0.0, 1.0);
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
