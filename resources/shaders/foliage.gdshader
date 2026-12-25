shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_schlick_ggx, alpha_to_coverage;

#include "res://resources/shaders/wind.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.4;
uniform vec4 leaf_tint : source_color = vec4(0.86, 0.93, 0.88, 1.0);
uniform float hue_spread : hint_range(0.0, 1.0) = 0.5;
uniform vec4 dry_tint : source_color = vec4(0.95, 0.9, 0.76, 1.0);
uniform vec4 lush_tint : source_color = vec4(0.8, 0.93, 0.8, 1.0);
uniform vec4 light_through : source_color = vec4(0.4, 0.5, 0.26, 1.0);

varying vec3 outward;
varying vec3 tree_tint;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	VERTEX += trunk_sway(root, VERTEX.y - root.y) + leaf_flutter(VERTEX);
	outward = mat3(VIEW_MATRIX) * NORMAL;
	float pick = fract(sin(dot(floor(root.xz * 10.0), vec2(12.9898, 78.233))) * 43758.5453);
	float shade = fract(pick * 57.31);
	tree_tint = leaf_tint.rgb * mix(vec3(1.0), mix(lush_tint.rgb, dry_tint.rgb, pick), hue_spread) * mix(0.72, 1.0, shade);
}

void fragment() {
	vec4 leaf = texture(albedo_tex, UV);
	ALBEDO = leaf.rgb * COLOR.rgb * tree_tint;
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cutoff;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));
	NORMAL = normalize(outward);
	ROUGHNESS = 0.85;
	SPECULAR = 0.15;
	BACKLIGHT = ALBEDO * light_through.rgb;
}
