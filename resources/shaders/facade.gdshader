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

// 平滑的值雜訊（牆面髒污）
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(vec3(i, 1.0)), hash(vec3(i + vec2(1.0, 0.0), 1.0)), f.x),
			mix(hash(vec3(i + vec2(0.0, 1.0), 1.0)), hash(vec3(i + vec2(1.0, 1.0), 1.0)), f.x), f.y);
}

void fragment() {
	vec3 wall = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 0.85;
	METALLIC = 0.0;
	if (abs(face.y) < 0.5) {
		float u = abs(face.x) > 0.5 ? metric.z : metric.x;
		float style = hash(vec3(id.xy, 3.0));
		// 牆面：大片色差 + 往下流的水痕 + 靠近地面較髒
		vec2 wp = vec2(u, metric.y) + id.xy;
		float dirt = vnoise(wp * 0.35) * 0.5 + vnoise(vec2(wp.x * 2.3, wp.y * 0.22)) * 0.35 + vnoise(wp * 5.0) * 0.15;
		wall *= mix(0.72, 1.12, dirt) * mix(0.7, 1.0, smoothstep(0.0, 7.0, metric.y));
		// 三種立面：一般窗、水平長窗、玻璃帷幕；一樓是店面
		bool shop = metric.y < 5.0;
		float pitch = shop ? 5.2 : (style < 0.45 ? bay_width : (style < 0.75 ? bay_width * 3.0 : bay_width * 0.6));
		vec2 cell = vec2(pitch, shop ? 5.0 : floor_height);
		vec2 g = vec2(u, shop ? metric.y : metric.y - 5.0) / cell;
		vec2 f = fract(g);
		vec2 w = fwidth(g) * 0.75 + 0.001;
		vec2 lo = shop ? vec2(0.06, 0.2) : (style < 0.45 ? vec2(0.22, 0.24) : (style < 0.75 ? vec2(0.03, 0.3) : vec2(0.04, 0.05)));
		vec2 hi = shop ? vec2(0.94, 0.72) : (style < 0.45 ? vec2(0.78, 0.82) : (style < 0.75 ? vec2(0.97, 0.78) : vec2(0.96, 0.95)));
		float win = band(f.x, lo.x, hi.x, w.x) * band(f.y, lo.y, hi.y, w.y);
		// 遠處窗格小於一個像素：淡出成平均值，避免閃爍
		vec2 area = hi - lo;
		float far = smoothstep(0.35, 0.9, max(w.x, w.y));
		float near = 1.0 - smoothstep(0.02, 0.12, max(w.x, w.y));
		win = mix(win, area.x * area.y, far);
		// 頂樓女兒牆不開窗
		win *= step(metric.y, id.z - 1.2);
		float r = hash(vec3(floor(g), id.x + id.y * 7.0 + face.x + face.z * 3.0));
		float r2 = fract(r * 57.0);

		// 近看才有的細節（以公尺計）：窗框、窗台、樓板線、窗洞內側的陰影
		vec2 m = (f - lo) * cell;
		vec2 m2 = (hi - f) * cell;
		float rim = min(min(m.x, m2.x), min(m.y, m2.y));
		float frame = (1.0 - smoothstep(0.05, 0.08, rim)) * near;
		float mullion = (1.0 - smoothstep(0.02, 0.045, abs(mod(m.x, 1.3) - 0.65))) * near * (style < 0.75 || shop ? 1.0 : 0.0);
		float recess = mix(0.35, 1.0, smoothstep(0.05, 0.55, m2.y)) * mix(0.7, 1.0, smoothstep(0.05, 0.3, m.x));
		float sill = band(f.y, lo.y - 0.13 / cell.y, lo.y, w.y) * band(f.x, lo.x - 0.03, hi.x + 0.03, w.x) * (style < 0.45 && !shop ? 1.0 : 0.0);
		float slab = (1.0 - smoothstep(0.0, 0.07, abs(f.y * cell.y))) * near;
		wall *= 1.0 - slab * 0.35;
		wall = mix(wall, wall * 1.35, sill * (1.0 - far));

		// 玻璃：深色室內 + 天空反射；部分窗戶拉下窗簾
		vec3 glass = glass_color.rgb * mix(0.55, 1.5, r);
		float blind = step(0.68, r2) * step(1.0 - fract(r * 91.0) * 0.9, (f.y - lo.y) / area.y) * (1.0 - far);
		glass = mix(glass, vec3(0.42, 0.4, 0.36), blind * 0.8) * mix(1.0, recess, near);
		glass = mix(glass, wall * 0.45, max(frame, mullion));
		float pane = win * (1.0 - max(frame, mullion));
		ALBEDO = mix(wall, glass, win);
		ROUGHNESS = mix(0.85, 0.08, pane * (1.0 - blind * 0.6));
		METALLIC = pane * 0.55 * (1.0 - blind);
		// 每片玻璃裝得不會完全平整，反射角度略有不同
		vec3 tilt = (vec3(r, r2, fract(r * 13.0)) - 0.5) * 0.05 * pane * (1.0 - far);
		NORMAL = normalize(NORMAL + tilt);
		float lit = step(1.0 - (shop ? min(1.0, lit_ratio * 2.5) : lit_ratio), r);
		EMISSION = mix(vec3(1.0, 0.72, 0.42), vec3(0.85, 0.92, 1.0), step(0.7, fract(r * 17.0))) * pane * lit * mix(1.0, recess, near) * (0.12 + 0.4 * fract(r * 31.0));
	} else {
		ALBEDO = wall * 0.6;
	}
}
