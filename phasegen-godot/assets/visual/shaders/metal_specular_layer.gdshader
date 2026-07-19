shader_type canvas_item;
// Per-sprite metallic specular sweep — adds a moving diagonal highlight band
// to the sprite's own texture, evoking light reflecting off a metal surface.
// Apply to Sprite2D background layers directly.
// For a full-screen screen-warp version see metal_specular.gdshader.

uniform float sweep_speed   : hint_range(0.0,  1.5)  = 0.25;
uniform float sweep_width   : hint_range(0.01, 0.2)  = 0.04;
uniform float sweep_opacity : hint_range(0.0,  0.4)  = 0.18;
uniform float brightness    : hint_range(-1.0, 1.0)  = 0.0;
uniform float contrast      : hint_range(0.0,  2.0)  = 1.0;

void fragment() {
	vec4  base     = texture(TEXTURE, UV);
	// Diagonal projection — same axis as the full-screen version.
	float diagonal = UV.x * 0.7 + UV.y * 0.3;
	float swept    = fract(diagonal - TIME * sweep_speed);
	// Multiply by base.a so transparent pixels in the sprite silhouette are unaffected.
	float band     = smoothstep(sweep_width, 0.0, abs(swept - 0.5)) * sweep_opacity * base.a;
	vec3 col       = min(base.rgb + vec3(band), vec3(1.0));
	col           += brightness;
	col            = clamp((col - 0.5) * contrast + 0.5, 0.0, 1.0);
	COLOR = vec4(col, base.a);
}
