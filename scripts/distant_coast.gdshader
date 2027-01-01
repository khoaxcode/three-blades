shader_type spatial;
render_mode cull_back, diffuse_burley, specular_disabled;

// Distant coast: triplanar rock/grass texture with layered sedimentary strata,
// crisp organic shoreline surf line, aerial horizon haze, and optional warm left-sun mist.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tex_scale = 0.38;
uniform float contrast = 1.25;
uniform float sea_y = -1.6;
uniform float foam_height = 0.32;
uniform float foam_strength = 1.0;
uniform vec4 foam_color : source_color = vec4(0.92, 0.95, 0.93, 1.0);
uniform vec4 haze_color : source_color = vec4(0.66, 0.73, 0.68, 1.0);
uniform float haze_start = 70.0;
uniform float haze_end = 220.0;
uniform float haze_amount = 0.45;
uniform float warm_left_haze = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

float h21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = abs(wnrm);
	n = pow(n, vec3(6.0));
	n /= (n.x + n.y + n.z + 0.0001);
	vec3 p = wpos * tex_scale;
	vec3 c = texture(albedo_tex, p.zy).rgb * n.x + texture(albedo_tex, p.xz).rgb * n.y + texture(albedo_tex, p.xy).rgb * n.z;
	c = (c - 0.5) * contrast + 0.5;
	c = clamp(c, 0.0, 1.5) * tint.rgb;

	// Layered rocky coastal cliff strata and vertical fissure contrast on steep faces
	float cliff_w = 1.0 - smoothstep(0.48, 0.78, abs(wnrm.y));
	if (cliff_w > 0.01) {
		float strata = sin(wpos.y * 5.2 + vn(wpos.xz * 0.4) * 2.5) * 0.5 + 0.5;
		float strata_shade = mix(0.76, 1.14, strata);
		float crack = smoothstep(0.28, 0.68, vn(vec2(wpos.x * 1.1 + wpos.z * 0.9, wpos.y * 0.45)));
		float crack_shade = mix(0.80, 1.08, crack);
		c *= mix(1.0, strata_shade * crack_shade, cliff_w * 0.75);
	}

	// Crisp organic white surf line hugging the cove shoreline (no blocky sawtooth stripes)
	float h = wpos.y - sea_y;
	if (foam_strength > 0.001 && h < 0.75) {
		float t = floor(TIME * 3.0) / 3.0;
		float smooth_wob = (vn(wpos.xz * 0.55 + vec2(t * 0.35, -t * 0.22)) - 0.5) * 0.14;
		float spray_n = vn(floor(wpos.xz * 3.0) / 3.0 * 1.7 + vec2(-t * 0.6, t * 0.3));
		float edge_top = clamp(foam_height + smooth_wob, 0.16, 0.38);
		float band = (1.0 - smoothstep(edge_top * 0.28, edge_top, h)) * smoothstep(-0.18, 0.01, h);
		float spray = smoothstep(0.32, 0.68, spray_n);
		float foam = clamp(band * (0.58 + 0.42 * spray), 0.0, 1.0) * foam_strength;
		c = mix(c, foam_color.rgb, foam);
	}

	// Aerial haze toward the horizon
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float hz = smoothstep(haze_start, haze_end, dist) * haze_amount;
	c = mix(c, haze_color.rgb, hz);

	// Soft golden sunlit mist over upper/far-left A1 headland
	if (warm_left_haze > 0.001) {
		float height_t = smoothstep(0.5, 9.5, h);
		float left_t = smoothstep(-18.0, -56.0, wpos.x);
		float mist_t = clamp((0.40 + 0.60 * height_t) * (0.35 + 0.65 * left_t), 0.0, 1.0) * warm_left_haze;
		c = mix(c, vec3(0.84, 0.79, 0.62), mist_t);
	}

	ALBEDO = c;
	EMISSION = c * 0.08;
	ROUGHNESS = 0.95;
}
