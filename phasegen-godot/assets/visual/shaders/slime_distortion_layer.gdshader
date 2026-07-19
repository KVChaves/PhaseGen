shader_type canvas_item;
// Per-sprite slime distortion — warps the sprite's own UV with two overlapping
// slow sine waves, creating a viscous organic movement.
// Apply to Sprite2D background layers directly.
// For a full-screen screen-warp version see slime_distortion.gdshader.

uniform float amplitude  : hint_range(0.0,  0.02) = 0.003;
uniform float speed      : hint_range(0.0,  1.5)  = 0.2;
uniform float brightness : hint_range(-1.0, 1.0)  = 0.0;
uniform float contrast   : hint_range(0.0,  2.0)  = 1.0;

void fragment() {
	// Two orthogonal slow waves — different frequencies so the movement feels
	// unpredictable and organic rather than mechanical.
	float wave_x = sin(UV.x * 5.0 + TIME * speed)        * cos(UV.y * 3.5 + TIME * speed * 0.6);
	float wave_y = sin(UV.y * 4.0 + TIME * speed * 1.15) * cos(UV.x * 2.5 + TIME * speed * 0.4);
	vec2  warp   = UV + vec2(wave_x, wave_y) * amplitude;
	vec4  col    = texture(TEXTURE, warp);
	col.rgb     += brightness;
	col.rgb      = clamp((col.rgb - 0.5) * contrast + 0.5, 0.0, 1.0);
	COLOR = col;
}
