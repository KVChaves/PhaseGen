shader_type canvas_item;

// Same 3x3 Gaussian as blur.gdshader, plus premultiplied-alpha correction
// applied to the blurred result to eliminate white-fringe artifacts.
uniform float blur_radius : hint_range(0.0, 4.0) = 1.0;

// Edge effect — brightness/contrast/wet-edge applied to mid layer only.
// All uniforms default to neutral so far layer is unaffected.
uniform float brightness       : hint_range(-1.0, 1.0) = 0.0;
uniform float contrast         : hint_range(0.0,  2.0) = 1.0;
uniform float edge_width       : hint_range(0.0,  0.3) = 0.08;
uniform float edge_strength    : hint_range(0.0,  2.0) = 0.0;
uniform float saturation_boost : hint_range(0.0,  1.0) = 0.0;

void fragment() {
	vec2 texel = blur_radius / vec2(textureSize(TEXTURE, 0));

	vec4 sum  = texture(TEXTURE, UV)                            * 0.25;
	sum      += texture(TEXTURE, UV + vec2(-texel.x,  0.0))     * 0.125;
	sum      += texture(TEXTURE, UV + vec2( texel.x,  0.0))     * 0.125;
	sum      += texture(TEXTURE, UV + vec2( 0.0,     -texel.y)) * 0.125;
	sum      += texture(TEXTURE, UV + vec2( 0.0,      texel.y)) * 0.125;
	sum      += texture(TEXTURE, UV + vec2(-texel.x, -texel.y)) * 0.0625;
	sum      += texture(TEXTURE, UV + vec2( texel.x, -texel.y)) * 0.0625;
	sum      += texture(TEXTURE, UV + vec2(-texel.x,  texel.y)) * 0.0625;
	sum      += texture(TEXTURE, UV + vec2( texel.x,  texel.y)) * 0.0625;

	sum.rgb *= sum.a;  // premultiply correction

	// Brightness
	sum.rgb += brightness;

	// Contrast (pivoted at 0.5)
	sum.rgb  = (sum.rgb - 0.5) * contrast + 0.5;
	sum.rgb  = clamp(sum.rgb, 0.0, 1.0);

	// Wet edge
	float dist_x = min(UV.x, 1.0 - UV.x) / edge_width;
	float dist_y = min(UV.y, 1.0 - UV.y) / edge_width;
	float edge   = 1.0 - clamp(min(dist_x, dist_y), 0.0, 1.0);
	sum.rgb     *= 1.0 - (edge * edge_strength * sum.a);
	float lum    = dot(sum.rgb, vec3(0.299, 0.587, 0.114));
	sum.rgb      = mix(vec3(lum), sum.rgb, 1.0 + edge * saturation_boost);

	COLOR = sum;
}
