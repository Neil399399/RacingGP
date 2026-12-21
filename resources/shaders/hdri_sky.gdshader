shader_type sky;
// HDRI 天空：等距柱狀投影（equirectangular）全景圖，可旋轉方位角。
// 自己算投影而不用 PanoramaSkyMaterial，才能精準知道太陽在貼圖中的位置，
// 讓 DirectionalLight3D（陰影的來源）和天空中的太陽對齊。
// 不使用 TIME，Godot 只在設定改變時重算環境光 / 反射，執行期沒有額外成本。

uniform sampler2D panorama : source_color, filter_linear, repeat_enable;
uniform float exposure = 1.0;
// 方位角旋轉（弧度）
uniform float rotation = 0.0;
// 地平線以下的顏色（全景圖的下半部通常是空的或很暗）
uniform vec4 ground_color : source_color = vec4(0.18, 0.17, 0.15, 1.0);
uniform float horizon_blend = 0.04;
// 把太陽圓盤的極端亮度壓下來：太陽的光由 DirectionalLight3D 負責，
// 不壓的話環境光會把太陽再算一次（過亮、陰影變淡）。
uniform float max_luminance = 24.0;

void sky() {
	vec3 d = EYEDIR;
	float c = cos(rotation);
	float s = sin(rotation);
	d.xz = vec2(c * d.x - s * d.z, s * d.x + c * d.z);
	// u：從 -Z 開始順時針（俯視）繞一圈；v：0 = 天頂，1 = 天底
	float u = atan(d.x, -d.z) / TAU + 0.5;
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	// 用 LOD 0 取樣，避免 u 在 0/1 交界處 mip 跳動產生接縫
	vec3 col = textureLod(panorama, vec2(u, v), 0.0).rgb;
	float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col *= min(1.0, max_luminance / max(l, 0.0001));
	vec3 sky_at_horizon = textureLod(panorama, vec2(u, 0.499), 0.0).rgb;
	float g = smoothstep(0.0, horizon_blend, -EYEDIR.y);
	col = mix(col, mix(sky_at_horizon, ground_color.rgb, 0.85), g);
	COLOR = col * exposure;
}
