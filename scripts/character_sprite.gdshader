shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, ambient_light_disabled;

// Shader sprite nhân vật (hiệp sĩ & dân làng):
// - Giữ màu tóc/da/giáp tự nhiên bất kể màu ambient hay 3D LUT của cảnh
// - Hỗ trợ viền nắng ấm (warm rim light) bám mép silhouette hướng về mặt trời
// - Lọc pixel-box chống nhấp nháy (anti-shimmer) khi camera di chuyển mà vẫn giữ nét pixel art
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float ambient_strength : hint_range(0.0, 1.5) = 0.36;
uniform float direct_light_scale : hint_range(0.0, 2.0) = 0.72;
uniform float light_color_influence : hint_range(0.0, 1.0) = 0.45;

// Viền sáng ấm (warm rim light) cho hiệp sĩ — mặc định 0.0 để không đổi NPC khu chợ
uniform float rim_strength : hint_range(0.0, 2.0) = 0.0;
uniform vec4 rim_color : source_color = vec4(1.0, 0.87, 0.58, 1.0);
uniform vec2 rim_dir_uv = vec2(-1.0, -0.45);
uniform float rim_pixel_width : hint_range(0.5, 2.5) = 1.25;

// Bù trung hòa sắc vàng nhẹ để tóc bạc và giáp thép giữ màu tự nhiên qua 3D LUT ấm
uniform float neutral_preserve : hint_range(0.0, 1.0) = 0.0;

varying float v_rim_mask;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 tex_size = vec2(textureSize(albedo_tex, 0));
	vec2 texel = UV * tex_size;
	vec2 fw = max(fwidth(texel), vec2(0.0001));
	vec2 seam = floor(texel + 0.5);
	vec2 crisp = seam + clamp((texel - seam) / fw, -0.5, 0.5);
	vec2 aa_uv = clamp(crisp / tex_size, vec2(0.0), vec2(1.0));

	vec4 tex_aa = texture(albedo_tex, aa_uv);
	// Dùng alpha sắc nét ở mip 0 để cắt biên sạch sẽ không bị mờ viền
	float raw_alpha = textureLod(albedo_tex, (floor(texel) + 0.5) / tex_size, 0.0).a;
	vec3 col = tex_aa.rgb * tint.rgb;

	// Bù nhẹ kênh xanh dương cho các vùng trung tính/bạc để màu nhân vật giữ tự nhiên sau 3D LUT ấm
	if (neutral_preserve > 0.001) {
		float cmax = max(max(col.r, col.g), col.b);
		float cmin = min(min(col.r, col.g), col.b);
		float sat = cmax > 0.001 ? (cmax - cmin) / cmax : 0.0;
		float neutral_w = (1.0 - smoothstep(0.08, 0.42, sat)) * neutral_preserve;
		vec3 comp = vec3(0.95, 0.98, 1.14);
		col *= mix(vec3(1.0), comp, neutral_w);
	}

	// Phát hiện mép silhouette hướng về mặt trời (trên-trái) để phủ warm rim light chuẩn pixel art
	float rim_mask = 0.0;
	if (rim_strength > 0.001 && raw_alpha > 0.5) {
		vec2 step_dir = normalize(rim_dir_uv) * (rim_pixel_width / tex_size);
		vec2 n1_uv = UV + step_dir;
		vec2 n2_uv = UV + step_dir * 0.6 + vec2(0.0, -1.0 / tex_size.y);
		float a1 = (n1_uv.x < 0.0 || n1_uv.x > 1.0 || n1_uv.y < 0.0 || n1_uv.y > 1.0) ? 0.0 : textureLod(albedo_tex, n1_uv, 0.0).a;
		float a2 = (n2_uv.x < 0.0 || n2_uv.x > 1.0 || n2_uv.y < 0.0 || n2_uv.y > 1.0) ? 0.0 : textureLod(albedo_tex, n2_uv, 0.0).a;
		float edge_sun = 1.0 - smoothstep(0.2, 0.6, a1);
		float edge_top = (1.0 - smoothstep(0.2, 0.6, a2)) * 0.55;
		// Mạnh hơn ở phần tóc/vai (nửa trên sprite) và giảm dần về chân
		float height_weight = smoothstep(0.95, 0.18, UV.y);
		rim_mask = clamp(max(edge_sun, edge_top), 0.0, 1.0) * (0.45 + 0.55 * height_weight);
	}
	v_rim_mask = rim_mask;

	ALBEDO = col;
	EMISSION = col * ambient_strength + rim_color.rgb * (rim_mask * rim_strength * 0.35);
	ALPHA = raw_alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}

void light() {
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	float luma = dot(LIGHT_COLOR, vec3(0.299, 0.587, 0.114));
	vec3 balanced_light = mix(vec3(luma), LIGHT_COLOR, light_color_influence);
	vec3 contrib = ndl * ATTENUATION * balanced_light * (direct_light_scale / PI);
	// Cộng thêm rim light trực tiếp khi nhân vật đứng trong vùng nắng (tự dịu khi vào bóng râm)
	vec3 rim_direct = rim_color.rgb * (v_rim_mask * rim_strength * 0.65 * ATTENUATION * luma / PI);
	DIFFUSE_LIGHT = min(DIFFUSE_LIGHT + contrib + rim_direct, vec3(1.15));
}
