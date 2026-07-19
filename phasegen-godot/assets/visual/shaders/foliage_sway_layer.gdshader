shader_type canvas_item;
// Per-sprite foliage sway — warps the sprite's own UV, not the screen texture.
// Apply this to Sprite2D background layers directly.
// For a full-screen screen-warp version see foliage_sway.gdshader.

uniform float amplitude  : hint_range(0.0,  0.03) = 0.004;
uniform float frequency  : hint_range(0.5,  8.0)  = 2.5;
uniform float speed      : hint_range(0.0,  3.0)  = 0.65;
uniform float brightness : hint_range(-1.0, 1.0)  = 0.0;
uniform float contrast   : hint_range(0.0,  2.0)  = 1.0;

void fragment() {
	// Sway is strongest at the top of the sprite (canopy) and fades toward the base.
	float canopy = 1.0 - UV.y;
	float sway   = sin(TIME * speed + UV.y * frequency) * amplitude * canopy;
	vec4 col     = texture(TEXTURE, UV + vec2(sway, 0.0));
	col.rgb     += brightness;
	col.rgb      = clamp((col.rgb - 0.5) * contrast + 0.5, 0.0, 1.0);
	COLOR = col;
}
