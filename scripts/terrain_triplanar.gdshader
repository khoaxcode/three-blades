shader_type spatial;

// Màu gốc trắng để không ám màu lên texture
uniform vec4 base_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D grass_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D cliff_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D path_tex : source_color, filter_nearest, repeat_enable;

// 64 px / 2 m = 32 px mỗi mét
uniform float tile_size : hint_range(0.5, 8.0) = 2.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.92;

// Biến thiên màu diện rộng để giảm cảm giác lặp ô cỏ
uniform float grass_variation_scale : hint_range(0.02, 0.5) = 0.11;
uniform float grass_variation_strength : hint_range(0.0, 0.3) = 0.12;

// Thông số đường đất uốn lượn từ lửa trại đến dốc
uniform float path_width : hint_range(0.3, 2.5) = 0.85;
uniform float path_edge_noise : hint_range(0.0, 0.6) = 0.22;

varying vec3 world_pos;
varying vec3 world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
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
		p *= 2.03;
		amp *= 0.5;
	}
	return v;
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

float path_distance(vec2 p) {
	// Đường uốn lượn từ lửa trại (2.4, 3.0) tới chân dốc (0.0, 0.0)
	float d = sd_segment(p, vec2(2.4, 3.0), vec2(1.7, 2.3));
	d = min(d, sd_segment(p, vec2(1.7, 2.3), vec2(1.85, 1.35)));
	d = min(d, sd_segment(p, vec2(1.85, 1.35), vec2(0.8, 0.75)));
	d = min(d, sd_segment(p, vec2(0.8, 0.75), vec2(0.0, -0.05)));
	// Khoảng đất tròn quanh lửa trại
	d = min(d, length(p - vec2(2.4, 3.0)) - 0.15);
	return d;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float uv_scale = 1.0 / tile_size;
	vec3 n = abs(world_normal);

	// Lấy mẫu triplanar theo tọa độ thế giới
	vec3 grass_col = texture(grass_tex, world_pos.xz * uv_scale).rgb;
	vec3 path_col = texture(path_tex, world_pos.xz * uv_scale).rgb;
	vec3 cliff_x = texture(cliff_tex, vec2(world_pos.z, -world_pos.y) * uv_scale).rgb;
	vec3 cliff_z = texture(cliff_tex, vec2(world_pos.x, -world_pos.y) * uv_scale).rgb;
	float side_blend = smoothstep(0.45, 0.55, n.x / max(n.x + n.z, 0.001));
	vec3 cliff_col = mix(cliff_z, cliff_x, side_blend);

	// Biến thiên màu diện rộng nhẹ cho thảm cỏ
	float n1 = fbm(world_pos.xz * grass_variation_scale);
	float n2 = fbm(world_pos.xz * grass_variation_scale * 0.45 + vec2(17.3, 9.1));
	vec3 tint_shift = mix(vec3(0.94, 1.0, 0.97), vec3(1.06, 1.02, 0.93), n1);
	float val_shift = 1.0 + (n2 - 0.5) * 2.0 * grass_variation_strength;
	grass_col *= mix(vec3(1.0), tint_shift, clamp(grass_variation_strength * 4.0, 0.0, 1.0)) * val_shift;

	// Mặt nạ đường đất bám theo lưới pixel 32 px/m
	vec2 pix_xz = floor(world_pos.xz * 32.0) / 32.0;
	float edge_wobble = (fbm(pix_xz * 1.45 + vec2(3.1, 7.4)) - 0.5) * 2.0 * path_edge_noise;
	float d_path = path_distance(pix_xz) + edge_wobble;
	float is_ground = step(world_pos.y, 0.35);
	float path_mask = step(d_path, path_width) * is_ground;

	vec3 top_col = mix(grass_col, path_col, path_mask);

	// Cỏ/đường đất trên mặt hướng lên, vách đá trên mặt bên
	float top_mask = smoothstep(0.55, 0.72, world_normal.y);
	ALBEDO = mix(cliff_col, top_col, top_mask) * base_color.rgb;
	ROUGHNESS = roughness_value;
}
