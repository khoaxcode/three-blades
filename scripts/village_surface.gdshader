shader_type spatial;

// Shader kiến trúc pixel art: lọc nearest không mờ mipmap, nhám hoàn toàn (matte), triplanar đúng 32 px/m
// và làm tối + bám rêu/đất tự nhiên sát chân tường tiếp đất
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// 64 px / 2.0 m = 32 px/m đồng nhất với địa hình và nhân vật
uniform float tile_size : hint_range(0.5, 8.0) = 2.0;

// 0 = object-space triplanar (prop xoay như xe gỗ, thùng, hàng rào)
// 1 = roof-slope projection (mái ngói dốc không bị kéo giãn hay nhòe triplanar)
// 2 = world-space triplanar (tường đá, vữa, dầm gỗ nối liền mạch qua nhiều module)
uniform int mapping_mode : hint_range(0, 2) = 2;

// Hiệu ứng bám đất/rêu và tối chân tường nơi tiếp giáp mặt đất
uniform float base_height : hint_range(0.1, 1.5) = 0.78;
uniform float base_darken : hint_range(0.0, 0.75) = 0.44;
uniform float base_moss_strength : hint_range(0.0, 1.0) = 0.72;
uniform float base_dirt_strength : hint_range(0.0, 1.0) = 0.62;
uniform vec3 moss_color : source_color = vec3(0.24, 0.35, 0.13);
uniform vec3 dirt_color : source_color = vec3(0.23, 0.18, 0.13);

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 local_scaled_pos;
varying vec3 local_normal;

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
	float amp = 0.5;
	for (int i = 0; i < 3; i++) {
		v += amp * value_noise(p);
		p *= 2.05;
		amp *= 0.5;
	}
	return v;
}

vec3 sample_sharp_triplanar(vec3 pos, vec3 n_abs, float uv_scale) {
	// Chọn trục trội sắc nét để không bị nhòe chồng lớp kiểu pixel art
	vec2 uv;
	if (n_abs.y >= n_abs.x && n_abs.y >= n_abs.z) {
		uv = vec2(pos.x, pos.z) * uv_scale;
	} else if (n_abs.x >= n_abs.z) {
		uv = vec2(pos.z, -pos.y) * uv_scale;
	} else {
		uv = vec2(pos.x, -pos.y) * uv_scale;
	}
	return texture(albedo_tex, uv).rgb;
}

vec3 sample_roof_slope(vec3 pos, vec3 n_world, float uv_scale) {
	vec3 n_abs = abs(n_world);
	// Chiếu trực tiếp lên mặt phẳng dốc mái để viên ngói chạy thẳng xuống mái đúng 32 px/m
	vec2 horiz = vec2(n_world.x, n_world.z);
	float h_len = length(horiz);
	if (h_len > 0.2 && n_world.y > 0.2) {
		vec3 t_u = normalize(vec3(n_world.z, 0.0, -n_world.x));
		vec3 t_v = normalize(cross(t_u, n_world));
		if (t_v.y > 0.0) {
			t_v = -t_v;
		}
		vec2 uv = vec2(dot(pos, t_u), dot(pos, t_v)) * uv_scale;
		return texture(albedo_tex, uv).rgb;
	}
	return sample_sharp_triplanar(pos, n_abs, uv_scale);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 obj_scale = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	local_scaled_pos = VERTEX * obj_scale;
	local_normal = normalize(NORMAL);
}

void fragment() {
	float uv_scale = 1.0 / tile_size;
	vec3 col;
	if (mapping_mode == 1) {
		col = sample_roof_slope(world_pos, normalize(world_normal), uv_scale);
	} else if (mapping_mode == 0) {
		col = sample_sharp_triplanar(local_scaled_pos, abs(normalize(local_normal)), uv_scale);
	} else {
		col = sample_sharp_triplanar(world_pos, abs(normalize(world_normal)), uv_scale);
	}

	col *= tint.rgb;

	// Làm tối chân tường + phủ rêu xanh olive & đất ẩm sát mặt đất (khóa theo lưới pixel 32 px/m)
	if (world_pos.y < base_height + 0.35 && (base_darken > 0.001 || base_moss_strength > 0.001 || base_dirt_strength > 0.001)) {
		vec3 pix = floor(world_pos * 32.0) / 32.0;
		float h_coord = pix.x + pix.z;
		float n_coarse = fbm(vec2(h_coord * 1.45, pix.y * 1.8) + vec2(4.2, 1.7));
		float n_detail = value_noise(vec2(h_coord * 5.8, pix.y * 5.8) + vec2(11.3, 6.1));

		// Tối dần xuống sát mặt đất (AO tiếp xúc nền)
		float h_norm = clamp(pix.y / max(base_height, 0.05), 0.0, 1.0);
		float ao_h = clamp(1.0 - (pix.y + (n_coarse - 0.5) * 0.22) / max(base_height * 0.85, 0.05), 0.0, 1.0);
		col *= mix(1.0, 1.0 - base_darken, ao_h * ao_h);

		// Vệt đất bùn đậm bám sát đáy tường (0..0.32 m)
		float dirt_limit = base_height * 0.40 + (n_coarse - 0.45) * 0.22 + (n_detail - 0.5) * 0.08;
		float dirt_mask = step(pix.y, dirt_limit) * base_dirt_strength * (0.65 + 0.35 * (1.0 - h_norm));
		col = mix(col, dirt_color * (0.88 + 0.24 * n_detail), clamp(dirt_mask, 0.0, 0.85));

		// Mảng rêu xanh olive ăn nhập mặt cỏ bò loang lổ ở chân tường đá
		float moss_reach = base_height * (0.55 + 0.55 * n_coarse) + (n_detail - 0.5) * 0.14;
		float moss_patch = step(0.47, n_coarse * 0.65 + n_detail * 0.35) * step(pix.y, moss_reach);
		float moss_mask = moss_patch * base_moss_strength * (1.0 - smoothstep(base_height * 0.4, base_height * 1.15, pix.y));
		vec3 varied_moss = moss_color * (0.82 + 0.36 * n_detail);
		col = mix(col, varied_moss, clamp(moss_mask, 0.0, 0.82));
	}

	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
