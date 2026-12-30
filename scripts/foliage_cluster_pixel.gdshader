shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Shader rung cụm lá pixel art cho tán cây và bụi cây (dịch texel nguyên pixel ở 8 fps, quad giữ cứng)
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.12, 1.12, 1.12, 1.0);

uniform float anim_fps : hint_range(1.0, 24.0) = 8.0;
uniform float cluster_size_px : hint_range(4.0, 32.0) = 20.0;
uniform float max_shift_px : hint_range(0.0, 3.0) = 2.0;
uniform float vertical_shift_px : hint_range(0.0, 2.0) = 1.0;
uniform float fixed_bottom_rows : hint_range(0.0, 20.0) = 0.0;
uniform float wind_speed : hint_range(0.5, 6.0) = 2.2;
uniform float gust_speed : hint_range(0.5, 6.0) = 2.0;
uniform float layer_seed : hint_range(0.0, 20.0) = 1.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;

// Tham số riêng từng cá thể để lật ngang và đổi nhẹ sắc độ mà không làm hỏng normal
instance uniform float flip_x = 0.0;
instance uniform float shade_shift = 0.0;

varying vec3 inst_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	float n = hash21(p);
	return vec2(n, hash21(p + vec2(17.1, 31.7)));
}

vec2 voronoi_cluster_id(vec2 px, float cell_size) {
	// Chia tán lá thành các cụm lá hữu cơ (Voronoi theo không gian pixel)
	vec2 gp = px / cell_size;
	vec2 base = floor(gp);
	vec2 best_id = base;
	float best_d = 999.0;
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			vec2 cell = base + vec2(float(dx), float(dy));
			vec2 center = cell + 0.15 + 0.7 * hash22(cell + vec2(layer_seed, layer_seed * 1.3));
			vec2 diff = gp - center;
			float d = dot(diff, diff);
			if (d < best_d) {
				best_d = d;
				best_id = cell;
			}
		}
	}
	return best_id;
}

void vertex() {
	// Không biến dạng quad; chỉ lật ngang UV nếu flip_x > 0.5
	inst_pos = MODEL_MATRIX[3].xyz;
	if (flip_x > 0.5) {
		UV.x = 1.0 - UV.x;
	}
}

void fragment() {
	// Pháp tuyến cố định theo thế giới giúp các lớp tán cây và bụi cây sáng đều
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 0.55, 0.835, 0.0)).xyz);

	vec2 tex_size = vec2(textureSize(albedo_tex, 0));
	vec2 px = floor(UV * tex_size);
	vec2 sample_px = px;

	float row_from_bottom = (tex_size.y - 1.0) - px.y;
	if (max_shift_px > 0.001 && row_from_bottom >= fixed_bottom_rows) {
		float t = floor(TIME * anim_fps) / anim_fps;
		vec2 cid = voronoi_cluster_id(px, cluster_size_px);
		float phase = hash21(cid + floor(inst_pos.xz * 3.0) + vec2(layer_seed, 2.3)) * 6.28318;

		// Mỗi cụm lá có pha riêng và rung mạnh thêm khi đợt gió lùa qua
		float gust = pow(0.5 + 0.5 * sin(dot(inst_pos.xz, vec2(0.42, 0.24)) - t * gust_speed + cid.x * 0.45), 2.5);
		float raw_x = sin(t * wind_speed + phase) * 0.65 + gust * 0.95;
		float raw_y = cos(t * wind_speed * 0.85 + phase * 1.31) * 0.65;

		float sx = round(clamp(raw_x * max_shift_px * 0.75, -max_shift_px, max_shift_px));
		float sy = round(clamp(raw_y * vertical_shift_px, -vertical_shift_px, vertical_shift_px));
		sample_px = px - vec2(sx, sy);
	}

	if (sample_px.x < 0.0 || sample_px.x >= tex_size.x || sample_px.y < 0.0 || sample_px.y >= tex_size.y) {
		discard;
	}

	vec4 tex = texture(albedo_tex, (sample_px + 0.5) / tex_size);
	ALBEDO = tex.rgb * tint.rgb * (1.0 + shade_shift);
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness_value;
}
