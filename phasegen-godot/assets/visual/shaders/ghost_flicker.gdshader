shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float flicker_speed : hint_range(0.5, 8.0)  = 3.0;
uniform float flicker_depth : hint_range(0.0, 0.25) = 0.07;
uniform vec3  ghost_tint    = vec3(0.78, 0.84, 1.0);  // cool blue-grey

float hash(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

void fragment() {
	// Step-wise random dimming — changes value each flicker_speed interval
	float t       = floor(TIME * flicker_speed);
	float flicker = hash(t) * flicker_depth;

	vec4 base   = texture(screen_texture, SCREEN_UV);
	// Slight spectral tint + periodic dim
	vec3 tinted = mix(base.rgb, base.rgb * ghost_tint, 0.12);
	COLOR = vec4(tinted * (1.0 - flicker), base.a);
}
