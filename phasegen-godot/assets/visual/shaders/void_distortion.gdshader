shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float swirl_speed    : hint_range(0.0, 1.0)  = 0.18;
uniform float swirl_strength : hint_range(0.0, 0.02) = 0.007;
uniform float sine_strength  : hint_range(0.0, 0.01) = 0.004;

void fragment() {
	// Radial swirl from screen centre combined with sine undulation
	vec2  centered = UV - vec2(0.5);
	float angle    = atan(centered.y, centered.x) + TIME * swirl_speed;
	float radius   = length(centered);
	vec2  swirl    = vec2(cos(angle), sin(angle)) * radius * swirl_strength;

	vec2 sine = vec2(
		sin(UV.y * 4.5 + TIME * 0.35) * sine_strength,
		cos(UV.x * 3.8 + TIME * 0.28) * sine_strength
	);

	COLOR = texture(screen_texture, SCREEN_UV + swirl + sine);
}
