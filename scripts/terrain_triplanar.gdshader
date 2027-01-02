shader_type spatial;

// Màu gốc trắng để không ám màu lên texture
uniform vec4 base_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
// Tinh chỉnh nhẹ sắc độ từng bề mặt (mặc định trắng = giữ nguyên 100%)
uniform vec4 grass_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 path_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 cliff_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// Lọc mipmap anisotropic kết hợp khử răng cưa pixel-box giúp pixel sắc nét ở gần mà không nhấp nháy khi di chuyển
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D path_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

// 64 px / 2 m = 32 px mỗi mét
uniform float tile_size : hint_range(0.5, 8.0) = 2.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.92;
uniform float pixel_aa_sharpness : hint_range(0.0, 1.0) = 0.85;

// Biến thiên màu diện rộng để giảm cảm giác lặp ô cỏ
uniform float grass_variation_scale : hint_range(0.02, 0.5) = 0.11;
uniform float grass_variation_strength : hint_range(0.0, 0.35) = 0.11;

// Đường đất uốn lượn với viền mềm, lởm chởm hòa vào cỏ
uniform float path_width : hint_range(0.3, 2.5) = 0.75;
uniform float path_edge_noise : hint_range(0.0, 0.6) = 0.28;
uniform float path_softness : hint_range(0.05, 0.8) = 0.32;

// Bản đồ khoảng cách đường đất sinh tự động từ heightmap text (tắt mặc định để tương thích ngược)
uniform bool use_path_map = false;
uniform bool use_vertex_flags = true;
uniform bool use_layered_cliff = false;
uniform float cliff_strip_width = 6.0;
uniform float cliff_strip_height = 3.375;
uniform float cliff_v_top = 0.08;
uniform sampler2D path_dist_tex : filter_linear, repeat_disable;
uniform vec4 terrain_bounds = vec4(-20.0, -20.0, 40.0, 40.0);
uniform float path_dist_max = 4.0;

// Bóng mây trôi dịu trên các mặt đón nắng (tắt mặc định = 0.0 để tương thích ngược)
uniform float cloud_shadow_strength : hint_range(0.0, 0.7) = 0.0;
uniform float cloud_shadow_scale : hint_range(0.01, 0.25) = 0.052;
uniform vec2 cloud_shadow_speed = vec2(0.45, 0.16);
uniform vec2 cloud_phase_offset = vec2(1.8, -0.9);
uniform vec3 sun_dir_world = vec3(-0.82, 0.42, -0.38);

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

