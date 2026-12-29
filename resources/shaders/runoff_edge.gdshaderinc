const float EDGE_NOISE_COARSE = 7.0;
const float EDGE_NOISE_FINE = 1.3;

float ground_share(float coarse_noise, float fine_noise, float from_road_edge, float blend_start) {
	float ragged = coarse_noise - 0.5 + (fine_noise - 0.5) * 0.5;
	return smoothstep(-0.12, 0.12, (from_road_edge - blend_start) * 0.35 + ragged);
}
