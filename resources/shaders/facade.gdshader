shader_type spatial;
// 城市大樓外牆：單位方塊 + instance 縮放，窗戶依實際公尺數以程式畫出，不需要貼圖。
// 頂點色 = 外牆顏色；夜賽時 lit_ratio 比例的窗戶亮燈。
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform float floor_height = 3.4;
uniform float bay_width = 2.6;
uniform float lit_ratio : hint_range(0.0, 1.0) = 0.0;
uniform vec4 glass_color : source_color = vec4(0.16, 0.21, 0.26, 1.0);

varying vec3 metric;      // 以公尺計的局部座標（底部 y = 0）
varying flat vec3 face;   // 局部法線
varying flat vec4 id;     // 每棟樓的亂數種子 / 高度

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	metric = (VERTEX + 0.5) * s;
	face = NORMAL;
	id = vec4(floor(MODEL_MATRIX[3].xz), s.y, s.x + s.z);
}

// 反鋸齒的矩形遮罩：f 在 [lo, hi] 內為 1
float band(float f, float lo, float hi, float w) {
	return smoothstep(lo - w, lo + w, f) * (1.0 - smoothstep(hi - w, hi + w, f));
}

void fragment() {
	vec3 wall = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 0.8;
	METALLIC = 0.0;
	if (abs(face.y) < 0.5) {
		float u = abs(face.x) > 0.5 ? metric.z : metric.x;
		float style = hash(vec3(id.xy, 3.0));
		// 三種立面：一般窗、水平長窗、玻璃帷幕
		vec2 cell = vec2(style < 0.45 ? bay_width : (style < 0.75 ? bay_width * 3.0 : bay_width * 0.6), floor_height);
		vec2 g = vec2(u, metric.y - 1.0) / cell;
		vec2 f = fract(g);
		vec2 w = fwidth(g) * 0.75 + 0.001;
		vec2 lo = style < 0.45 ? vec2(0.22, 0.28) : (style < 0.75 ? vec2(0.03, 0.3) : vec2(0.05, 0.06));
		vec2 hi = style < 0.45 ? vec2(0.78, 0.8) : (style < 0.75 ? vec2(0.97, 0.78) : vec2(0.95, 0.94));
		float win = band(f.x, lo.x, hi.x, w.x) * band(f.y, lo.y, hi.y, w.y);
		// 遠處窗格小於一個像素：淡出成平均值，避免閃爍
		vec2 area = hi - lo;
		win = mix(win, area.x * area.y, smoothstep(0.35, 0.9, max(w.x, w.y)));
		// 頂樓女兒牆不開窗
		win *= step(metric.y, id.z - 1.2);
		float r = hash(vec3(floor(g), id.x + id.y * 7.0 + face.x + face.z * 3.0));
		vec3 glass = glass_color.rgb * mix(0.7, 1.35, r);
		ALBEDO = mix(wall, glass, win);
		ROUGHNESS = mix(0.8, 0.15, win);
		METALLIC = win * 0.35;
		float lit = step(1.0 - lit_ratio, r);
		EMISSION = mix(vec3(1.0, 0.72, 0.42), vec3(0.85, 0.92, 1.0), step(0.7, fract(r * 17.0))) * win * lit * (0.15 + 0.45 * fract(r * 31.0));
	} else {
		ALBEDO = wall * 0.6;
	}
}
