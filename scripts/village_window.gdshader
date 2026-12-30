shader_type spatial;

// Ánh sáng cửa sổ ấm dịu, không đều theo không gian thế giới (không lặp khuôn đều từng ô kính)
uniform vec3 dim_color : source_color = vec3(0.20, 0.12, 0.06);
uniform vec3 warm_color : source_color = vec3(0.54, 0.35, 0.16);
uniform vec3 core_color : source_color = vec3(0.70, 0.48, 0.21);
uniform float emission_strength : hint_range(0.0, 1.0) = 0.34;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += amp * value_noise(p);
		p *= 2.05;
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Khóa theo lưới pixel 32 px/m
	vec3 pix = floor(world_pos * 32.0) / 32.0;

	// Chuyển sáng ấm tự nhiên theo độ cao trong từng tầng nhà (ấm hơn ở nửa dưới như ánh nến/lò sưởi)
	float story_y = fract(max(pix.y - 0.65, 0.0) / 2.25);
	float height_warmth = clamp(1.0 - smoothstep(0.18, 0.85, story_y), 0.0, 1.0);

	// Biến thiên diện rộng và từng mảng nhỏ để mỗi cửa sổ và từng góc kính sáng tối khác nhau
	vec2 wp = vec2(pix.x + pix.z * 0.85, pix.y);
	float n_room = fbm(wp * 0.85 + vec2(1.7, 3.4));
	float n_soft = value_noise(wp * 2.6 + vec2(6.2, 2.1));
	float uneven = clamp(height_warmth * 0.48 + n_room * 0.62 + (n_soft - 0.5) * 0.24 - 0.14, 0.0, 1.0);

	// Nhịp ánh lửa rất nhẹ ở 6 fps
	float t = floor(TIME * 6.0) / 6.0;
	float win_seed = hash21(floor(world_pos.xz * 0.45) + floor(world_pos.y * 0.4));
	float pulse = 0.94 + 0.06 * sin(t * 2.6 + win_seed * 6.28);

	// Phân bậc nhẹ tạo sắc ấm dịu kiểu pixel art (không gắt, không đồng đều)
	float level = floor(uneven * 5.0) / 5.0;
	vec3 col = mix(dim_color, warm_color, smoothstep(0.0, 0.62, level));
	col = mix(col, core_color, smoothstep(0.58, 1.0, level)) * pulse;

	ALBEDO = col * 0.58;
	EMISSION = col * emission_strength;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
