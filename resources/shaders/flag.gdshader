shader_type spatial;
// 旗幟：UV.x = 0 是旗桿側，越往外擺動越大。顏色來自 instance 顏色，中間一條白帶。
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

void vertex() {
	float phase = TIME * 5.0 - UV.x * 7.0 + MODEL_MATRIX[3].x * 0.7 + MODEL_MATRIX[3].z * 0.4;
	VERTEX.z += sin(phase) * 0.28 * UV.x;
	VERTEX.y -= 0.18 * UV.x * UV.x;
	NORMAL = normalize(vec3(cos(phase) * 0.6 * UV.x, 0.0, 1.0));
}

void fragment() {
	float white = step(0.36, UV.y) * step(UV.y, 0.64);
	ALBEDO = mix(pow(COLOR.rgb, vec3(2.2)), vec3(0.92), white);
	ROUGHNESS = 0.85;
	BACKLIGHT = ALBEDO * 0.3;
}
