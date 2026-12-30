shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, ambient_light_disabled;

// Shader sprite nhân vật (hiệp sĩ & dân làng):
// - Bỏ ambient xanh của môi trường để màu tóc/da/trang phục giữ tự nhiên cả trong bóng râm
// - Vẫn nhận ánh nắng, bóng đổ và ánh đèn ấm quanh chợ (lò rèn, đèn lồng)
// - Billboard toàn phần giống Sprite3D (billboard = 1) và cắt alpha sắc nét nearest
uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float ambient_strength : hint_range(0.0, 1.5) = 0.36;
uniform float direct_light_scale : hint_range(0.0, 2.0) = 0.72;
uniform float light_color_influence : hint_range(0.0, 1.0) = 0.45;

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
	vec4 tex = texture(albedo_tex, UV);
	vec3 col = tex.rgb * tint.rgb;
	ALBEDO = col;
	EMISSION = col * ambient_strength;
	ALPHA = tex.a;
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
	// Giới hạn nhẹ tổng ánh sáng trực tiếp để nhân vật đứng gần lò rèn/đèn lồng không bị cháy sáng trắng
	DIFFUSE_LIGHT = min(DIFFUSE_LIGHT + contrib, vec3(0.95));
}
