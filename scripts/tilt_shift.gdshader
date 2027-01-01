shader_type canvas_item;

// Screen-space HD-2D Tilt-Shift DOF + Warm Vignette + Subtle Sun-Veil God Ray Bloom
// - Razor-sharp zero-blur band across midground (knight, camp, path, Titan head)
// - Smooth photographic Vogel-disc bokeh blur on foreground (bottom) and far distance (top)
// - Soft warm-sepia edge vignette matching docs/concepts/titan.png

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

// Tilt-shift focus band (screen UV.y: 0 = top, 1 = bottom)
uniform float focus_center_y : hint_range(0.2, 0.85) = 0.55;
uniform float focus_band_half : hint_range(0.05, 0.35) = 0.19;
uniform float far_blur_strength : hint_range(0.0, 2.0) = 0.18;
uniform float near_blur_strength : hint_range(0.0, 2.0) = 1.05;
uniform float max_blur_px : hint_range(0.0, 16.0) = 3.8;
uniform float bokeh_highlight_boost : hint_range(0.0, 1.5) = 0.35;

// Soft diagonal upper-left sun mist veil (complements 3D volumetric fog god rays)
uniform float sun_ray_strength : hint_range(0.0, 0.45) = 0.14;
uniform vec2 sun_ray_origin = vec2(0.14, -0.04);
uniform vec4 sun_ray_color : source_color = vec4(1.0, 0.89, 0.62, 1.0);

// Warm espresso diorama edge vignette (asymmetric so top sky edge stays luminous)
uniform float vignette_intensity : hint_range(0.0, 1.0) = 0.62;
uniform float vignette_softness : hint_range(0.05, 1.0) = 0.47;
uniform float vignette_radius : hint_range(0.2, 1.2) = 0.79;
uniform vec4 vignette_tint : source_color = vec4(0.04, 0.03, 0.012, 1.0);

const float GOLDEN_ANGLE = 2.39996323;
const int TAP_COUNT = 16;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px_size = SCREEN_PIXEL_SIZE;

	// Compute tilt-shift blur weight: 0.0 inside focus band, ramping smoothly toward top & bottom
	float dy = uv.y - focus_center_y;
	float blur_t = 0.0;
	if (dy < -focus_band_half) {
		float far_span = max(focus_center_y - focus_band_half, 0.05);
		float norm_far = clamp((-dy - focus_band_half) / far_span, 0.0, 1.0);
		blur_t = pow(norm_far, 1.35) * far_blur_strength;
	} else if (dy > focus_band_half) {
		float near_span = max((1.0 - focus_center_y) - focus_band_half, 0.05);
		float norm_near = clamp((dy - focus_band_half) / near_span, 0.0, 1.0);
		blur_t = pow(norm_near, 1.30) * near_blur_strength;
	}
	blur_t = clamp(blur_t, 0.0, 1.5);

	vec3 col = texture(screen_texture, uv).rgb;

	if (blur_t > 0.008 && max_blur_px > 0.1) {
		float radius_px = blur_t * max_blur_px;
		// Gentle mip bias keeps bokeh smooth without obliterating medium shapes
		float mip_lod = clamp(log2(max(radius_px * 0.28, 1.0)), 0.0, 0.85);
		vec3 acc = col * 0.75;
		float w_sum = 0.75;

		for (int i = 0; i < TAP_COUNT; i++) {
			float fi = (float(i) + 0.5) / float(TAP_COUNT);
			float r = sqrt(fi) * radius_px;
			float ang = float(i) * GOLDEN_ANGLE;
			vec2 offset = vec2(cos(ang), sin(ang)) * r * px_size;
			vec2 tap_uv = clamp(uv + offset, vec2(0.001), vec2(0.999));
			vec3 tap = textureLod(screen_texture, tap_uv, mip_lod).rgb;
			float tap_luma = dot(tap, vec3(0.2126, 0.7152, 0.0722));
			float w = 1.0 + smoothstep(0.60, 1.05, tap_luma) * bokeh_highlight_boost;
			acc += tap * w;
			w_sum += w;
		}
		vec3 blurred = acc / w_sum;
		col = mix(col, blurred, smoothstep(0.008, 0.18, blur_t));
	}

	// Subtle diagonal sunbeam haze drifting from upper-left cloud break toward mid-island
	if (sun_ray_strength > 0.001) {
		vec2 d = uv - sun_ray_origin;
		// Aspect-corrected vector from sun origin
		vec2 da = vec2(d.x * 1.7778, d.y);
		float dist = length(da);
		float ang = atan(da.y, da.x);
		// Broad soft shafts angled down-right (from upper-left sky over left cliffs/sea)
		float shaft1 = 0.5 + 0.5 * sin(ang * 11.0 + TIME * 0.06);
		float shaft2 = 0.5 + 0.5 * sin(ang * 19.0 - TIME * 0.04 + 1.4);
		float shafts = pow(shaft1 * 0.65 + shaft2 * 0.35, 1.5);
		// Broad soft shafts restricted to upper-left quadrant (A1-B2) so D1-F1 sea stays cool slate-teal
		float left_mask = smoothstep(0.62, 0.08, uv.x);
		float radial_falloff = exp(-dist * 1.45) * smoothstep(0.56, 0.02, uv.y) * left_mask;
		float dir_cone = smoothstep(-0.25, 0.30, da.y) * smoothstep(1.35, 0.0, dist);
		float ray_amt = sun_ray_strength * radial_falloff * dir_cone * (0.50 + 0.50 * shafts);
		col = col + sun_ray_color.rgb * ray_amt * (1.0 - col * 0.44);
	}

	// Asymmetric warm espresso vignette framing diorama corners (keeps top sky luminous)
	vec2 vpos = (uv - vec2(0.5)) * vec2(1.12, 1.0);
	float vdist = length(vpos);
	float vig = smoothstep(vignette_radius - vignette_softness, vignette_radius, vdist);
	// Suppress top-edge vignette so pale blue-white sky stays luminous
	float top_mask = mix(0.14, 1.0, smoothstep(0.06, 0.34, uv.y));
	float corner_boost = mix(1.0, 1.24, smoothstep(0.55, 1.0, uv.y));
	float vig_alpha = clamp(vig * vignette_intensity * top_mask * corner_boost, 0.0, 0.85);
	col = mix(col, vignette_tint.rgb, vig_alpha);

	COLOR = vec4(col, 1.0);
}
