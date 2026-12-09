shader_type canvas_item;
render_mode unshaded;

uniform float center_opacity : hint_range(0.0, 1.0) = 0.06;
uniform float edge_opacity : hint_range(0.0, 1.0) = 0.6;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
varying vec2 frame_uv;

void vertex() {
	// 使用每帧的本地坐标，避免精灵表UV导致罩面透明区域随动画错位。
	frame_uv = VERTEX / vec2(128.0, 192.0) + vec2(0.5);
}

void fragment() {
	vec4 glass = COLOR;
	float radius = length((frame_uv - vec2(0.5)) / vec2(0.37, 0.405));
	float edge = smoothstep(0.75, 0.96, radius);
	float opacity = mix(center_opacity, edge_opacity, edge);
	opacity = mix(opacity, mix(0.12, 0.9, edge), hit_flash);
	// 保留原图的彩色玻璃纹理，边缘略加强颜色，中心只留下淡淡染色。
	float gray = dot(glass.rgb, vec3(0.299, 0.587, 0.114));
	glass.rgb = clamp(mix(vec3(gray), glass.rgb, 1.35), vec3(0.0), vec3(1.0));
	glass.a *= opacity;
	COLOR = glass;
}
