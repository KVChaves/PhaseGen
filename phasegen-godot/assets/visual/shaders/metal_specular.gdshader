shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform float sweep_speed   : hint_range(0.0, 1.5)  = 0.28;
uniform float sweep_width   : hint_range(0.01, 0.2) = 0.055;
uniform float sweep_opacity : hint_range(0.0, 0.4)  = 0.16;

void fragment() {
	vec4  base     = texture(screen_texture, SCREEN_UV);
	// Diagonal band projected onto the (1, 0.5) axis, repeating over time
	float diagonal = UV.x * 0.7 + UV.y * 0.3;
	float swept    = fract(diagonal - TIME * sweep_speed);
	float band     = smoothstep(sweep_width, 0.0, abs(swept - 0.5)) * sweep_opacity;
	COLOR = vec4(min(base.rgb + vec3(band), vec3(1.0)), base.a);
}
