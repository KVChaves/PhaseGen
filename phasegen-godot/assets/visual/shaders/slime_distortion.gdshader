shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float amplitude : hint_range(0.0, 0.015) = 0.005;
uniform float speed     : hint_range(0.0, 1.5)   = 0.28;

void fragment() {
	// Two overlapping slow sine waves on both axes — viscous, organic movement
	float wave_x = sin(UV.x * 5.0 + TIME * speed)       * cos(UV.y * 3.5 + TIME * speed * 0.6);
	float wave_y = sin(UV.y * 4.0 + TIME * speed * 1.2)  * cos(UV.x * 2.5 + TIME * speed * 0.4);
	vec2  warp   = SCREEN_UV + vec2(wave_x, wave_y) * amplitude;
	COLOR = texture(screen_texture, warp);
}
