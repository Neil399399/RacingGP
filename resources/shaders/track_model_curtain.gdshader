shader_type spatial;
// 發光光牆：從路面垂到地面，UV.x = 一圈比例，UV.y = 離地高度（模型單位），UV2.x = 該處路面高度。
render_mode unshaded, cull_disabled, shadows_disabled, blend_add, depth_draw_never;

uniform vec4 sector_1 : source_color;
uniform vec4 sector_2 : source_color;
uniform vec4 sector_3 : source_color;
// Where sectors 2 and 3 begin, as a fraction of the lap (TrackGeometry.SECTOR_SPLITS)
uniform vec2 sector_splits = vec2(0.33333, 0.66667);
uniform float progress = 1.0;
uniform float step_height = 0.15;

void fragment() {
	vec3 col = UV.x < sector_splits.x ? sector_1.rgb : (UV.x < sector_splits.y ? sector_2.rgb : sector_3.rgb);
	if (progress < 1.0 && UV.x > progress) {
		col = vec3(0.1, 0.16, 0.3);
	}
	float t = clamp(UV.y / max(UV2.x, 0.01), 0.0, 1.0);
	float f = abs(fract(UV.y / step_height - 0.5) - 0.5) * step_height;
	float line = 1.0 - smoothstep(0.004, 0.004 + fwidth(UV.y) * 1.2, f);
	ALBEDO = col;
	ALPHA = 0.10 + 0.42 * t * t + line * 0.28;
}
