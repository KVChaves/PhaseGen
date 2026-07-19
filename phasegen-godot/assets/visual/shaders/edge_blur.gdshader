shader_type canvas_item;

// Distance in texels to sample for edge detection and blurring.
uniform float blur_radius : hint_range(0.0, 4.0)  = 0.8;
uniform float brightness  : hint_range(-1.0, 1.0) = -0.15;
uniform float contrast    : hint_range(0.0,  2.0) = 1.05;

void fragment() {
	vec2 ps = TEXTURE_PIXEL_SIZE * blur_radius;
	vec4 c  = texture(TEXTURE, UV);

	// 4-tap cross sample
	vec4 n = texture(TEXTURE, UV + vec2( 0.0,  -ps.y));
	vec4 s = texture(TEXTURE, UV + vec2( 0.0,   ps.y));
	vec4 w = texture(TEXTURE, UV + vec2(-ps.x,   0.0));
	vec4 e = texture(TEXTURE, UV + vec2( ps.x,   0.0));

	// Minimum alpha in the neighbourhood — approaches 0 at the sprite boundary.
	float min_a = min(min(n.a, s.a), min(w.a, e.a));

	// Edge weight: 1.0 right at the transparent border, 0.0 in the solid interior.
	float edge = 1.0 - min_a;

	// Weighted cross blur (centre counted twice to keep colour accurate).
	vec4 blurred = (c * 2.0 + n + s + w + e) / 6.0;

	// Blend: 50% max strength so the effect stays subtle.
	vec4 result = mix(c, blurred, edge * 0.5);
	result.rgb += brightness;
	result.rgb  = clamp((result.rgb - 0.5) * contrast + 0.5, 0.0, 1.0);
	COLOR = result;
}
