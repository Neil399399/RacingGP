shader_type canvas_item;
// 把 SubViewportContainer 的畫面裁成圓角（radius 為像素，0 = 不裁）。
uniform vec2 rect_size = vec2(100.0);
uniform float radius = 0.0;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 q = abs(UV - 0.5) * rect_size - rect_size * 0.5 + radius;
	float d = length(max(q, vec2(0.0))) - radius;
	c.a *= radius > 0.0 ? 1.0 - smoothstep(-1.0, 0.5, d) : 1.0;
	COLOR = c;
}
