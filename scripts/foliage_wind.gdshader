shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Texture pixel art dùng filter nearest
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.12, 1.12, 1.12, 1.0);
uniform bool random_flip = false;

// Thông số gió: ngọn đung đưa, gốc cố định, pha ngẫu nhiên và từng đợt gió nhẹ
uniform float sway_strength : hint_range(0.0, 0.5) = 0.09;
uniform float wind_speed : hint_range(0.1, 6.0) = 1.8;
uniform float gust_strength : hint_range(0.0, 1.0) = 0.55;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;

void vertex() {
	// Gốc ở đáy (UV.y = 1) đứng yên, ngọn ở đỉnh (UV.y = 0) lắc mạnh nhất
	float top_weight = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.6);

	// Pha ngẫu nhiên ổn định theo vị trí từng cá thể (hoạt động cho cả MultiMesh)
	vec3 inst_pos = MODEL_MATRIX[3].xyz;
	float h = fract(sin(dot(inst_pos.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float phase = h * 6.28318;

	// Lật ngang UV thay vì dùng scale âm (tránh lật mặt sau và đảo pháp tuyến)
	if (random_flip && h > 0.5) {
		UV.x = 1.0 - UV.x;
	}

	// Đợt gió lùa nhẹ theo không gian
	float gust = 0.5 + 0.5 * sin(TIME * 0.55 + inst_pos.x * 0.28 + inst_pos.z * 0.19);
	gust = gust * gust;

	float sway = sin(TIME * wind_speed + phase) * 0.65 + sin(TIME * wind_speed * 2.1 + phase * 1.7) * 0.25;
	float disp = (sway + gust * gust_strength) * sway_strength * top_weight;
	VERTEX.x += disp;
	VERTEX.z += disp * 0.25;
}

void fragment() {
	// Gán pháp tuyến cố định theo không gian thế giới ngay trong fragment
	// để mọi cây/cỏ luôn nhận sáng đồng đều bất kể góc xoay hay lật mặt
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 0.55, 0.835, 0.0)).xyz);

	vec4 tex = texture(albedo_tex, UV);
	ALBEDO = tex.rgb * tint.rgb;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness_value;
}
