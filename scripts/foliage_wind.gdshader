shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Shader cỏ & hoa kiểu pixel art: chống shimmer khi di chuyển + hỗ trợ bóng mây trôi dịu
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tint : source_color = vec4(1.05, 1.05, 1.05, 1.0);
uniform bool random_flip = true;

// Gió theo sóng lùa ngang bãi cỏ, chỉ dịch các hàng pixel phía trên
uniform float anim_fps : hint_range(1.0, 24.0) = 8.0;
uniform float fixed_bottom_rows : hint_range(1.0, 10.0) = 4.0;
uniform float wind_strength : hint_range(0.0, 2.0) = 1.0;
uniform float wind_speed : hint_range(0.5, 6.0) = 2.6;
uniform float gust_speed : hint_range(0.5, 6.0) = 2.2;
uniform float gust_pixels : hint_range(0.0, 3.0) = 1.8;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;

// Bóng mây trôi dịu (mặc định 0.0 để tương thích ngược)
uniform float cloud_shadow_strength : hint_range(0.0, 0.7) = 0.0;
uniform float cloud_shadow_scale : hint_range(0.01, 0.25) = 0.052;
uniform vec2 cloud_shadow_speed = vec2(0.45, 0.16);
uniform vec2 cloud_phase_offset = vec2(1.8, -0.9);

// Tương tác người chơi: rẽ cỏ sang hai bên khi đi qua và đàn hồi bật lại
uniform vec3 player_pos = vec3(999.0, 0.0, 999.0);
uniform vec2 player_dir = vec2(1.0, 0.0);
uniform vec4 trail_0 = vec4(999.0, 999.0, 0.0, 0.0);
uniform vec4 trail_1 = vec4(999.0, 999.0, 0.0, 0.0);
uniform vec4 trail_2 = vec4(999.0, 999.0, 0.0, 0.0);
uniform vec4 trail_3 = vec4(999.0, 999.0, 0.0, 0.0);
uniform float bend_radius : hint_range(0.3, 2.5) = 1.15;
uniform float bend_max_px : hint_range(1.0, 3.0) = 3.0;

varying vec3 inst_pos;
varying float flip_sign;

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

void vertex() {
	inst_pos = MODEL_MATRIX[3].xyz;
	float h = hash21(inst_pos.xz);
	flip_sign = 1.0;
	if (random_flip && h > 0.5) {
		UV.x = 1.0 - UV.x;
		flip_sign = -1.0;
	}
}

void apply_trail(vec4 tr, vec2 pos_xz, inout float bx, inout float bd) {
	if (abs(tr.w) < 0.02) {
		return;
	}
	vec2 diff = pos_xz - tr.xy;
	float dist = length(diff);
	float prox = clamp(1.0 - dist / bend_radius, 0.0, 1.0);
	if (prox > 0.0) {
		float side = abs(diff.x) > 0.08 ? sign(diff.x) : (abs(tr.z) > 0.1 ? sign(tr.z) : 1.0);
		bx += side * prox * tr.w * bend_max_px;
		bd = max(bd, prox * max(tr.w, 0.0) * 1.1);
	}
}

void fragment() {
	// Pháp tuyến hướng lên-trái nhẹ để cỏ đón nắng mặt trời thấp tự nhiên và đồng đều
	NORMAL = normalize((VIEW_MATRIX * vec4(-0.18, 0.82, 0.54, 0.0)).xyz);

	vec2 tex_size = vec2(textureSize(albedo_tex, 0));
	vec2 texel = UV * tex_size;
	vec2 px = floor(texel);
	float row_from_bottom = (tex_size.y - 1.0) - px.y;

	float top_span = max(1.0, (tex_size.y - 2.0) - fixed_bottom_rows);
	float height_factor = clamp((row_from_bottom - fixed_bottom_rows) / top_span, 0.0, 1.0);

	float t = floor(TIME * anim_fps) / anim_fps;
	float phase = hash21(inst_pos.xz) * 6.28318;

	float wave_arg = dot(inst_pos.xz, vec2(0.42, 0.24)) - t * gust_speed;
	float gust = pow(0.5 + 0.5 * sin(wave_arg), 3.0);
	float micro = sin(t * wind_speed + phase) * 0.45;
	float wind_px = (gust * gust_pixels + micro) * wind_strength;

	float bend_x = 0.0;
	float bend_down = 0.0;
	if (abs(inst_pos.y - player_pos.y) < 1.2) {
		vec2 diff = inst_pos.xz - player_pos.xz;
		float dist = length(diff);
		float prox = clamp(1.0 - dist / bend_radius, 0.0, 1.0);
		if (prox > 0.0) {
			float fallback_side = hash21(inst_pos.xz + vec2(3.7, 1.9)) > 0.5 ? 1.0 : -1.0;
			float push_side = abs(diff.x) > 0.08 ? sign(diff.x) : (abs(player_dir.x) > 0.1 ? sign(player_dir.x) : fallback_side);
			bend_x += push_side * prox * bend_max_px;
			bend_down = max(bend_down, prox * 1.35);
		}
		apply_trail(trail_0, inst_pos.xz, bend_x, bend_down);
		apply_trail(trail_1, inst_pos.xz, bend_x, bend_down);
		apply_trail(trail_2, inst_pos.xz, bend_x, bend_down);
		apply_trail(trail_3, inst_pos.xz, bend_x, bend_down);
	}

	float shift_x = round(clamp((wind_px + bend_x) * height_factor, -3.0, 3.0));
	float shift_y = round(clamp(bend_down * height_factor, 0.0, 2.0));
	vec2 shifted_texel = texel - vec2(shift_x * flip_sign, shift_y);

	if (shifted_texel.x < 0.0 || shifted_texel.x >= tex_size.x || shifted_texel.y < 0.0 || shifted_texel.y >= tex_size.y) {
		discard;
	}

	// Chống shimmer bằng pixel-box AA cho màu, đồng thời giữ biên cắt alpha ổn định
	vec2 fw = max(fwidth(texel), vec2(0.0001));
	vec2 seam = floor(shifted_texel + 0.5);
	vec2 crisp = seam + clamp((shifted_texel - seam) / fw, -0.5, 0.5);
	vec2 mip_fade = 1.0 - smoothstep(vec2(0.65), vec2(1.45), fw);
	vec2 sample_uv = clamp(mix(shifted_texel, crisp, mip_fade * 0.85) / tex_size, vec2(0.0), vec2(1.0));

	vec4 tex = texture(albedo_tex, sample_uv);
	float cloud_mul = eval_cloud_shadow(inst_pos.xz);
	ALBEDO = tex.rgb * tint.rgb * cloud_mul;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness_value;
}
