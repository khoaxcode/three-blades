shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Shader cỏ & hoa kiểu pixel art: không bẻ cong quad, chỉ dịch texel nguyên pixel ở 8 fps
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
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

void vertex() {
	// Giữ nguyên hoàn toàn đỉnh của quad (không bẻ, không kéo giãn)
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
	// Pháp tuyến cố định theo thế giới để mọi cụm cỏ/hoa nhận sáng đồng đều
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 0.55, 0.835, 0.0)).xyz);

	vec2 tex_size = vec2(textureSize(albedo_tex, 0));
	vec2 px = floor(UV * tex_size);
	float row_from_bottom = (tex_size.y - 1.0) - px.y;

	// Chỉ các hàng pixel phía trên mới dịch chuyển, hàng gốc luôn đứng yên
	float top_span = max(1.0, (tex_size.y - 2.0) - fixed_bottom_rows);
	float height_factor = clamp((row_from_bottom - fixed_bottom_rows) / top_span, 0.0, 1.0);

	// Thời gian nhảy bước cố định 8 fps
	float t = floor(TIME * anim_fps) / anim_fps;
	float phase = hash21(inst_pos.xz) * 6.28318;

	// Sóng gió di chuyển băng qua bãi cỏ
	float wave_arg = dot(inst_pos.xz, vec2(0.42, 0.24)) - t * gust_speed;
	float gust = pow(0.5 + 0.5 * sin(wave_arg), 3.0);
	float micro = sin(t * wind_speed + phase) * 0.45;
	float wind_px = (gust * gust_pixels + micro) * wind_strength;

	// Độ rẽ cỏ khi người chơi bước qua + độ bật đàn hồi sau khi rời đi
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

	// Chỉ dịch chuyển theo số nguyên pixel
	float shift_x = round(clamp((wind_px + bend_x) * height_factor, -3.0, 3.0));
	float shift_y = round(clamp(bend_down * height_factor, 0.0, 2.0));
	vec2 sample_px = vec2(px.x - shift_x * flip_sign, px.y - shift_y);

	if (sample_px.x < 0.0 || sample_px.x >= tex_size.x || sample_px.y < 0.0 || sample_px.y >= tex_size.y) {
		discard;
	}

	vec4 tex = texture(albedo_tex, (sample_px + 0.5) / tex_size);
	ALBEDO = tex.rgb * tint.rgb;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness_value;
}
