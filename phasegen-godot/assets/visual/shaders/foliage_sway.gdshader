shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float amplitude : hint_range(0.0, 0.01) = 0.0015;
uniform float frequency : hint_range(0.5, 8.0)  = 3.0;
uniform float speed     : hint_range(0.0, 3.0)  = 0.7;

void fragment() {
	// Horizontal sway stronger at top (canopy), fading toward ground
	float canopy = 1.0 - UV.y;
	float sway   = sin(TIME * speed + UV.y * frequency) * amplitude * canopy;
	COLOR = texture(screen_texture, SCREEN_UV + vec2(sway, 0.0));
}
