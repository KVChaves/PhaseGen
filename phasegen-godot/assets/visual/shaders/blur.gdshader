shader_type canvas_item;

// Blur radius in source-texture pixels — small kernel for a soft, not mushy, look.
uniform float blur_radius  : hint_range(0.0, 4.0)  = 1.0;
uniform float brightness   : hint_range(-1.0, 1.0) = 0.0;
uniform float contrast     : hint_range(0.0,  2.0) = 1.0;

void fragment() {
	vec2 texel = blur_radius / vec2(textureSize(TEXTURE, 0));

	// 3x3 Gaussian kernel (weights sum to 1).
	vec4 sum  = texture(TEXTURE, UV)                            * 0.25;
	sum      += texture(TEXTURE, UV + vec2(-texel.x,  0.0))     * 0.125;
	sum      += texture(TEXTURE, UV + vec2( texel.x,  0.0))     * 0.125;
	sum      += texture(TEXTURE, UV + vec2( 0.0,     -texel.y)) * 0.125;
	sum      += texture(TEXTURE, UV + vec2( 0.0,      texel.y)) * 0.125;
	sum      += texture(TEXTURE, UV + vec2(-texel.x, -texel.y)) * 0.0625;
	sum      += texture(TEXTURE, UV + vec2( texel.x, -texel.y)) * 0.0625;
	sum      += texture(TEXTURE, UV + vec2(-texel.x,  texel.y)) * 0.0625;
	sum      += texture(TEXTURE, UV + vec2( texel.x,  texel.y)) * 0.0625;

	sum.rgb += brightness;
	sum.rgb  = clamp((sum.rgb - 0.5) * contrast + 0.5, 0.0, 1.0);

	COLOR = sum;
}
