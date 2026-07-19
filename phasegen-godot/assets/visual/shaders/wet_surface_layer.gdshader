shader_type canvas_item;
// Per-sprite wet surface — adds subtle damp sheen to the near layer.
// Apply to Sprite2D background layers directly. For a full-screen screen-warp
// version see wet_surface.gdshader.

uniform float warp_amplitude : hint_range(0.0,  0.015) = 0.002;
uniform float sheen_opacity  : hint_range(0.0,  0.3)   = 0.05;
uniform float speed          : hint_range(0.0,  2.0)   = 0.4;
uniform float brightness     : hint_range(-1.0, 1.0)   = 0.0;
uniform float contrast       : hint_range(0.0,  2.0)   = 1.0;

void fragment() {
	// Slow noise-based UV ripple — damp surface micro-movement, not splashing
	float n     = sin(UV.x * 8.0 + TIME * speed) * cos(UV.y * 5.5 + TIME * speed * 0.55);
	vec2 warped = UV + vec2(n, n * 0.35) * warp_amplitude;
	vec4 base   = texture(TEXTURE, warped);

	// Sheen concentrated near the base of the sprite (wet ground > dry canopy).
	// UV.y = 0 at top, 1 at bottom — ground_weight peaks at the bottom.
	float ground = UV.y;
	float scroll = fract(UV.x * 0.35 + TIME * speed * 0.18);
	float band   = smoothstep(0.09, 0.0, abs(scroll - 0.5)) * ground * abs(n);
	vec3 col     = min(base.rgb + vec3(band * sheen_opacity), vec3(1.0));
	col         += brightness;
	col          = clamp((col - 0.5) * contrast + 0.5, 0.0, 1.0);
	COLOR = vec4(col, base.a);
}
