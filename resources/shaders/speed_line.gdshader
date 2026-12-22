shader_type spatial;
// 煞車參考線：把「目前車速」和線上每一點的「安全速度」（SpeedLine 預先算好）相比來上色。
// 綠 = 以目前車速到那裡沒問題，黃 = 接近極限，紅 = 太快，到那裡之前必須減速。
render_mode unshaded, blend_mix, shadows_disabled;

// 每個取樣點一個 texel：r = 抓地力低（SpeedLine.GRIP_LOW）時的安全速度，g = 抓地力滿（1.0）時（m/s）
uniform sampler2D safe_speed : filter_nearest, repeat_disable;
// 目前輪胎狀態落在 r 與 g 之間的位置
uniform float grip_blend : hint_range(0.0, 1.0) = 1.0;
uniform float car_speed = 0.0;
// 車速 / 安全速度到這個比例開始變黃；超過 1.0 變紅
uniform float warn_ratio = 0.9;
uniform vec3 ok_color = vec3(0.2, 0.95, 0.55);
uniform vec3 warn_color = vec3(1.0, 0.85, 0.1);
uniform vec3 over_color = vec3(1.0, 0.16, 0.24);
uniform float alpha : hint_range(0.0, 1.0) = 0.75;

varying flat vec3 line_color;

void vertex() {
	// UV.x = 取樣點編號
	vec2 safe = texelFetch(safe_speed, ivec2(int(UV.x + 0.5), 0), 0).rg;
	float ratio = car_speed / max(mix(safe.r, safe.g, grip_blend), 1.0);
	line_color = mix(ok_color, warn_color, smoothstep(warn_ratio - 0.03, warn_ratio + 0.01, ratio));
	line_color = mix(line_color, over_color, smoothstep(0.98, 1.0, ratio));
}

void fragment() {
	ALBEDO = line_color;
	ALPHA = alpha;
}
