shader_type canvas_item;

// Cường độ, độ mềm, bán kính và màu của viền tối
uniform float intensity : hint_range(0.0, 1.0) = 0.45;
uniform float softness : hint_range(0.05, 1.0) = 0.45;
uniform float radius : hint_range(0.2, 1.2) = 0.78;
uniform vec4 tint : source_color = vec4(0.05, 0.03, 0.08, 1.0);

void fragment() {
	float dist = distance(UV, vec2(0.5));
	float vig = smoothstep(radius - softness, radius, dist);
	COLOR = vec4(tint.rgb, vig * intensity);
}
