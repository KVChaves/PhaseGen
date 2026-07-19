shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float base_offset  : hint_range(0.0, 0.01) = 0.003;
uniform float pulse_speed  : hint_range(0.0, 2.0)  = 0.5;
uniform float pulse_depth  : hint_range(0.0, 1.0)  = 0.4;

void fragment() {
	// Pulsing chromatic split — each channel offset outward from screen centre
	float pulse  = 1.0 + pulse_depth * sin(TIME * pulse_speed);
	float offset = base_offset * pulse;
	vec2  dir    = normalize(UV - vec2(0.5)) * offset;

	float r = texture(screen_texture, SCREEN_UV + dir).r;
	float g = texture(screen_texture, SCREEN_UV).g;
	float b = texture(screen_texture, SCREEN_UV - dir).b;
	float a = texture(screen_texture, SCREEN_UV).a;
	COLOR = vec4(r, g, b, a);
}
