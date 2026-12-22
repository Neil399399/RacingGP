shader_type spatial;
// 3D 賽道模型的底座：深藍地面 + 淡淡的街道網（Voronoi 邊界），越遠越暗。
render_mode unshaded, shadows_disabled;

uniform vec4 near_color : source_color = vec4(0.055, 0.14, 0.27, 1.0);
uniform vec4 far_color : source_color = vec4(0.012, 0.022, 0.05, 1.0);
uniform vec4 road_color : source_color = vec4(0.36, 0.58, 0.8, 1.0);
uniform float street_scale = 0.42;
uniform vec2 seed = vec2(0.0);

varying vec2 pos;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float street(vec2 x) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	vec2 mr = vec2(0.0);
	float md = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 r = g + hash2(n + g) - f;
			float d = dot(r, r);
			if (d < md) {
				md = d;
				mr = r;
			}
		}
	}
	md = 8.0;
	for (int j = -2; j <= 2; j++) {
		for (int i = -2; i <= 2; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 r = g + hash2(n + g) - f;
			if (dot(mr - r, mr - r) > 0.0001) {
				md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
			}
		}
	}
	return md;
}

float street_line(vec2 p, float width) {
	float d = street(p);
	float aa = length(vec2(fwidth(p.x), fwidth(p.y))) * 0.7;
	return 1.0 - smoothstep(width, width + aa, d);
}

void vertex() {
	pos = VERTEX.xz;
}

void fragment() {
	float r = length(pos);
	vec3 c = mix(near_color.rgb, far_color.rgb, smoothstep(2.0, 15.0, r));
	vec2 bend = 0.35 * vec2(sin(pos.y * 0.7), sin(pos.x * 0.6));  // 讓街道有點彎
	// 大路 + 較淡的小路；小路只出現在部分區域，看起來才像地圖而不是磁磚
	float major = street_line((pos + bend) * street_scale * 0.6 + seed, 0.004);
	float minor = street_line((pos + bend) * street_scale * 1.9 + seed.yx, 0.007);
	float area = smoothstep(-0.2, 0.7, sin(pos.x * 0.8 + seed.x) * sin(pos.y * 0.7 + seed.y));
	float line = max(major * 0.26, minor * 0.13 * area);
	c = mix(c, road_color.rgb, line * (1.0 - smoothstep(6.0, 15.0, r)));
	ALBEDO = c;
}
