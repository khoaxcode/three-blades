shader_type spatial;

// Mặt nước phong cách pixel art (dùng chung cho biển Titan & dòng sông khu chợ):
// - Khử nhấp nháy theo khoảng cách (anti-shimmer) khi góc camera thấp nhìn xa ra chân trời
// - Đường nắng lấp lánh (sun glitter) trên mặt biển Titan và hòa sương chân trời mềm mại
// - Tương thích ngược 100% với dòng sông khu chợ (các tham số mở rộng mặc định = 0)
uniform vec4 deep_color : source_color = vec4(0.08, 0.21, 0.26, 1.0);
uniform vec4 mid_color : source_color = vec4(0.13, 0.31, 0.35, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.21, 0.43, 0.44, 1.0);
uniform vec4 highlight_color : source_color = vec4(0.42, 0.58, 0.58, 1.0);
uniform vec4 foam_color : source_color = vec4(0.84, 0.88, 0.85, 1.0);

uniform float pixel_density : hint_range(4.0, 32.0) = 16.0;
uniform float anim_fps : hint_range(2.0, 16.0) = 6.0;
uniform float foam_width : hint_range(0.15, 1.4) = 0.65;

// Tham số mở rộng cho dòng sông chảy chậm & ánh phản chiếu ấm
uniform vec2 flow_velocity = vec2(0.0, 0.0);
uniform float wave_speed : hint_range(0.15, 2.0) = 1.0;
uniform float surf_band_strength : hint_range(0.0, 1.0) = 0.92;

// Nắng lấp lánh trên mặt biển & sương chân trời (mặc định tắt = 0.0 cho dòng sông khu chợ)
uniform float sun_glitter_strength : hint_range(0.0, 2.5) = 0.0;
uniform vec3 sun_glitter_dir = vec3(-0.24, 0.14, -0.96);
uniform vec4 sun_glitter_color : source_color = vec4(1.0, 0.95, 0.80, 1.0);
uniform float sun_glitter_spread : hint_range(2.0, 48.0) = 11.0;
uniform float horizon_fade_start : hint_range(20.0, 300.0) = 90.0;
uniform float horizon_fade_end : hint_range(60.0, 600.0) = 320.0;
uniform vec4 horizon_color : source_color = vec4(0.76, 0.78, 0.74, 1.0);
uniform float horizon_fade_strength : hint_range(0.0, 1.0) = 0.0;
// Hòa tan biển 3D mượt vào nền tranh vẽ (mặc định = 0.0 cho dòng sông khu chợ)
uniform float backdrop_blend_strength : hint_range(0.0, 1.0) = 0.0;
uniform float backdrop_fade_start = 3.0;
uniform float backdrop_fade_end = 11.5;
uniform float water_brightness : hint_range(0.2, 1.5) = 1.0;
uniform float water_emission_scale : hint_range(0.0, 1.5) = 1.0;
uniform float cloud_shadow_strength : hint_range(0.0, 0.6) = 0.0;
uniform float cloud_shadow_scale : hint_range(0.01, 0.25) = 0.052;
uniform vec2 cloud_shadow_speed = vec2(0.45, 0.16);
uniform vec2 cloud_phase_offset = vec2(1.8, -0.9);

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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * value_noise(p);
		p *= 2.02;
		a *= 0.5;
	}
	return v;
}

