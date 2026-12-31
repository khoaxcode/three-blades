shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Shader rung cụm lá pixel art cho tán cây và bụi cây: chống shimmer + hỗ trợ bóng mây trôi dịu
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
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

// Bóng mây trôi dịu (mặc định 0.0 để tương thích ngược với market.tscn)
uniform float cloud_shadow_strength : hint_range(0.0, 0.7) = 0.0;
uniform float cloud_shadow_scale : hint_range(0.01, 0.25) = 0.052;
uniform vec2 cloud_shadow_speed = vec2(0.45, 0.16);
uniform vec2 cloud_phase_offset = vec2(1.8, -0.9);

// Tham số riêng từng cá thể để lật ngang và đổi nhẹ sắc độ mà không làm hỏng normal
instance uniform float flip_x = 0.0;
instance uniform float shade_shift = 0.0;

varying vec3 inst_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * value_noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

float eval_cloud_shadow(vec2 xz) {
	if (cloud_shadow_strength <= 0.001) {
		return 1.0;
	}
	vec2 p = xz * cloud_shadow_scale - TIME * cloud_shadow_speed * cloud_shadow_scale + cloud_phase_offset;
	float density = fbm(p) * 0.72 + value_noise(p * 1.9 + vec2(4.3, -2.7)) * 0.28;
	float shade = smoothstep(0.46, 0.74, density);
	float hero_clear = smoothstep(2.0, 12.0, length(xz - vec2(0.0, 5.5)));
	return 1.0 - shade * mix(0.28, 1.0, hero_clear) * cloud_shadow_strength;
}

vec2 hash22(vec2 p) {
	float n = hash21(p);
	return vec2(n, hash21(p + vec2(17.1, 31.7)));
}

vec2 voronoi_cluster_id(vec2 px, float cell_size) {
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
	inst_pos = MODEL_MATRIX[3].xyz;
	if (flip_x > 0.5) {
		UV.x = 1.0 - UV.x;
	}
}

void fragment() {
	// Pháp tuyến hơi nghiêng lên-trái giúp tán cây đón nắng xiên ấm và tạo khối rõ ràng
	NORMAL = normalize((VIEW_MATRIX * vec4(-0.22, 0.74, 0.63, 0.0)).xyz);

	vec2 tex_size = vec2(textureSize(albedo_tex, 0));
	vec2 texel = UV * tex_size;
	vec2 px = floor(texel);
	vec2 shift = vec2(0.0);

	float row_from_bottom = (tex_size.y - 1.0) - px.y;
	if (max_shift_px > 0.001 && row_from_bottom >= fixed_bottom_rows) {
		float t = floor(TIME * anim_fps) / anim_fps;
		vec2 cid = voronoi_cluster_id(px, cluster_size_px);
		float phase = hash21(cid + floor(inst_pos.xz * 3.0) + vec2(layer_seed, 2.3)) * 6.28318;

		float gust = pow(0.5 + 0.5 * sin(dot(inst_pos.xz, vec2(0.42, 0.24)) - t * gust_speed + cid.x * 0.45), 2.5);
		float raw_x = sin(t * wind_speed + phase) * 0.65 + gust * 0.95;
		float raw_y = cos(t * wind_speed * 0.85 + phase * 1.31) * 0.65;

		float sx = round(clamp(raw_x * max_shift_px * 0.75, -max_shift_px, max_shift_px));
		float sy = round(clamp(raw_y * vertical_shift_px, -vertical_shift_px, vertical_shift_px));
		shift = vec2(sx, sy);
	}

	vec2 shifted_texel = texel - shift;
	if (shifted_texel.x < 0.0 || shifted_texel.x >= tex_size.x || shifted_texel.y < 0.0 || shifted_texel.y >= tex_size.y) {
		discard;
	}

	vec2 fw = max(fwidth(texel), vec2(0.0001));
	vec2 seam = floor(shifted_texel + 0.5);
	vec2 crisp = seam + clamp((shifted_texel - seam) / fw, -0.5, 0.5);
	vec2 mip_fade = 1.0 - smoothstep(vec2(0.65), vec2(1.45), fw);
	vec2 sample_uv = clamp(mix(shifted_texel, crisp, mip_fade * 0.85) / tex_size, vec2(0.0), vec2(1.0));

	vec4 tex = texture(albedo_tex, sample_uv);
	float cloud_mul = eval_cloud_shadow(inst_pos.xz);
	ALBEDO = tex.rgb * tint.rgb * (1.0 + shade_shift) * cloud_mul;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness_value;
}
