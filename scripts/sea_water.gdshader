shader_type spatial;

// Mặt nước phong cách pixel art (dùng chung cho biển Titan & dòng sông khu chợ):
// Sóng phân tầng theo lưới pixel, chảy chậm theo hướng dòng, bọt trắng sát vách đá/bờ và phản chiếu ấm từ đèn lồng
uniform vec4 deep_color : source_color = vec4(0.08, 0.21, 0.26, 1.0);
uniform vec4 mid_color : source_color = vec4(0.13, 0.31, 0.35, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.21, 0.43, 0.44, 1.0);
uniform vec4 highlight_color : source_color = vec4(0.42, 0.58, 0.58, 1.0);
uniform vec4 foam_color : source_color = vec4(0.84, 0.88, 0.85, 1.0);

uniform float pixel_density : hint_range(8.0, 32.0) = 16.0;
uniform float anim_fps : hint_range(2.0, 16.0) = 6.0;
uniform float foam_width : hint_range(0.15, 1.4) = 0.65;

// Tham số mở rộng cho dòng sông chảy chậm & ánh phản chiếu ấm (mặc định giữ nguyên mặt biển Titan)
uniform vec2 flow_velocity = vec2(0.0, 0.0);
uniform float wave_speed : hint_range(0.15, 2.0) = 1.0;
uniform float surf_band_strength : hint_range(0.0, 1.0) = 0.92;

// Phản chiếu ánh sáng ấm từ các đèn lồng ven sông: xyz = (world_x, world_z, radius), w = intensity
uniform int lantern_count : hint_range(0, 6) = 0;
uniform vec4 lantern_0 = vec4(0.0, 0.0, 3.5, 0.0);
uniform vec4 lantern_1 = vec4(0.0, 0.0, 3.5, 0.0);
uniform vec4 lantern_2 = vec4(0.0, 0.0, 3.5, 0.0);
uniform vec4 lantern_3 = vec4(0.0, 0.0, 3.5, 0.0);
uniform vec4 lantern_4 = vec4(0.0, 0.0, 3.5, 0.0);
uniform vec4 lantern_5 = vec4(0.0, 0.0, 3.5, 0.0);
uniform vec4 lantern_reflect_color : source_color = vec4(1.0, 0.72, 0.32, 1.0);

// Bản đồ khoảng cách tới chân vách đá / kè đá do builder sinh ra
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

