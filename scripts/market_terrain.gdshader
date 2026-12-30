shader_type spatial;

// Shader địa hình quảng trường chợ (32 px/m, nearest, matte):
// Cỏ, đá cuội ít tương phản có biến thiên màu mảng lớn + mảng đất mòn + rêu sát chân tường nhà, và mép bậc thang sáng rõ
uniform vec4 base_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform sampler2D grass_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D cobble_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D path_tex : source_color, filter_nearest, repeat_enable;
uniform sampler2D wall_tex : source_color, filter_nearest, repeat_enable;

// 64 px / 2.0 m = 32 px/m đồng nhất với nhân vật và nhà làng
uniform float tile_size : hint_range(0.5, 8.0) = 2.0;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.96;

// Biến thiên sắc độ diện rộng cho cỏ và đá cuội quảng trường
uniform float grass_variation_scale : hint_range(0.02, 0.5) = 0.11;
uniform float grass_variation_strength : hint_range(0.0, 0.3) = 0.11;
uniform float cobble_variation_scale : hint_range(0.02, 0.4) = 0.085;
uniform float cobble_variation_strength : hint_range(0.0, 0.35) = 0.16;

// Mảng đất mòn trên nền đá cuội quảng trường và rêu bám sát chân tường nhà/thềm
uniform float dirt_patch_strength : hint_range(0.0, 1.0) = 0.68;
uniform float wall_moss_reach : hint_range(0.2, 2.0) = 1.05;
uniform float wall_moss_strength : hint_range(0.0, 1.0) = 0.78;
uniform vec3 moss_color : source_color = vec3(0.26, 0.38, 0.15);

// Bản đồ khoảng cách sinh từ levels/market.txt và vị trí các ngôi nhà
uniform sampler2D cobble_dist_tex : filter_linear, repeat_disable;
uniform sampler2D path_dist_tex : filter_linear, repeat_disable;
uniform sampler2D wall_dist_tex : filter_linear, repeat_disable;
uniform vec4 terrain_bounds = vec4(-15.0, -15.0, 30.0, 30.0);
uniform float dist_max = 4.0;

uniform float cobble_width : hint_range(0.2, 1.5) = 0.58;
uniform float cobble_edge_noise : hint_range(0.0, 0.4) = 0.14;
uniform float cobble_softness : hint_range(0.02, 0.4) = 0.10;

uniform float path_width : hint_range(0.2, 1.5) = 0.62;
uniform float path_edge_noise : hint_range(0.0, 0.5) = 0.22;
uniform float path_softness : hint_range(0.05, 0.5) = 0.24;
uniform float water_level = -2.0;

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

