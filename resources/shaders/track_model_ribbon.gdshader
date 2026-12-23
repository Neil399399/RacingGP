shader_type spatial;
// 3D 賽道模型的發光路面：UV.x = 一圈的比例（0 = 起終點），UV.y = 橫向（0~1）。
// 依 S1 / S2 / S3 上色，只有 progress 以前的部分亮起來，其餘是暗色的「空軌道」。
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec4 sector_1 : source_color = vec4(1.0, 0.16, 0.2, 1.0);
uniform vec4 sector_2 : source_color = vec4(0.2, 0.5, 1.0, 1.0);
uniform vec4 sector_3 : source_color = vec4(1.0, 0.85, 0.1, 1.0);
// Where sectors 2 and 3 begin, as a fraction of the lap (TrackGeometry.SECTOR_SPLITS)
uniform vec2 sector_splits = vec2(0.33333, 0.66667);
uniform vec4 empty_color : source_color = vec4(0.17, 0.22, 0.34, 1.0);
uniform float progress = 1.0;
// 沿賽道跑的光點位置（0~1），< 0 = 不顯示
uniform float pulse = -1.0;

void fragment() {
	vec3 col = UV.x < sector_splits.x ? sector_1.rgb : (UV.x < sector_splits.y ? sector_2.rgb : sector_3.rgb);
	float side = abs(UV.y - 0.5) * 2.0;
	float aa = fwidth(side);
	// 中央細白線 + 兩側較深的路緣
	float core = 1.0 - smoothstep(0.1, 0.1 + aa + 0.04, side);
	float edge = smoothstep(0.72 - aa, 0.76 + aa, side);
	vec3 lit = mix(col, mix(col, vec3(1.0), 0.75), core);
	lit = mix(lit, col * 0.45, edge);
	vec3 dark = mix(empty_color.rgb, empty_color.rgb * 1.9, edge);
	float on = progress >= 1.0 ? 1.0 : step(UV.x, progress);
	vec3 c = mix(dark, lit, on);
	// 填色前緣的亮點（只在填到一半時出現）
	float head = (progress > 0.0 && progress < 1.0) ? smoothstep(0.012, 0.0, progress - UV.x) * on : 0.0;
	if (pulse >= 0.0) {
		float behind = fract(pulse - UV.x);
		head = max(head, smoothstep(0.025, 0.0, behind) * 0.7);
	}
	ALBEDO = mix(c, vec3(1.0), head * (1.0 - edge));
}
