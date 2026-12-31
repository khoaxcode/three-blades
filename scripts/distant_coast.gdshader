shader_type spatial;
render_mode cull_back, diffuse_burley, specular_disabled;

// Distant coast: triplanar rock/grass texture + pixel-stepped surf line at the waterline.
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tex_scale = 0.38;
uniform float contrast = 1.25;
uniform float sea_y = -1.6;
uniform float foam_height = 0.85;
uniform float foam_strength = 1.0;
uniform vec4 foam_color : source_color = vec4(0.92, 0.95, 0.93, 1.0);
uniform vec4 haze_color : source_color = vec4(0.70, 0.74, 0.66, 1.0);
uniform float haze_start = 70.0;
uniform float haze_end = 220.0;
uniform float haze_amount = 0.45;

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

	// Pixel-stepped surf line
	vec2 q = floor(wpos.xz * 1.6) / 1.6;
	float t = floor(TIME * 3.0) / 3.0;
	float wob = vn(q * 0.9 + vec2(t * 0.5, -t * 0.3)) * 0.45;
	float h = wpos.y - sea_y;
	float band = 1.0 - smoothstep(foam_height * 0.35, foam_height + wob, h);
	float lace = step(0.38, vn(q * 2.3 + vec2(-t * 0.8, t * 0.4)));
	float foam = clamp(band * (0.55 + 0.45 * lace), 0.0, 1.0) * foam_strength;
	c = mix(c, foam_color.rgb, foam);

	// Aerial haze toward the horizon
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float hz = smoothstep(haze_start, haze_end, dist) * haze_amount;
	c = mix(c, haze_color.rgb, hz);

	ALBEDO = c;
	EMISSION = c * 0.32;
	ROUGHNESS = 0.95;
}



