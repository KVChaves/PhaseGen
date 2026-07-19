shader_type canvas_item;

uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_linear_mipmap;
uniform float strength : hint_range(0.0, 0.02) = 0.006;

void fragment() {
	float r = texture(SCREEN_TEXTURE, SCREEN_UV + vec2(strength, 0.0)).r;
	float g = texture(SCREEN_TEXTURE, SCREEN_UV).g;
	float b = texture(SCREEN_TEXTURE, SCREEN_UV - vec2(strength, 0.0)).b;
	COLOR = vec4(r, g, b, 1.0);
}