// Lấy mẫu pixel-art chống nhấp nháy (anti-shimmer):
// - Khi texel lớn hơn 1 pixel màn hình: giữ biên ô pixel sắc nét
// - Khi texel nhỏ hơn 1 pixel màn hình (ở xa hoặc góc nghiêng): chuyển mượt sang mipmap anisotropic
vec3 sample_pixel_aa(sampler2D tex, vec2 uv) {
	vec2 tex_size = vec2(textureSize(tex, 0));
	vec2 texel = uv * tex_size;
	vec2 fw = max(fwidth(texel), vec2(0.0001));
	vec2 seam = floor(texel + 0.5);
	vec2 crisp = seam + clamp((texel - seam) / fw, -0.5, 0.5);
	// Giảm dần độ ép sắc khi texel bắt đầu nhỏ hơn pixel màn hình để triệt tiêu moiré/shimmer
	vec2 mip_fade = 1.0 - smoothstep(vec2(0.65), vec2(1.45), fw);
	vec2 final_texel = mix(texel, crisp, mip_fade * pixel_aa_sharpness);
	return texture(tex, final_texel / tex_size).rgb;
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

float path_distance(vec2 p) {
	float d = sd_segment(p, vec2(2.4, 3.0), vec2(1.7, 2.3));
	d = min(d, sd_segment(p, vec2(1.7, 2.3), vec2(1.85, 1.35)));
	d = min(d, sd_segment(p, vec2(1.85, 1.35), vec2(0.8, 0.75)));
	d = min(d, sd_segment(p, vec2(0.8, 0.75), vec2(0.0, 0.0)));
	d = min(d, sd_segment(p, vec2(0.0, 0.0), vec2(0.0, -4.35)));
	d = min(d, length(p - vec2(2.4, 3.0)) - 0.12);
	return d;
}

vec3 sample_grass_varied(vec2 uv, vec2 world_xz) {
	// Pha trộn mượt giữa 2 hướng xoay thay vì chuyển đột ngột để không bị nhảy pixel khi di chuyển
	vec2 uv0 = uv;
	vec2 uv90 = vec2(-uv.y, uv.x) + vec2(23.0, 39.0) / 64.0;
	vec3 c0 = sample_pixel_aa(grass_tex, uv0);
	vec3 c90 = sample_pixel_aa(grass_tex, uv90);
	float sel = smoothstep(0.38, 0.62, fbm(world_xz * 0.32 + vec2(5.2, 11.7)));
	return mix(c0, c90, sel);
}

float eval_cloud_shadow(vec2 xz) {
	if (cloud_shadow_strength <= 0.001) {
		return 1.0;
	}
	vec2 p = xz * cloud_shadow_scale - TIME * cloud_shadow_speed * cloud_shadow_scale + cloud_phase_offset;
	float c1 = fbm(p);
	float c2 = value_noise(p * 1.9 + vec2(4.3, -2.7));
	float density = c1 * 0.72 + c2 * 0.28;
	float shade = smoothstep(0.46, 0.74, density);
	// Giữ hành lang trung tâm quanh trại/đường đất sáng hơn nhẹ để dẫn mắt vào chủ thể
	float hero_clear = smoothstep(2.0, 12.0, length(xz - vec2(0.0, 5.5)));
	float final_shade = shade * mix(0.28, 1.0, hero_clear);
	return 1.0 - final_shade * cloud_shadow_strength;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_color = COLOR;
}

void fragment() {
	float uv_scale = 1.0 / tile_size;
	vec3 n = abs(world_normal);

	// Lấy mẫu triplanar chống shimmer theo tọa độ thế giới
	vec3 grass_col = sample_grass_varied(world_pos.xz * uv_scale, world_pos.xz) * grass_tint.rgb;
	vec3 path_col = sample_pixel_aa(path_tex, world_pos.xz * uv_scale) * path_tint.rgb;
	// High-frequency crisp packed-grit / pebble modulation (gated by mip_fade for zero shimmer)
	vec2 fw_12 = fwidth(world_pos.xz * 12.0);
	vec2 fw_26 = fwidth(world_pos.xz * 26.0);
	float grit_mid_fade = 1.0 - smoothstep(0.45, 1.15, max(fw_12.x, fw_12.y));
	float grit_fine_fade = 1.0 - smoothstep(0.45, 1.15, max(fw_26.x, fw_26.y));
	float grit_mid = (value_noise(world_pos.xz * 12.0 + vec2(4.7, 13.1)) - 0.5) * grit_mid_fade;
	float grit_fine = (value_noise(world_pos.xz * 26.0 + vec2(-9.3, 6.4)) - 0.5) * grit_fine_fade;
	float path_grit = 1.0 + grit_mid * 0.16 + grit_fine * 0.12;
	float pebble_speck = smoothstep(0.74, 0.90, value_noise(world_pos.xz * 26.0 + vec2(21.4, -7.8))) * grit_fine_fade;
	path_col = path_col * path_grit * mix(vec3(1.0), vec3(0.84, 0.79, 0.70), pebble_speck * 0.42);
	vec3 cliff_x;
	vec3 cliff_z;
	if (use_layered_cliff) {
		float depth_m = v_color.a * 4.0;
		float v_raw = cliff_v_top + depth_m / max(cliff_strip_height, 0.25);
		// Keep thin grass lip pinned to top edge; wrap taller drops cleanly inside rock strata
		float v_cliff = (v_raw <= 0.98) ? v_raw : 0.44 + fract((v_raw - 0.98) / 0.54) * 0.54;
		cliff_x = sample_pixel_aa(cliff_tex, vec2(world_pos.z / max(cliff_strip_width, 0.5), v_cliff));
		cliff_z = sample_pixel_aa(cliff_tex, vec2(world_pos.x / max(cliff_strip_width, 0.5), v_cliff));
	} else {
		cliff_x = sample_pixel_aa(cliff_tex, vec2(world_pos.z, -world_pos.y) * uv_scale);
		cliff_z = sample_pixel_aa(cliff_tex, vec2(world_pos.x, -world_pos.y) * uv_scale);
	}
	float side_blend = smoothstep(0.42, 0.58, n.x / max(n.x + n.z, 0.001));
	vec3 cliff_col = mix(cliff_z, cliff_x, side_blend) * cliff_tint.rgb;

	// Biến thiên màu diện rộng cho thảm cỏ (sắc olive vàng ấm chuyển sang rêu sẫm tự nhiên)
	float n1 = fbm(world_pos.xz * grass_variation_scale);
	float n2 = fbm(world_pos.xz * grass_variation_scale * 0.45 + vec2(17.3, 9.1));
	vec3 tint_shift = mix(vec3(0.92, 0.98, 0.88), vec3(1.10, 1.02, 0.82), n1);
	float val_shift = 1.0 + (n2 - 0.5) * 2.0 * grass_variation_strength;
	grass_col *= mix(vec3(1.0), tint_shift, clamp(grass_variation_strength * 4.5, 0.0, 1.0)) * val_shift;

	// Mip-gated tufted micro-blade contrast so ground between MultiMesh blades blends as a velvety carpet
	vec2 turf_uv_mid = vec2(world_pos.x * 14.0, world_pos.z * 9.5);
	vec2 turf_uv_fine = vec2(world_pos.x * 19.0, world_pos.z * 28.0);
	vec2 fw_t14 = fwidth(turf_uv_mid);
	vec2 fw_t28 = fwidth(turf_uv_fine);
	float turf_mid_fade = 1.0 - smoothstep(0.45, 1.15, max(fw_t14.x, fw_t14.y));
	float turf_fine_fade = 1.0 - smoothstep(0.45, 1.15, max(fw_t28.x, fw_t28.y));
	float turf_fade = max(turf_mid_fade, turf_fine_fade);
	float tuft_a = value_noise(turf_uv_mid + vec2(3.7, -8.2));
	float tuft_b = value_noise(turf_uv_fine + vec2(-11.4, 5.9));
	float turf_val = mix(0.5, tuft_a, turf_mid_fade) * 0.58 + mix(0.5, tuft_b, turf_fine_fade) * 0.42;
	float turf_t = smoothstep(0.22, 0.78, turf_val);
	vec3 turf_col_mul = mix(vec3(0.84, 0.86, 0.80), vec3(1.12, 1.10, 0.96), turf_t);
	grass_col *= mix(vec3(1.0), turf_col_mul, turf_fade);

	// Hòa trộn mềm, tự nhiên giữa đường đất và cỏ (liên tục không nhảy bậc pixel khi di chuyển)
	float coarse_wobble = (fbm(world_pos.xz * 1.45 + vec2(3.1, 7.4)) - 0.5) * 2.0 * path_edge_noise;
	float edge_med_breakup = (value_noise(world_pos.xz * 3.8 + vec2(-6.1, 14.3)) - 0.5) * 1.15 * path_edge_noise;
	float tuft_breakup = (value_noise(world_pos.xz * 6.5 + vec2(9.2, 2.8)) - 0.5) * 0.22;
	float raw_dist = path_distance(world_pos.xz);
	if (use_path_map) {
		vec2 map_uv = clamp((world_pos.xz - terrain_bounds.xy) / terrain_bounds.zw, vec2(0.0), vec2(1.0));
		raw_dist = texture(path_dist_tex, map_uv).r * path_dist_max;
	}
	float d_path = raw_dist + coarse_wobble + edge_med_breakup + tuft_breakup;
	float path_mask = smoothstep(path_width + path_softness, path_width - path_softness, d_path);

	// Cỏ/đường đất trên mặt hướng lên, vách đá trên mặt bên
	float top_mask = smoothstep(0.55, 0.72, world_normal.y);
	float ao = 1.0;
	float wetness = 0.0;
	if (use_path_map && use_vertex_flags) {
		ao = clamp(v_color.r, 0.24, 1.0);
		if (use_layered_cliff) {
			ao = mix(ao, mix(0.76, 1.0, ao), 1.0 - top_mask);
		}
		float lip_mask = step(0.5, v_color.g);
		top_mask = max(top_mask, lip_mask);
		path_mask *= (1.0 - lip_mask);
		wetness = clamp(v_color.b, 0.0, 1.0);
		cliff_col *= mix(1.0, 0.60, wetness);
	}

	vec3 top_col = mix(grass_col, path_col, path_mask);
	vec3 surface_col = mix(cliff_col, top_col, top_mask) * base_color.rgb * ao;

	// Áp bóng mây trôi dịu chủ yếu lên các bề mặt hướng về mặt trời
	if (cloud_shadow_strength > 0.001) {
		float sun_face = smoothstep(-0.15, 0.55, dot(normalize(world_normal), normalize(sun_dir_world)));
		float cloud_mul = mix(1.0, eval_cloud_shadow(world_pos.xz), sun_face);
		surface_col *= cloud_mul;
	}

	ALBEDO = surface_col;
	ROUGHNESS = mix(roughness_value, 0.48, wetness * (1.0 - top_mask));
}
