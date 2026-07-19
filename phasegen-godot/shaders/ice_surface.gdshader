shader_type canvas_item;

// Screen-space reflection so the sky/environment is visibly mirrored in the ice
uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_linear_mipmap;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.45;

// Blue-white ice tint blended over the base texture
uniform vec4  ice_color       : source_color           = vec4(0.68, 0.85, 1.0, 1.0);
uniform float ice_tint        : hint_range(0.0, 1.0)   = 0.30;

// Top-surface specular streak (horizontal band at the very top of the texture)
uniform float specular_power  : hint_range(1.0, 32.0)  = 8.0;
uniform float specular_bright : hint_range(0.0, 3.0)   = 1.4;

// Thin horizontal line reflections.
// Each of the N events independently cycles: long invisible gap → brief visible line → gap again.
uniform float glint_period    : hint_range(2.0, 30.0)  = 9.0;   // seconds per full cycle (gap + visible)
uniform float glint_duty      : hint_range(0.01, 0.25) = 0.055; // visible fraction of period (~0.5 s on, ~8.5 s off)
uniform float glint_seg_w     : hint_range(0.01, 0.3)  = 0.05;  // horizontal width in UV (~100 px on a 2000 px texture)
uniform float glint_thickness : hint_range(0.002, 0.05) = 0.012; // vertical thickness in UV (very thin line)
uniform float glint_bright    : hint_range(0.0, 4.0)   = 2.8;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	if (base.a < 0.01) discard;

	// --- Screen-space reflection ---
	// Strength rises toward the top of the texture (y=0 in UV) where the surface
	// is nearly horizontal and most reflective.
	float ref_factor = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.5) * reflection_strength;
	// Sample slightly above the current screen position to fake a mirror
	vec2 ref_uv      = vec2(SCREEN_UV.x, SCREEN_UV.y - ref_factor * 0.18);
	vec4 reflected   = texture(SCREEN_TEXTURE, ref_uv);
	vec3 col         = mix(base.rgb, reflected.rgb, ref_factor * 0.7);

	// --- Ice tint ---
	col = mix(col, ice_color.rgb, ice_tint);

	// --- Top-edge specular streak ---
	// Concentrated bright line along the very top of the near layer.
	float edge       = clamp(1.0 - UV.y * 4.0, 0.0, 1.0);
	float spec       = pow(edge, specular_power) * specular_bright;
	col             += vec3(spec * 0.8);

	// --- Thin horizontal line reflections ---
	// Four independent events cycle on their own staggered timers.
	// During the short on-window each event shows a thin horizontal line
	// at a randomised (X, Y) position; outside that window nothing is drawn.
	float glint = 0.0;
	for (float i = 0.0; i < 4.0; i += 1.0) {
		float ih    = hash(vec2(i, 37.1));                      // per-event phase offset
		float t     = fract(TIME / glint_period + ih);          // 0→1 within the cycle
		if (t >= glint_duty) continue;                          // still in the gap — skip

		// Pick a fresh random position each appearance cycle
		float cycle = floor(TIME / glint_period + ih);
		float seg_x = hash(vec2(i + cycle * 0.317, 55.1)) * (1.0 - glint_seg_w);
		float seg_y = hash(vec2(i + cycle * 0.317, 83.7));

		float in_x  = step(seg_x, UV.x) * step(UV.x, seg_x + glint_seg_w);
		float in_y  = 1.0 - step(glint_thickness * 0.5, abs(UV.y - seg_y));
		glint       = max(glint, in_x * in_y * glint_bright);
	}
	col += vec3(glint);

	COLOR = vec4(clamp(col, 0.0, 1.0), base.a);
}