float eval_lantern_reflect(vec2 px, vec4 lantern, float shimmer, float ridge) {
	if (lantern.w <= 0.001 || lantern.z <= 0.01) {
		return 0.0;
	}
	vec2 d = px - lantern.xy;
	// Kéo dài vệt phản chiếu nhẹ dọc trục nhìn (+Z) và gợn ngang theo sóng pixel
	float rx = max(lantern.z * 0.62, 0.4);
	float rz = max(lantern.z * 1.18, 0.6);
	float dist_norm = length(vec2(d.x / rx, (d.y - 0.35) / rz));
	float falloff = smoothstep(1.0, 0.08, dist_norm);
	if (falloff <= 0.001) {
		return 0.0;
	}
	// Chia vệt sáng thành từng mảng pixel lấp lánh mềm theo mặt sóng
	float bands = smoothstep(0.28, 0.82, shimmer * 0.65 + ridge * 0.35);
	float core = smoothstep(0.55, 0.0, dist_norm) * 0.42;
	return lantern.w * (falloff * falloff * (0.34 + 0.66 * bands) + core * falloff);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Khóa tọa độ theo lưới pixel thế giới và bước thời gian rời rạc kiểu pixel art
	vec2 px = floor(world_pos.xz * pixel_density) / pixel_density;
	float t = floor(TIME * anim_fps) / anim_fps;
	float tw = t * wave_speed;
	vec2 flow_px = px - flow_velocity * t;

	// Tính khoảng cách từ điểm nước tới chân vách đá / kè đá gần nhất (cả ngoài vùng lưới)
	vec2 bounds_max = shore_bounds.xy + shore_bounds.zw;
	vec2 outside = max(vec2(0.0), max(shore_bounds.xy - px, px - bounds_max));
	vec2 suv = clamp((px - shore_bounds.xy) / shore_bounds.zw, vec2(0.0), vec2(1.0));
	float shore_d = texture(shore_dist_tex, suv).r * shore_dist_max + length(outside);

	// Các lớp sóng ngang pixel hóa trôi chậm trên mặt nước
	float n_broad = value_noise(vec2(flow_px.x * 0.28 + tw * 0.24, flow_px.y * 0.95 - tw * 0.36));
	float n_detail = value_noise(vec2(flow_px.x * 0.85 - tw * 0.22, flow_px.y * 2.2 + tw * 0.30));
	float ridge = sin(flow_px.y * 2.35 + n_broad * 4.4 - tw * 1.35) * 0.5 + 0.5;
	float wave_val = ridge * 0.62 + n_detail * 0.38;

	// Chuyển tông từ nước sâu sang vùng nước nông gần vách đá
	float shallow_reach = mix(1.35, 4.2, surf_band_strength);
	float shallow_zone = smoothstep(shallow_reach, 0.25, shore_d + (n_broad - 0.5) * mix(0.35, 0.9, surf_band_strength));
	vec3 base_col = mix(deep_color.rgb, mid_color.rgb, step(0.45, wave_val));
	base_col = mix(base_col, shallow_color.rgb, step(0.44, shallow_zone + wave_val * 0.22));

	// Vệt sáng ngọn sóng ngang rời rạc
	float crest_mask = step(0.76, wave_val) * step(0.42, n_detail);
	vec3 water_col = mix(base_col, highlight_color.rgb, crest_mask * 0.78);

	// Đốm sáng lấp lánh nhẹ (giữ dưới ngưỡng bloom)
	float glint = step(0.952, hash21(floor(flow_px * pixel_density * 0.5) + vec2(floor(tw * 2.0) * 1.7, 3.1))) * step(0.55, ridge);
	water_col = mix(water_col, foam_color.rgb, glint * 0.5);

	// Bọt trắng bám sát chân vách đá / kè đá + gợn sóng vỗ nhịp vào bờ
	float noise_amp = mix(0.38, 1.0, surf_band_strength);
	float coast_noise = ((value_noise(flow_px * 1.65 + vec2(tw * 0.25, -tw * 0.2)) - 0.5) * 0.46
		+ (value_noise(flow_px * 3.8 - vec2(tw * 0.35, tw * 0.3)) - 0.5) * 0.22) * noise_amp;
	float tide = sin(tw * 1.65 + px.x * 0.35 + px.y * 0.35) * mix(0.05, 0.14, surf_band_strength);
	float d_wobble = shore_d + coast_noise + tide;

	float inner_foam = step(d_wobble, foam_width);
	float froth_halo = step(d_wobble, foam_width + mix(0.16, 0.36, surf_band_strength));

	// Vòng bọt thứ hai vỗ nhịp cách chân vách (mạnh ngoài biển, tắt hẳn trên sông êm)
	float surf_phase = sin(shore_d * 4.5 + tw * 2.3 + coast_noise * 2.8);
	float surf_band = step(0.70, surf_phase) * step(foam_width * 0.65, shore_d) * step(shore_d, 2.2 + coast_noise);
	float foam_mask = clamp(max(inner_foam, surf_band * surf_band_strength), 0.0, 1.0);

	water_col = mix(water_col, mix(shallow_color.rgb, foam_color.rgb, 0.42), froth_halo * (1.0 - foam_mask));

	// Phản chiếu ánh vàng ấm dịu của đèn lồng ven sông (bị giảm đi ở vùng bọt trắng)
	float refl = 0.0;
	if (lantern_count > 0) {
		float shimmer = value_noise(vec2(px.x * 2.8 + sin(tw * 1.4 + px.y * 2.0) * 0.35, flow_px.y * 3.4));
		if (lantern_count >= 1) refl += eval_lantern_reflect(px, lantern_0, shimmer, ridge);
		if (lantern_count >= 2) refl += eval_lantern_reflect(px, lantern_1, shimmer, ridge);
		if (lantern_count >= 3) refl += eval_lantern_reflect(px, lantern_2, shimmer, ridge);
		if (lantern_count >= 4) refl += eval_lantern_reflect(px, lantern_3, shimmer, ridge);
		if (lantern_count >= 5) refl += eval_lantern_reflect(px, lantern_4, shimmer, ridge);
		if (lantern_count >= 6) refl += eval_lantern_reflect(px, lantern_5, shimmer, ridge);
		refl = clamp(refl, 0.0, 0.85) * (1.0 - foam_mask * 0.72);
	}

	vec3 final_col = mix(water_col, foam_color.rgb, foam_mask);
	vec3 warm_glow = lantern_reflect_color.rgb * refl;
	final_col = mix(final_col, lantern_reflect_color.rgb * 0.92, refl * 0.55);

	// Bù ánh sáng nhẹ để nước và bọt trong bóng kè đá vẫn giữ sắc xanh ngọc / phản chiếu ấm tự nhiên
	ALBEDO = final_col * 0.72;
	EMISSION = final_col * mix(0.24, 0.46, foam_mask) + warm_glow * 0.38;
	ROUGHNESS = mix(0.36, 0.90, foam_mask);
	SPECULAR = mix(0.38, 0.06, foam_mask);
}
