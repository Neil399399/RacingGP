const vec2 WIND_DIRECTION = vec2(0.83, 0.56);

float gust_at(vec2 ground) {
	float along = dot(ground, WIND_DIRECTION);
	return 0.6 + 0.25 * sin(TIME * 0.7 - along * 0.035) + 0.15 * sin(TIME * 1.9 - along * 0.11 + ground.x * 0.05);
}

vec3 trunk_sway(vec3 root, float height) {
	float lean = pow(max(height, 0.0) * 0.1, 1.6);
	float phase = root.x * 0.37 + root.z * 0.29;
	float swing = gust_at(root.xz) * (0.10 + 0.09 * sin(TIME * 1.3 + phase));
	float cross_swing = 0.04 * sin(TIME * 1.7 + phase * 1.7);
	vec2 push = WIND_DIRECTION * swing + vec2(-WIND_DIRECTION.y, WIND_DIRECTION.x) * cross_swing;
	return vec3(push.x, 0.0, push.y) * lean;
}

vec3 leaf_flutter(vec3 at) {
	vec3 phase = at.yzx * 1.9 + at.zxy * 0.7;
	return sin(vec3(2.9, 3.7, 3.3) * TIME + phase) * 0.028 * gust_at(at.xz);
}
