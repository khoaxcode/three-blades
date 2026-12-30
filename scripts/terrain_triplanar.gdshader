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
uniform float grass_variation_strength : hint_range(0.0, 0.3) = 0.11;

// Đường đất uốn lượn với viền mềm, lởm chởm hòa vào cỏ
uniform float path_width : hint_range(0.3, 2.5) = 0.75;
uniform float path_edge_noise : hint_range(0.0, 0.6) = 0.28;
uniform float path_softness : hint_range(0.05, 0.8) = 0.32;

// Bản đồ khoảng cách đường đất sinh tự động từ heightmap text (tắt mặc định để tương thích ngược)
uniform bool use_path_map = false;
uniform bool use_vertex_flags = true;
uniform sampler2D path_dist_tex : filter_linear, repeat_disable;
uniform vec4 terrain_bounds = vec4(-20.0, -20.0, 40.0, 40.0);
uniform float path_dist_max = 4.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec4 v_color;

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
	// Đường uốn lượn từ lửa trại (2.4, 3.0) tới chân dốc rồi tiếp tục leo lên đỉnh dốc
	float d = sd_segment(p, vec2(2.4, 3.0), vec2(1.7, 2.3));
	d = min(d, sd_segment(p, vec2(1.7, 2.3), vec2(1.85, 1.35)));
	d = min(d, sd_segment(p, vec2(1.85, 1.35), vec2(0.8, 0.75)));
	d = min(d, sd_segment(p, vec2(0.8, 0.75), vec2(0.0, 0.0)));
	d = min(d, sd_segment(p, vec2(0.0, 0.0), vec2(0.0, -4.35)));
	// Khoảng đất nhỏ quanh lửa trại
	d = min(d, length(p - vec2(2.4, 3.0)) - 0.12);
	return d;
}

vec3 sample_grass_varied(vec2 uv, vec2 pix_xz) {
	// Phá lặp ô cỏ bằng 3 hướng xoay 0/90/180 độ chọn theo noise bám lưới pixel
	vec2 uv0 = uv;
	vec2 uv90 = vec2(-uv.y, uv.x) + vec2(23.0, 39.0) / 64.0;
	vec2 uv180 = -uv + vec2(41.0, 17.0) / 64.0;
	float sel = fbm(pix_xz * 0.42 + vec2(5.2, 11.7));
	if (sel < 0.43) {
		return texture(grass_tex, uv0).rgb;
	} else if (sel < 0.57) {
		return texture(grass_tex, uv90).rgb;
	}
	return texture(grass_tex, uv180).rgb;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_color = COLOR;
}

void fragment() {
	float uv_scale = 1.0 / tile_size;
	vec3 n = abs(world_normal);
	vec2 pix_xz = floor(world_pos.xz * 32.0) / 32.0;

	// Lấy mẫu triplanar theo tọa độ thế giới
	vec3 grass_col = sample_grass_varied(world_pos.xz * uv_scale, pix_xz);
	vec3 path_col = texture(path_tex, world_pos.xz * uv_scale).rgb;
	vec3 cliff_x = texture(cliff_tex, vec2(world_pos.z, -world_pos.y) * uv_scale).rgb;
	vec3 cliff_z = texture(cliff_tex, vec2(world_pos.x, -world_pos.y) * uv_scale).rgb;
	float side_blend = smoothstep(0.45, 0.55, n.x / max(n.x + n.z, 0.001));
	vec3 cliff_col = mix(cliff_z, cliff_x, side_blend);

	// Biến thiên màu diện rộng nhẹ cho thảm cỏ (giữ sắc xanh olive)
	float n1 = fbm(world_pos.xz * grass_variation_scale);
	float n2 = fbm(world_pos.xz * grass_variation_scale * 0.45 + vec2(17.3, 9.1));
	vec3 tint_shift = mix(vec3(0.93, 1.03, 0.96), vec3(1.04, 1.01, 0.92), n1);
	float val_shift = 1.0 + (n2 - 0.5) * 2.0 * grass_variation_strength;
	grass_col *= mix(vec3(1.0), tint_shift, clamp(grass_variation_strength * 4.0, 0.0, 1.0)) * val_shift;

	// Hòa trộn mềm, lởm chởm giữa đường đất và cỏ (đọc từ heightmap hoặc đường mặc định)
	float coarse_wobble = (fbm(pix_xz * 1.5 + vec2(3.1, 7.4)) - 0.5) * 2.0 * path_edge_noise;
	float tuft_breakup = (value_noise(pix_xz * 7.5 + vec2(9.2, 2.8)) - 0.5) * 0.24;
	float raw_dist = path_distance(pix_xz);
	if (use_path_map) {
		vec2 map_uv = clamp((pix_xz - terrain_bounds.xy) / terrain_bounds.zw, vec2(0.0), vec2(1.0));
		raw_dist = texture(path_dist_tex, map_uv).r * path_dist_max;
	}
	float d_path = raw_dist + coarse_wobble + tuft_breakup;
	float path_mask = smoothstep(path_width + path_softness, path_width - path_softness, d_path);

	// Cỏ/đường đất trên mặt hướng lên, vách đá trên mặt bên
	float top_mask = smoothstep(0.55, 0.72, world_normal.y);
	float ao = 1.0;
	float wetness = 0.0;
	if (use_path_map && use_vertex_flags) {
		// Kênh R = bóng đổ/AO dưới mép cỏ nhô, G = cờ ép phủ cỏ cho mép cỏ vách, B = đá ẩm gần mặt nước
		ao = clamp(v_color.r, 0.28, 1.0);
		float lip_mask = step(0.5, v_color.g);
		top_mask = max(top_mask, lip_mask);
		path_mask *= (1.0 - lip_mask);
		wetness = clamp(v_color.b, 0.0, 1.0);
		cliff_col *= mix(1.0, 0.62, wetness);
	}

	vec3 top_col = mix(grass_col, path_col, path_mask);
	ALBEDO = mix(cliff_col, top_col, top_mask) * base_color.rgb * ao;
	ROUGHNESS = mix(roughness_value, 0.48, wetness * (1.0 - top_mask));
}
