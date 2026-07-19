shader_type canvas_item;
// Cave light occluder — simulates the absence of direct light near the ceiling
// and tunnel walls by applying a darkening gradient.
// Upper screen = cave ceiling (darkest), edges = narrow tunnel walls (slightly dark),
// centre/lower area = near the torch-lit ground (unaffected).

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;

// How dark the ceiling gets at the very top (0 = no effect, 1 = pure black).
uniform float ceiling_strength : hint_range(0.0, 0.9) = 0.5;
// What fraction of screen height the ceiling gradient occupies (0.35 = top 35%).
uniform float ceiling_height   : hint_range(0.0, 0.6) = 0.38;
// How dark the left/right edges get (tunnel wall darkening).
uniform float edge_strength    : hint_range(0.0, 0.5) = 0.18;

void fragment() {
	vec4 base = texture(screen_texture, SCREEN_UV);

	// Ceiling gradient — power curve so the darkening is concentrated near the top.
	float t       = max(0.0, 1.0 - UV.y / ceiling_height);
	float ceiling = pow(t, 1.8) * ceiling_strength;

	// Edge vignette — smooth fade on both sides, centre stays clear.
	float open  = smoothstep(0.0, 0.14, UV.x) * smoothstep(1.0, 0.86, UV.x);
	float edge  = (1.0 - open) * edge_strength;

	float darken = clamp(ceiling + edge, 0.0, 0.88);
	COLOR = vec4(base.rgb * (1.0 - darken), base.a);
}