float eval_lantern_reflect(vec2 px, vec4 lantern, float shimmer, float ridge) {
	if (lantern.w <= 0.001 || lantern.z <= 0.01) {
		return 0.0;
	}
	vec2 d = px - lantern.xy;
	float rx = max(lantern.z * 0.62, 0.4);
	float rz = max(lantern.z * 1.18, 0.6);
	float dist_norm = length(vec2(d.x / rx, (d.y - 0.35) / rz));
	float falloff = smoothstep(1.0, 0.08, dist_norm);
	if (falloff <= 0.001) {
		return 0.0;
	}
	float bands = smoothstep(0.28, 0.82, shimmer * 0.65 + ridge * 0.35);
	float core = smoothstep(0.55, 0.0, dist_norm) * 0.42;
	return lantern.w * (falloff * falloff * (0.34 + 0.66 * bands) + core * falloff);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Tính khoảng cách camera và độ lớn footprint để chuyển mượt từ pixel sắc ở gần sang sóng êm chống shimmer ở xa
	float cam_dist = distance(CAMERA_POSITION_WORLD, world_pos);
	float px_foot = length(fwidth(world_pos.xz)) * pixel_density;
	float far_smooth = smoothstep(0.55, 2.6, px_foot);

	vec2 snapped_px = floor(world_pos.xz * pixel_density) / pixel_density;
	vec2 px = mix(snapped_px, world_pos.xz, far_smooth);
	float t = mix(floor(TIME * anim_fps) / anim_fps, TIME, far_smooth);
	float tw = t * wave_speed;
	vec2 flow_px = px - flow_velocity * t;

	// Khoảng cách tới chân vách đá / kè đá
	vec2 bounds_max = shore_bounds.xy + shore_bounds.zw;
	vec2 outside = max(vec2(0.0), max(shore_bounds.xy - px, px - bounds_max));
	vec2 suv = clamp((px - shore_bounds.xy) / shore_bounds.zw, vec2(0.0), vec2(1.0));
	float shore_d = texture(shore_dist_tex, suv).r * shore_dist_max + length(outside);

	// Các lớp sóng ngang trôi chậm (giảm dần tần số cao khi nhìn xa để triệt tiêu shimmer)
	float detail_fade = 1.0 - smoothstep(32.0, 140.0, cam_dist);
	float n_broad = value_noise(vec2(flow_px.x * 0.22 + tw * 0.20, flow_px.y * 0.72 - tw * 0.30));
	float n_detail = mix(0.5, value_noise(vec2(flow_px.x * 0.75 - tw * 0.18, flow_px.y * 1.9 + tw * 0.25)), detail_fade);
	float ridge_freq = mix(2.15, 0.58, smoothstep(25.0, 180.0, cam_dist));
	float ridge = sin(flow_px.y * ridge_freq + n_broad * 4.8 - tw * 1.25) * 0.5 + 0.5;
	float wave_val = ridge * 0.52 + n_detail * 0.28 + n_broad * 0.20;

	// Độ mềm cạnh chuyển màu tỷ lệ theo khoảng cách chống nhấp nháy
	float edge_w = mix(0.035, 0.24, far_smooth);
	float shallow_reach = mix(1.35, 4.4, surf_band_strength);
	float shallow_zone = smoothstep(shallow_reach, 0.25, shore_d + (n_broad - 0.5) * mix(0.35, 0.9, surf_band_strength));
	vec3 base_col = mix(deep_color.rgb, mid_color.rgb, smoothstep(0.45 - edge_w, 0.45 + edge_w, wave_val));
	base_col = mix(base_col, shallow_color.rgb, smoothstep(0.44 - edge_w, 0.44 + edge_w, shallow_zone + wave_val * 0.22));

	// Vệt sáng ngọn sóng ngang
	float crest_mask = smoothstep(0.74 - edge_w, 0.78 + edge_w, wave_val) * smoothstep(0.38 - edge_w, 0.46 + edge_w, n_detail);
	vec3 water_col = mix(base_col, highlight_color.rgb, crest_mask * mix(0.75, 0.42, far_smooth));

	// Bọt trắng bám sát chân vách đá / kè đá
	float noise_amp = mix(0.38, 1.0, surf_band_strength);
	float coast_noise = ((value_noise(flow_px * 1.65 + vec2(tw * 0.25, -tw * 0.2)) - 0.5) * 0.46
		+ (value_noise(flow_px * 3.8 - vec2(tw * 0.35, tw * 0.3)) - 0.5) * 0.22 * detail_fade) * noise_amp;
	float tide = sin(tw * 1.65 + px.x * 0.35 + px.y * 0.35) * mix(0.05, 0.14, surf_band_strength);
	float d_wobble = shore_d + coast_noise + tide;

	float inner_foam = smoothstep(foam_width + edge_w * 2.0, foam_width - edge_w * 2.0, d_wobble);
	float froth_halo = smoothstep(foam_width + mix(0.16, 0.36, surf_band_strength) + edge_w * 2.0, foam_width, d_wobble);

	float surf_phase = sin(shore_d * 4.5 + tw * 2.3 + coast_noise * 2.8);
	float surf_band = smoothstep(0.66, 0.76, surf_phase) * smoothstep(foam_width * 0.55, foam_width * 0.85, shore_d) * smoothstep(2.4 + coast_noise, 1.8 + coast_noise, shore_d);
	float foam_mask = clamp(max(inner_foam, surf_band * surf_band_strength), 0.0, 1.0) * smoothstep(140.0, 35.0, cam_dist);

	water_col = mix(water_col, mix(shallow_color.rgb, foam_color.rgb, 0.42), froth_halo * (1.0 - foam_mask) * 0.75);

	// Phản chiếu đèn lồng ven sông (chỉ bật khi lantern_count > 0)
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

	// Bóng mây trôi dịu trên mặt biển
	if (cloud_shadow_strength > 0.001) {
		vec2 cp = world_pos.xz * cloud_shadow_scale - TIME * cloud_shadow_speed * cloud_shadow_scale + cloud_phase_offset;
		float cm = smoothstep(0.45, 0.76, fbm(cp));
		water_col *= (1.0 - cm * cloud_shadow_strength * 0.85);
	}

	// Đường phản chiếu nắng lấp lánh (sun glitter) trên mặt biển hướng về vầng sáng chân trời
	vec3 glitter_emit = vec3(0.0);
	if (sun_glitter_strength > 0.001) {
		vec3 view_dir = normalize(world_pos - CAMERA_POSITION_WORLD);
		vec3 sdir = normalize(sun_glitter_dir);
		// Căn theo phương ngang tới mặt trời + góc phản chiếu Fresnel
		float az_align = max(dot(normalize(vec2(view_dir.x, view_dir.z)), normalize(vec2(sdir.x, sdir.z))), 0.0);
		float sun_band = pow(az_align, sun_glitter_spread);
		float wide_sheen = pow(az_align, max(sun_glitter_spread * 0.28, 2.0));
		float fresnel = pow(1.0 - clamp(-view_dir.y, 0.0, 1.0), 3.0);

		// Lấp lánh pixel-stepped sắc nét, thưa thoáng trên nền biển xanh slate-teal (khử nhấp nháy ở xa)
		vec2 gpx = floor(world_pos.xz * 2.2) / 2.2;
		float spark_n1 = value_noise(vec2(gpx.x * 0.92 + t * 0.38, gpx.y * 1.35 - t * 0.44));
		float spark_n2 = value_noise(vec2(gpx.x * 1.85 - t * 0.31 + 3.7, gpx.y * 2.15 + t * 0.34 - 1.9));
		float spark_patch = fbm(vec2(world_pos.x * 0.16 + tw * 0.10, world_pos.z * 0.24 - tw * 0.14));
		float glint_raw = spark_n1 * 0.48 + spark_n2 * 0.32 + spark_patch * 0.20;
		float glint_anti_shimmer = 1.0 - smoothstep(120.0, 280.0, cam_dist);
		float sparkle = smoothstep(0.75, 0.92, glint_raw) * glint_anti_shimmer;
		float dist_gate = smoothstep(14.0, 44.0, cam_dist);

		float sheen_amt = wide_sheen * (0.06 + 0.12 * fresnel) * dist_gate * sun_glitter_strength;
		float spark_amt = (0.30 + 0.70 * sun_band) * sparkle * dist_gate * sun_glitter_strength;
		water_col = mix(water_col, sun_glitter_color.rgb, clamp(sheen_amt * 0.22, 0.0, 0.18));
		glitter_emit = sun_glitter_color.rgb * (spark_amt * 0.68 + sheen_amt * 0.10);
	}

	vec3 final_col = mix(water_col, foam_color.rgb, foam_mask);
	vec3 warm_glow = lantern_reflect_color.rgb * refl;
	final_col = mix(final_col, lantern_reflect_color.rgb * 0.92, refl * 0.55);

	// Hòa mờ mặt biển xa vào lớp sương chân trời để không thấy mép biển cứng
	float h_fade = 0.0;
	if (horizon_fade_strength > 0.001) {
		h_fade = smoothstep(horizon_fade_start, horizon_fade_end, cam_dist) * horizon_fade_strength;
		final_col = mix(final_col, horizon_color.rgb, h_fade);
	}

	ALBEDO = final_col * (0.74 * water_brightness);
	EMISSION = final_col * (mix(0.24, 0.44, max(foam_mask, h_fade * 0.85)) * water_emission_scale) + warm_glow * 0.38 + glitter_emit * (1.0 - foam_mask * 0.5);
	ROUGHNESS = mix(0.78, 0.94, foam_mask);
	SPECULAR = mix(0.08, 0.02, foam_mask);
	if (backdrop_blend_strength > 0.001) {
		float shore_alpha = 1.0 - smoothstep(backdrop_fade_start, backdrop_fade_end, shore_d) * backdrop_blend_strength;
		ALPHA = clamp(max(shore_alpha, foam_mask), 0.0, 1.0);
	}
}
