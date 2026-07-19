shader_type canvas_item;
render_mode blend_mix;

// Seamless noise texture supplied at runtime (NoiseTexture2D + FastNoiseLite).
uniform sampler2D noise_tex : repeat_enable, filter_nearest;
// How many times the noise texture tiles across the screen.
uniform vec2 tile_scale = vec2(1.0, 1.0);
// Slow-drifting offset, updated each frame from script for animated grain.
uniform vec2 uv_offset = vec2(0.0, 0.0);
// Overall grain visibility — kept low so the effect stays subtle.
uniform float opacity : hint_range(0.0, 1.0) = 0.05;

void fragment() {
	vec2 uv = UV * tile_scale + uv_offset;
	float grain = texture(noise_tex, uv).r;
	COLOR = vec4(grain, grain, grain, opacity);
}
