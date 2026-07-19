shader_type canvas_item;

// Edge effect — brightness/contrast/wet-edge applied to intermediary layer only.
// All uniforms default to neutral so other users of this shader are unaffected.
uniform float brightness       : hint_range(-1.0, 1.0) = 0.0;
uniform float contrast         : hint_range(0.0,  2.0) = 1.0;
uniform float edge_width       : hint_range(0.0,  0.3) = 0.08;
uniform float edge_strength    : hint_range(0.0,  2.0) = 0.0;
uniform float saturation_boost : hint_range(0.0,  1.0) = 0.0;

void fragment() {
	vec4 color  = texture(TEXTURE, UV);
	color.rgb  *= color.a;  // premultiply correction

	// Brightness
	color.rgb  += brightness;

	// Contrast (pivoted at 0.5)
	color.rgb   = (color.rgb - 0.5) * contrast + 0.5;
	color.rgb   = clamp(color.rgb, 0.0, 1.0);

	// Wet edge
	float dist_x = min(UV.x, 1.0 - UV.x) / edge_width;
	float dist_y = min(UV.y, 1.0 - UV.y) / edge_width;
	float edge   = 1.0 - clamp(min(dist_x, dist_y), 0.0, 1.0);
	color.rgb   *= 1.0 - (edge * edge_strength * color.a);
	float lum    = dot(color.rgb, vec3(0.299, 0.587, 0.114));
	color.rgb    = mix(vec3(lum), color.rgb, 1.0 + edge * saturation_boost);

	COLOR = color;
}
