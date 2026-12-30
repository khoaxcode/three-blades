shader_type spatial;

// Mặt biển phong cách pixel art: sóng phân tầng theo lưới pixel & bọt trắng sát chân vách đá
uniform vec4 deep_color : source_color = vec4(0.08, 0.21, 0.26, 1.0);
uniform vec4 mid_color : source_color = vec4(0.13, 0.31, 0.35, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.21, 0.43, 0.44, 1.0);
uniform vec4 highlight_color : source_color = vec4(0.42, 0.58, 0.58, 1.0);
uniform vec4 foam_color : source_color = vec4(0.84, 0.88, 0.85, 1.0);

uniform float pixel_density : hint_range(8.0, 32.0) = 16.0;
uniform float anim_fps : hint_range(2.0, 16.0) = 6.0;
uniform float foam_width : hint_range(0.2, 1.4) = 0.65;

// Bản đồ khoảng cách tới chân vách đá do terrain_builder sinh ra
uniform sampler2D shore_dist_tex : filter_linear, repeat_disable;
uniform vec4 shore_bounds = vec4(-24.0, -24.0, 48.0, 48.0);
uniform float shore_dist_max = 6.0;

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

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Khóa tọa độ theo lưới pixel thế giới và bước thời gian rời rạc kiểu pixel art
	vec2 px = floor(world_pos.xz * pixel_density) / pixel_density;
	float t = floor(TIME * anim_fps) / anim_fps;

	// Tính khoảng cách từ điểm nước tới chân vách đá gần nhất (cả ngoài vùng lưới)
	vec2 bounds_max = shore_bounds.xy + shore_bounds.zw;
	vec2 outside = max(vec2(0.0), max(shore_bounds.xy - px, px - bounds_max));
	vec2 suv = clamp((px - shore_bounds.xy) / shore_bounds.zw, vec2(0.0), vec2(1.0));
	float shore_d = texture(shore_dist_tex, suv).r * shore_dist_max + length(outside);

	// Các lớp sóng ngang pixel hóa trôi chậm trên mặt biển
	float n_broad = value_noise(vec2(px.x * 0.28 + t * 0.24, px.y * 0.95 - t * 0.36));
	float n_detail = value_noise(vec2(px.x * 0.85 - t * 0.22, px.y * 2.2 + t * 0.30));
	float ridge = sin(px.y * 2.35 + n_broad * 4.4 - t * 1.35) * 0.5 + 0.5;
	float wave_val = ridge * 0.62 + n_detail * 0.38;

	// Chuyển tông từ biển sâu sang vùng nước nông gần vách đá
	float shallow_zone = smoothstep(4.2, 0.4, shore_d + (n_broad - 0.5) * 0.9);
	vec3 base_col = mix(deep_color.rgb, mid_color.rgb, step(0.45, wave_val));
	base_col = mix(base_col, shallow_color.rgb, step(0.44, shallow_zone + wave_val * 0.22));

	// Vệt sáng ngọn sóng ngang rời rạc
	float crest_mask = step(0.76, wave_val) * step(0.42, n_detail);
	vec3 water_col = mix(base_col, highlight_color.rgb, crest_mask * 0.78);

	// Đốm sáng lấp lánh nhẹ (giữ dưới ngưỡng bloom)
	float glint = step(0.952, hash21(floor(px * pixel_density * 0.5) + vec2(floor(t * 2.0) * 1.7, 3.1))) * step(0.55, ridge);
	water_col = mix(water_col, foam_color.rgb, glint * 0.5);

	// Bọt trắng bám sát chân vách đá + gợn sóng vỗ nhịp vào bờ
	float coast_noise = (value_noise(px * 1.65 + vec2(t * 0.25, -t * 0.2)) - 0.5) * 0.46
		+ (value_noise(px * 3.8 - vec2(t * 0.35, t * 0.3)) - 0.5) * 0.22;
	float tide = sin(t * 1.65 + px.x * 0.35 + px.y * 0.35) * 0.14;
	float d_wobble = shore_d + coast_noise + tide;

	float inner_foam = step(d_wobble, foam_width);
	float froth_halo = step(d_wobble, foam_width + 0.36);

	// Vòng bọt thứ hai vỗ nhịp cách chân vách một quãng nhỏ
	float surf_phase = sin(shore_d * 4.5 + t * 2.3 + coast_noise * 2.8);
	float surf_band = step(0.70, surf_phase) * step(foam_width * 0.65, shore_d) * step(shore_d, 2.2 + coast_noise);
	float foam_mask = clamp(max(inner_foam, surf_band * 0.92), 0.0, 1.0);

	water_col = mix(water_col, mix(shallow_color.rgb, foam_color.rgb, 0.42), froth_halo * (1.0 - foam_mask));
	vec3 final_col = mix(water_col, foam_color.rgb, foam_mask);

	// Bù ánh sáng nhẹ để nước và bọt trong bóng vách đá vẫn giữ sắc xanh ngọc / trắng bọt tự nhiên
	ALBEDO = final_col * 0.72;
	EMISSION = final_col * mix(0.24, 0.46, foam_mask);
	ROUGHNESS = mix(0.36, 0.90, foam_mask);
	SPECULAR = mix(0.38, 0.06, foam_mask);
}
