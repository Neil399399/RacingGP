shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_schlick_ggx;

#include "res://resources/shaders/wind.gdshaderinc"
#include "res://resources/shaders/runoff_edge.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D variation_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 macro_tint : source_color = vec4(1.0);
uniform float tile_size = 2.2;
uniform float variation_size = 120.0;
uniform float macro_strength = 0.3;
uniform float runoff_width = 3.0;
uniform float runoff_blend_start = 2.25;
uniform float ramp_slope = 0.1667;
uniform float ramp_end = 4.8;
uniform float fade_end = 83.0;
uniform float blade_width = 0.007;

varying flat vec3 tone;
varying flat vec3 lit_normal;
varying float along_blade;

vec3 ground_tone(vec2 pos) {
	vec3 base = textureLod(albedo_tex, pos / tile_size, 5.0).rgb;
	float macro = textureLod(variation_tex, pos / variation_size * 0.23 + vec2(0.4, 0.1), 0.0).r;
	base *= 1.0 + (macro - 0.5) * 2.0 * macro_strength;
	return mix(base, base * macro_tint.rgb, smoothstep(0.45, 0.75, macro)) * tint.rgb;
}

void vertex() {
	vec3 root = VERTEX;
	root.y += INSTANCE_CUSTOM.z * UV2.x * UV2.y;
	float from_road = INSTANCE_CUSTOM.x + UV2.x * INSTANCE_CUSTOM.y;
	if (from_road < ramp_end) {
		root.y -= max(from_road - runoff_width, 0.0) * ramp_slope;
	}
	float away = distance(root, CAMERA_POSITION_WORLD);
	float grown = step(0.55, ground_share(textureLod(variation_tex, root.xz / EDGE_NOISE_COARSE, 0.0).r,
			textureLod(variation_tex, root.xz / EDGE_NOISE_FINE, 0.0).r, from_road, runoff_blend_start));
	grown *= 1.0 - smoothstep(fade_end * 0.55, fade_end, away);
	float patchy = textureLod(variation_tex, root.xz / 9.0, 0.0).r;
	float height = INSTANCE_CUSTOM.w * mix(0.55, 1.35, COLOR.g) * mix(0.7, 1.3, patchy) * grown;
	float angle = COLOR.r * TAU;
	vec3 side = vec3(cos(angle), 0.0, sin(angle));
	vec3 lean = vec3(-side.z, 0.0, side.x) * height * mix(0.1, 0.75, COLOR.b);
	vec3 breeze = vec3(WIND_DIRECTION.x, 0.0, WIND_DIRECTION.y) * height * 0.35 * gust_at(root.xz) * (0.6 + 0.4 * sin(TIME * 3.1 + root.x * 1.3 + root.z * 1.7));
	float half_width = (blade_width + away * 0.00035) * step(0.25, grown);
	VERTEX = root + side * UV.x * half_width + (vec3(0.0, height, 0.0) + lean + breeze) * UV.y * step(0.25, grown);
	along_blade = UV.y;
	tone = ground_tone(root.xz) * mix(0.78, 1.18, COLOR.a);
	lit_normal = mat3(VIEW_MATRIX) * normalize(vec3(0.0, 1.0, 0.0) + lean * 0.6);
}

void fragment() {
	ALBEDO = tone * mix(0.7, 1.2, clamp(along_blade, 0.0, 1.0));
	NORMAL = normalize(lit_normal);
	ROUGHNESS = 0.9;
	SPECULAR = 0.12;
	BACKLIGHT = ALBEDO * 0.12;
}
