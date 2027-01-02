shader_type sky;

// Custom coastal daylight sky for Titan's Rest (matched to docs/concepts/titan.png):
// - Seamless luminous silver-ivory horizon (extends slightly below 0° so ocean never shows a dark seam)
// - Soft painterly pale grey-blue clouds overhead with warm sunlit cloud-break glow upper center-left
// - Subtle misty distant coastal headland silhouettes at far-left and far-right horizon edges
// - Warm-neutral lower hemisphere for natural earth ambient/SSIL bounce

uniform vec3 sky_zenith_color : source_color = vec3(0.64, 0.73, 0.79);
uniform vec3 sky_horizon_color : source_color = vec3(0.86, 0.90, 0.91);
uniform vec3 sun_haze_color : source_color = vec3(1.0, 0.97, 0.90);
uniform vec3 cloud_color : source_color = vec3(0.95, 0.96, 0.97);
uniform vec3 cloud_shadow_color : source_color = vec3(0.72, 0.78, 0.82);
uniform vec3 ground_horizon_color : source_color = vec3(0.42, 0.37, 0.23);
uniform vec3 ground_bottom_color : source_color = vec3(0.14, 0.12, 0.05);

// Bright coastal sun cloud-break in the upper center-left sky
uniform vec3 sun_glow_dir = vec3(-0.22, 0.08, -0.97);
uniform float sun_glow_strength : hint_range(0.0, 2.5) = 0.75;
uniform float sun_glow_power : hint_range(2.0, 48.0) = 12.0;
uniform float sky_energy : hint_range(0.2, 2.5) = 1.02;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.48;
uniform float cloud_speed : hint_range(0.0, 0.1) = 0.008;

// Subtle distant misty coastal hills (disabled when 3D distant coast meshes are present)
uniform vec3 headland_color : source_color = vec3(0.36, 0.42, 0.32);
uniform float headland_opacity : hint_range(0.0, 1.0) = 0.0;

// Optional painted panoramic backdrop locked mathematically to horizon (elev = 0.0)
uniform bool use_backdrop_tex = false;
uniform sampler2D backdrop_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float backdrop_horizon_v : hint_range(0.05, 0.65) = 0.246;
uniform float backdrop_yaw_center = -0.05236;
uniform float backdrop_h_span = 1.24;
uniform float backdrop_sky_v_top = 0.04;
uniform float backdrop_sky_elev_max = 0.045;
uniform float backdrop_sea_v_bot = 0.96;
uniform float backdrop_sea_elev_min = -0.40;
uniform float backdrop_exposure : hint_range(0.3, 2.5) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p *= 2.04;
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float y = dir.y;
	if (use_backdrop_tex) {
		float az = atan(dir.x, -dir.z);
		float elev = asin(clamp(y, -1.0, 1.0));
		float u = clamp(0.5 + (az - backdrop_yaw_center) / backdrop_h_span, 0.002, 0.998);
		float v = backdrop_horizon_v;
		if (elev >= 0.0) {
			v = mix(backdrop_horizon_v, backdrop_sky_v_top, clamp(elev / max(backdrop_sky_elev_max, 0.005), 0.0, 1.0));
		} else {
			v = mix(backdrop_horizon_v, backdrop_sea_v_bot, clamp(elev / min(backdrop_sea_elev_min, -0.05), 0.0, 1.0));
		}
		vec3 bg_col = texture(backdrop_tex, vec2(u, v)).rgb * backdrop_exposure;
		float low_fade = smoothstep(-0.68, -0.46, elev);
		COLOR = mix(ground_bottom_color, bg_col, low_fade);
	} else {
		vec3 sdir = normalize(sun_glow_dir);
	float sdot = max(dot(dir, sdir), 0.0);

	// Base sky vertical gradient with misty bright horizon
	float horizon_t = pow(1.0 - clamp(max(y, 0.0), 0.0, 1.0), 3.4);
	vec3 sky_col = mix(sky_zenith_color, sky_horizon_color, horizon_t);

	// Soft painterly coastal cumulus clouds mapped in spherical horizon-band coordinates
	// so luminous puffs read clearly inside the narrow visible strip y in [0.001, 0.045] behind the temple
	if (y > 0.0002) {
		float az = atan(dir.x, -dir.z);
		vec2 cuv = vec2(az * 3.6 + TIME * cloud_speed, y * 36.0);
		float n = fbm(cuv) * 0.65 + fbm(cuv * 2.1 + vec2(3.7, -1.2)) * 0.35;
		float bank = smoothstep(-0.48, 0.08, az) * smoothstep(0.62, 0.18, az);
		float cov = mix(cloud_coverage * 0.58, min(cloud_coverage * 1.25, 0.88), bank);
		float cloud_mask = smoothstep(0.50 - cov * 0.30, 0.70 - cov * 0.18, n);
		cloud_mask *= smoothstep(0.0005, 0.008, y) * smoothstep(0.18, 0.035, y);
		float puff_top = smoothstep(0.38, 0.70, n) * (0.65 + 0.35 * smoothstep(0.002, 0.035, y));
		float lit = clamp(smoothstep(0.20, 0.82, sdot) * 0.34 + puff_top * 0.66, 0.0, 1.0);
		vec3 ccol = mix(cloud_shadow_color, cloud_color, lit);
		sky_col = mix(sky_col, ccol, cloud_mask * (0.72 + 0.22 * bank));
	}

	// Luminous coastal sun haze & cloud-break glow (upper center-left)
	float wide_glow = pow(sdot, 3.5) * 0.24;
	float core_glow = pow(sdot, sun_glow_power) * sun_glow_strength;
	float horizon_band = exp(-abs(y - 0.015) * 16.0);
	sky_col += sun_haze_color * (wide_glow * (0.45 + 0.55 * horizon_band) + core_glow);

	// Distant misty coastal headlands ONLY on far-left & far-right horizon edges
	if (headland_opacity > 0.01 && dir.z < -0.2 && y > -0.02 && y < 0.10) {
		float az = atan(dir.x, -dir.z);
		float left_zone = smoothstep(-0.24, -0.44, az);
		float right_zone = smoothstep(0.30, 0.50, az);
		float ridge_n = fbm(vec2(az * 7.5 + 3.1, 1.7)) * 0.024 + vnoise(vec2(az * 18.0, 4.2)) * 0.006;
		float left_h = left_zone * (0.015 + ridge_n * 1.15);
		float right_h = right_zone * (0.011 + ridge_n * 0.90);
		float hill_h = max(left_h, right_h);
		float hill_mask = smoothstep(hill_h + 0.005, hill_h - 0.004, y) * smoothstep(-0.018, -0.004, y);
		vec3 misty_hill = mix(headland_color, sky_horizon_color, 0.40 + sdot * 0.22);
		sky_col = mix(sky_col, misty_hill, hill_mask * headland_opacity);
	}

	// Keep sky horizon luminous down to -0.10 rad (well below distant sea mesh edge) so ZERO dark seam or arch appears;
	// transition smoothly to warm-neutral earth ground hemisphere below -0.10 rad for ambient/GI bounce
	float ground_t = pow(1.0 - clamp(-y, 0.0, 1.0), 2.2);
	vec3 ground_col = mix(ground_bottom_color, ground_horizon_color, ground_t);
	float blend_y = smoothstep(-0.22, -0.10, y);

		COLOR = mix(ground_col, sky_col, blend_y) * sky_energy;
	}
}
