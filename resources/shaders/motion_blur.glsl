#[compute]
#version 450
// 攝影機動態模糊：由深度還原每個像素上一幀在畫面上的位置，沿移動方向取樣平均。
// 落在車身方盒內的像素改用車子自己的移動量，所以跟著攝影機走的車身（與附近的對手車）保持清晰；
// 背景取樣時略過車身像素，車子的顏色不會被抹到路面上。
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D color_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D dest;
layout(set = 0, binding = 3, std140) uniform Params {
	mat4 to_prev_world;   // 目前 NDC → 上一幀裁切座標（靜止的場景）
	mat4 to_prev_car;     // 同上，但跟著車子移動
	mat4 to_car;          // 目前 NDC → 車身局部座標（齊次）
	vec4 box_min;
	vec4 box_max;
	vec4 config;          // x = 模糊量, y = 取樣數, z = 最大長度（佔畫面高度）, w = 對手車數
	mat4 to_prev_rival[5];
	mat4 to_rival[5];
} p;
layout(push_constant, std430) uniform Push {
	ivec2 size;
	int copy_back;
	int pad;
} push;

vec4 ndc_at(vec2 uv) {
	// 引擎給的投影矩陣已換成 Vulkan 慣例：y 向下、反向 Z（1 = 近平面、0 = 遠平面）
	float d = max(textureLod(depth_tex, uv, 0.0).r, 1e-6);
	return vec4(uv * 2.0 - 1.0, d, 1.0);
}

bool in_box(mat4 to_local, vec4 ndc) {
	vec4 l = to_local * ndc;
	vec3 v = l.xyz / l.w;
	return all(greaterThan(v, p.box_min.xyz)) && all(lessThan(v, p.box_max.xyz));
}

// 這個像素屬於：-1 = 場景，0 = 玩家的車，1~5 = 對手車
int owner_of(vec4 ndc) {
	if (in_box(p.to_car, ndc)) {
		return 0;
	}
	int n = int(p.config.w);
	for (int i = 0; i < n; i++) {
		if (in_box(p.to_rival[i], ndc)) {
			return i + 1;
		}
	}
	return -1;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(px, push.size))) {
		return;
	}
	vec2 uv = (vec2(px) + 0.5) / vec2(push.size);
	vec4 center = textureLod(color_tex, uv, 0.0);
	if (push.copy_back == 1) {
		imageStore(dest, px, center);
		return;
	}
	vec4 ndc = ndc_at(uv);
	int id = owner_of(ndc);
	vec4 prev = (id < 0 ? p.to_prev_world : (id == 0 ? p.to_prev_car : p.to_prev_rival[id - 1])) * ndc;
	if (prev.w <= 0.0) {
		imageStore(dest, px, center);
		return;
	}
	vec2 prev_uv = prev.xy / prev.w * 0.5 + 0.5;
	vec2 vel = (uv - prev_uv) * p.config.x;
	float aspect = float(push.size.x) / float(push.size.y);
	float len = length(vel * vec2(aspect, 1.0));
	if (len * float(push.size.y) < 0.75) {
		imageStore(dest, px, center);
		return;
	}
	vel *= min(1.0, p.config.z / len);
	int n = int(p.config.y);
	// 交錯梯度雜訊：把取樣間隔打散，少量取樣也看不到分層
	float jitter = fract(52.9829189 * fract(dot(vec2(px), vec2(0.06711056, 0.00583715))));
	vec3 sum = center.rgb;
	float w = 1.0;
	for (int i = 0; i < n; i++) {
		vec2 s = uv + vel * ((float(i) + jitter) / float(n) - 0.5);
		if (any(lessThan(s, vec2(0.0))) || any(greaterThan(s, vec2(1.0)))) {
			continue;
		}
		if (owner_of(ndc_at(s)) != id) {
			continue;
		}
		sum += textureLod(color_tex, s, 0.0).rgb;
		w += 1.0;
	}
	imageStore(dest, px, vec4(sum / w, center.a));
}
