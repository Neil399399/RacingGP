shader_type spatial;
// 3D 賽道模型的光暈：比路面寬的加法混合帶，往兩側淡出（不需要後製 Glow，手機也便宜）。
render_mode unshaded, cull_disabled, shadows_disabled, blend_add, depth_draw_never;

uniform vec4 sector_1 : source_color = vec4(1.0, 0.16, 0.2, 1.0);
uniform vec4 sector_2 : source_color = vec4(0.2, 0.5, 1.0, 1.0);
uniform vec4 sector_3 : source_color = vec4(1.0, 0.85, 0.1, 1.0);
uniform float progress = 1.0;
uniform float strength = 0.5;

void fragment() {
	vec3 col = UV.x < 1.0 / 3.0 ? sector_1.rgb : (UV.x < 2.0 / 3.0 ? sector_2.rgb : sector_3.rgb);
	float f = 1.0 - abs(UV.y - 0.5) * 2.0;
	float on = progress >= 1.0 ? 1.0 : step(UV.x, progress);
	ALBEDO = col;
	ALPHA = f * f * strength * on;
}
