shader_type canvas_item;

// Alpha applied to every other 2-pixel horizontal band.
uniform float scanline_opacity : hint_range(0.0, 0.2) = 0.05;

void fragment() {
	// FRAGCOORD is in real screen pixels, so the pattern is always 2px tall
	// and stays static regardless of viewport resolution.
	float band = mod(floor(FRAGCOORD.y * 0.5), 2.0);
	COLOR = vec4(0.0, 0.0, 0.0, band * scanline_opacity);
}
