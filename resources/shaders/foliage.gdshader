shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_schlick_ggx, alpha_to_coverage;

#define SMOOTH_EDGES
#include "res://resources/shaders/foliage_surface.gdshaderinc"
