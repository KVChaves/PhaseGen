shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float warp_amplitude : hint_range(0.0, 0.008) = 0.002;
uniform float sheen_opacity  : hint_range(0.0, 0.3)   = 0.07;
uniform float speed          : hint_range(0.0, 2.0)   = 0.45;

void fragment() {
	// Slow-moving noise warp simulating light rippling off a wet surface
	float n   = sin(UV.x * 9.0 + TIME * speed) * cos(UV.y * 6.0 + TIME * speed * 0.6);
	vec2 warp = SCREEN_UV + vec2(n, n * 0.4) * warp_amplitude;
	vec4 base = texture(screen_texture, warp);

	// Moving sheen band — strongest in upper-mid screen
	float sheen_pos = fract(UV.x * 0.4 + TIME * speed * 0.2);
	float band      = smoothstep(0.08, 0.0, abs(sheen_pos - 0.5)) * (1.0 - UV.y) * abs(n);
	COLOR = vec4(min(base.rgb + vec3(band * sheen_opacity), vec3(1.0)), base.a);
}
