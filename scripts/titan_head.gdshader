shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// Normal-mapped pixel-AA shader for the fallen Titan head landmark:
// - Pixel-box anti-aliasing preserves crisp pixel-art texels without shimmer
// - Tangent-space normal map lets the upper-left sun sculpt brow, nose, cheek & jaw crevices
// - Billboard modes: 0 = grounded 3D quad, 1 = Y-axis billboard (matches Sprite3D billboard=1), 2 = full billboard
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_disable;
uniform vec4 tint : source_color = vec4(1.06, 1.04, 0.96, 1.0);
uniform float normal_depth : hint_range(0.0, 3.0) = 1.35;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.90;
uniform float specular_value : hint_range(0.0, 1.0) = 0.22;
uniform float ambient_fill : hint_range(0.0, 0.5) = 0.0;
uniform float alpha_scissor : hint_range(0.1, 0.9) = 0.5;
uniform int billboard_mode : hint_range(0, 2) = 1;

void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	if (billboard_mode == 1) {
		// Y-axis billboard matching Godot's BILLBOARD_FIXED_Y
		vec3 up = normalize(vec3(0.0, 1.0, 0.0));
		vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
		vec3 forward = normalize(cross(right, up));
		mat4 bb = mat4(
			vec4(right * sx, 0.0),
			vec4(up * sy, 0.0),
			vec4(forward * sz, 0.0),
			MODEL_MATRIX[3]
		);
		MODELVIEW_MATRIX = VIEW_MATRIX * bb;
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	} else if (billboard_mode == 2) {
		// Full camera-facing billboard
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			vec4(INV_VIEW_MATRIX[0].xyz * sx, 0.0),
			vec4(INV_VIEW_MATRIX[1].xyz * sy, 0.0),
			vec4(INV_VIEW_MATRIX[2].xyz * sz, 0.0),
			MODEL_MATRIX[3]
		);
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	}
}

void fragment() {
	vec2 tex_size = vec2(textureSize(albedo_tex, 0));
	vec2 texel = UV * tex_size;
	vec2 fw = max(fwidth(texel), vec2(0.0001));
	vec2 seam = floor(texel + 0.5);
	vec2 crisp = seam + clamp((texel - seam) / fw, -0.5, 0.5);
	vec2 mip_fade = 1.0 - smoothstep(vec2(0.75), vec2(1.75), fw);
	vec2 sample_uv = clamp(mix(texel, crisp, mip_fade * 0.85) / tex_size, vec2(0.0), vec2(1.0));

	vec4 tex = texture(albedo_tex, sample_uv);
	float raw_alpha = textureLod(albedo_tex, (floor(texel) + 0.5) / tex_size, 0.0).a;
	vec3 n_map = texture(normal_tex, sample_uv).rgb;

	vec3 albedo = tex.rgb * tint.rgb;
	ALBEDO = albedo;
	EMISSION = albedo * ambient_fill;
	NORMAL_MAP = n_map;
	NORMAL_MAP_DEPTH = normal_depth;
	ALPHA = raw_alpha;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
}
