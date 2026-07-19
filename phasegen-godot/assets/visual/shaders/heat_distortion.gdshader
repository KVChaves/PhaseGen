shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float amplitude : hint_range(0.0, 0.02) = 0.004;
uniform float frequency : hint_range(1.0, 40.0) = 18.0;
uniform float speed     : hint_range(0.0, 4.0)  = 1.2;

void fragment() {
	// Vertical sine warp on X axis — heat rises, shimmer is horizontal
	float wave   = sin(UV.y * frequency + TIME * speed);
	// Weaker at the top of the screen, stronger near ground
	float weight = UV.y;
	float offset = wave * amplitude * weight;
	COLOR = texture(screen_texture, SCREEN_UV + vec2(offset, 0.0));
}
