shader_type canvas_item;
render_mode unshaded;

uniform float glass_opacity : hint_range(0.0, 1.0) = 0.26;
uniform float rim_opacity : hint_range(0.0, 1.0) = 0.9;

vec3 rainbow(float value) {
	float band = floor(fract(value) * 5.0);
	if (band < 1.0) { return vec3(1.0, 0.32, 0.58); }
	if (band < 2.0) { return vec3(1.0, 0.8, 0.25); }
	if (band < 3.0) { return vec3(0.25, 0.9, 0.58); }
	if (band < 4.0) { return vec3(0.24, 0.75, 1.0); }
	return vec3(0.76, 0.4, 1.0);
}

void fragment() {
	// 像素化椭圆罩面，中心透出角色，外围保持完整的玻璃轮廓。
	vec2 uv = (floor(UV * vec2(64.0, 96.0)) + 0.5) / vec2(64.0, 96.0);
	vec2 p = (uv - vec2(0.5)) / vec2(0.34, 0.43);
	float radius = length(p);
	float mask = 1.0 - step(1.0, radius);
	float rim = step(0.92, radius);
	vec3 tint = rainbow(uv.y * 0.8 + uv.x * 0.25 + sin(TIME * 1.4) * 0.07);
	float reflection = step(0.64, radius) * (1.0 - step(0.84, radius))
		* (1.0 - step(-0.2, p.x)) * (1.0 - step(-0.05, p.y));
	float glint = step(0.7, radius) * (1.0 - step(0.86, radius))
		* step(0.3, p.x) * step(0.2, p.y) * (1.0 - step(0.65, p.y));
	float highlight = max(reflection, glint);
	tint = mix(tint, vec3(0.9, 0.98, 1.0), highlight * 0.75);
	float alpha = max(glass_opacity, max(rim * rim_opacity, highlight * 0.6));
	COLOR = vec4(tint, alpha * mask) * COLOR;
}
