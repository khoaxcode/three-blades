shader_type spatial;
render_mode cull_disabled;

// Shader vải mái sạp chợ và dây cờ hội: rung phấp phới giật từng nấc pixel (32 px/m, nearest, matte)
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform bool use_vertex_color = false;
uniform vec2 uv_scale = vec2(1.0, 1.0);

// Chuyển động gió bước nấc pixel-art (6 FPS, khóa biên độ theo bước 1/32 m)
uniform float anim_fps : hint_range(2.0, 16.0) = 6.0;
uniform float wind_speed : hint_range(0.5, 8.0) = 3.2;
uniform float wave_freq : hint_range(0.5, 8.0) = 2.6;
uniform float flutter_pixels : hint_range(0.0, 4.0) = 2.0;
uniform float phase_offset = 0.0;

varying vec4 v_col;
varying vec3 v_world_pos;

void vertex() {
	v_col = COLOR;
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Kênh R (mặc định nếu dùng texture) hoặc kênh A (khi dùng màu đỉnh cho cờ) điều khiển biên độ rung
	float weight = use_vertex_color ? COLOR.a : COLOR.r;
	float t = floor(TIME * anim_fps) / anim_fps;
	float wave = sin(t * wind_speed + (wpos.x + wpos.z) * wave_freq + phase_offset);
	float gust = cos(t * wind_speed * 0.63 + wpos.x * 1.4 - wpos.z * 1.1 + phase_offset);
	float disp = (wave * 0.72 + gust * 0.28) * weight * (flutter_pixels / 32.0);
	// Khóa biên độ dịch chuyển theo đúng lưới 1/32 m để chuyển động có nấc pixel rõ ràng
	float snapped = round(disp * 32.0) / 32.0;
	VERTEX.y += snapped * 0.75;
	VERTEX.z += snapped * 0.65;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 col;
	if (use_vertex_color) {
		// Vân vải pixel nhẹ cho cờ tam giác
		vec2 p = floor(v_world_pos.xz * 32.0 + vec2(0.0, floor(v_world_pos.y * 32.0)));
		float weave = mod(p.x + p.y, 2.0) * 0.06 - 0.03;
		col = v_col.rgb * tint.rgb * (1.0 + weave);
	} else {
		col = texture(albedo_tex, UV * uv_scale).rgb * tint.rgb;
	}
	ALBEDO = col;
	ROUGHNESS = 0.96;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