vec3 sample_grass_varied(vec2 uv, vec2 pix_xz) {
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

	// Mẫu cỏ, đá cuội, đường đất (mặt ngang) và tường đá giữ thềm (mặt đứng)
	vec3 grass_col = sample_grass_varied(world_pos.xz * uv_scale, pix_xz);
	vec3 cobble_col = texture(cobble_tex, world_pos.xz * uv_scale).rgb;
	vec3 path_col = texture(path_tex, world_pos.xz * uv_scale).rgb;

	vec2 wall_uv = (n.x >= n.z) ? vec2(world_pos.z, -world_pos.y) : vec2(world_pos.x, -world_pos.y);
	vec3 wall_col = texture(wall_tex, wall_uv * uv_scale).rgb;

	// Biến thiên màu diện rộng cho thảm cỏ
	float n1 = fbm(world_pos.xz * grass_variation_scale);
	float n2 = fbm(world_pos.xz * grass_variation_scale * 0.45 + vec2(17.3, 9.1));
	vec3 tint_shift = mix(vec3(0.93, 1.03, 0.96), vec3(1.04, 1.01, 0.92), n1);
	float val_shift = 1.0 + (n2 - 0.5) * 2.0 * grass_variation_strength;
	grass_col *= mix(vec3(1.0), tint_shift, clamp(grass_variation_strength * 4.0, 0.0, 1.0)) * val_shift;

	// Biến thiên màu mảng lớn cho đá cuội (đan xen vùng đá cát ấm, đá xám dịu và độ sáng tối tự nhiên)
	float c_hue = fbm(pix_xz * cobble_variation_scale + vec2(3.7, 11.2));
	float c_val = fbm(pix_xz * cobble_variation_scale * 1.9 + vec2(19.4, 6.8));
	vec3 cobble_tint = mix(vec3(0.91, 0.94, 0.98), vec3(1.09, 1.02, 0.91), c_hue);
	float cobble_luma = 1.0 + (c_val - 0.5) * 2.0 * cobble_variation_strength;
	cobble_col *= cobble_tint * cobble_luma;

	// Đọc khoảng cách đá cuội, đường đất và tường nhà/tường thềm
	vec2 rel_uv = (pix_xz - terrain_bounds.xy) / terrain_bounds.zw;
	vec2 map_uv = clamp(rel_uv, vec2(0.0), vec2(1.0));
	vec2 half_ext = terrain_bounds.zw * 0.5;
	vec2 map_center = terrain_bounds.xy + half_ext;
	vec2 over = max(abs(pix_xz - map_center) - half_ext, vec2(0.0));
	float out_dist = length(over);

	float fade_noise = (0.75 + 0.55 * fbm(pix_xz * 0.35 + vec2(4.3, 9.1)));
	float raw_path_d = texture(path_dist_tex, map_uv).r * dist_max + out_dist * 0.10 * fade_noise;
	float raw_cobble_d = texture(cobble_dist_tex, map_uv).r * dist_max + out_dist * 0.10 * fade_noise;
	float wall_d = texture(wall_dist_tex, map_uv).r * dist_max + out_dist;

	float p_wobble = (fbm(pix_xz * 1.5 + vec2(3.1, 7.4)) - 0.5) * 2.0 * path_edge_noise;
	float p_tuft = (value_noise(pix_xz * 7.5 + vec2(9.2, 2.8)) - 0.5) * 0.20;
	float path_mask = smoothstep(path_width + path_softness, path_width - path_softness, raw_path_d + p_wobble + p_tuft);

	float c_wobble = (fbm(pix_xz * 1.8 + vec2(12.4, 4.9)) - 0.5) * 2.0 * cobble_edge_noise;
	float c_chip = (value_noise(pix_xz * 8.0 + vec2(2.7, 15.1)) - 0.5) * 0.14;
	float cobble_mask = smoothstep(cobble_width + cobble_softness, cobble_width - cobble_softness, raw_cobble_d + c_wobble + c_chip);

	// Kênh màu đỉnh:
	// R = AO | (G=1, B=0) = ép cỏ | (G=0, B=1) = ép đá cuội (mặt bậc thang) | (G=1, B=1) = mép đá sáng (mũi bậc thang & gờ thềm)
	float ao = clamp(v_color.r, 0.35, 1.0);
	float g_flag = step(0.5, v_color.g);
	float b_flag = step(0.5, v_color.b);
	float is_step_edge = g_flag * b_flag;
	float force_grass = g_flag * (1.0 - b_flag);
	float force_cobble = b_flag * (1.0 - g_flag);

	// Một vài mảng đất mòn rải tự nhiên trên quảng trường đá cuội (tránh che cầu thang)
	float worn_n = fbm(pix_xz * 0.17 + vec2(21.4, 7.3));
	float worn_detail = value_noise(pix_xz * 3.4 + vec2(4.1, 13.7));
	float worn_mask = smoothstep(0.61, 0.72, worn_n + (worn_detail - 0.5) * 0.14) * dirt_patch_strength * (1.0 - force_cobble) * (1.0 - is_step_edge);
	// Không để đất mòn cắt qua giữa khoảng hẹp ngay bậc thang
	cobble_col = mix(cobble_col, path_col * vec3(1.06, 1.02, 0.96), clamp(worn_mask, 0.0, 0.78));

	// Rêu xanh olive và độ ẩm chân tường bám quanh tường nhà & tường giữ bậc thềm
	float moss_n = fbm(pix_xz * 1.35 + vec2(6.5, 15.2));
	float moss_det = value_noise(pix_xz * 6.5 + vec2(1.9, 9.4));
	float wall_prox = 1.0 - smoothstep(0.12, wall_moss_reach, wall_d + (moss_n - 0.5) * 0.55);
	float wall_moss_mask = wall_prox * step(0.42, moss_n * 0.65 + moss_det * 0.35) * wall_moss_strength * (1.0 - is_step_edge);
	vec3 varied_moss = moss_color * (0.84 + 0.32 * moss_det);
	// Tối tiếp xúc nhẹ sát chân tường nhà/tường thềm
	float wall_contact_ao = mix(1.0, 0.84, (1.0 - smoothstep(0.0, 0.45, wall_d)) * (1.0 - is_step_edge));

	float top_mask = smoothstep(0.58, 0.75, world_normal.y);
	if (top_mask < 0.5) {
		if (world_pos.y >= -0.05 && world_pos.y < 0.45) {
			float base_f = clamp(1.0 - max(world_pos.y, 0.0) / 0.45, 0.0, 1.0);
			wall_col *= mix(1.0, 0.76, base_f * base_f);
		} else if (world_pos.y < -0.05) {
			// Tường kè đá ven sông: tối ẩm và bám rêu xanh sẫm gần mực nước
			float above_w = max(world_pos.y - water_level, 0.0);
			float wet_f = 1.0 - smoothstep(0.0, 0.72, above_w + (moss_n - 0.5) * 0.28);
			wall_col *= mix(1.0, 0.56, wet_f);
			float bank_moss = (1.0 - smoothstep(0.05, 0.88, above_w)) * step(0.46, moss_n * 0.65 + moss_det * 0.35);
			wall_col = mix(wall_col, moss_color * 0.72, bank_moss * 0.62);
		}
	}

	vec3 top_col = mix(grass_col, path_col, path_mask * (1.0 - force_grass));
	top_col = mix(top_col, cobble_col, max(cobble_mask * (1.0 - force_grass), force_cobble));
	top_col = mix(top_col, varied_moss, clamp(wall_moss_mask, 0.0, 0.78)) * wall_contact_ao;

	// Mũi bậc thang & viền gờ đá sáng hơn rõ rệt để từng bậc thang tách bạch cả trong bóng râm
	vec3 step_edge_col = mix(wall_col, cobble_col, 0.45) * vec3(1.30, 1.26, 1.18);
	vec3 final_col = mix(wall_col, top_col, max(top_mask, max(force_grass, force_cobble)));
	final_col = mix(final_col, step_edge_col, is_step_edge);

	ALBEDO = final_col * base_color.rgb * ao;
	ROUGHNESS = roughness_value;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
