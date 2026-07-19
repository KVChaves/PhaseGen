shader_type canvas_item;
render_mode unshaded, texture_filter_nearest;

// Direction of the fake light source (2-D; z component is fixed at 1.0 internally).
uniform vec2  light_dir          = vec2(0.6, -0.4);

// Overall shine strength.
uniform float specular_intensity : hint_range(0.0, 1.0)  = 0.35;

// Color of the specular highlight (#DCF0FF — cold blue-white).
uniform vec4  specular_color     : source_color           = vec4(0.863, 0.941, 1.0, 1.0);

// Sharpness of the specular spot. Kept low so the dot-product range
// (≈ 0.7–0.85 on a flat UV surface) produces a visible result.
// At shininess = 6: max contribution ≈ 0.85^6 × 0.35 ≈ 12 % — clearly visible.
// At shininess = 18 the same range yields < 2 % — invisible.
uniform float shininess          : hint_range(1.0, 64.0)  = 6.0;

// Visibility of the slow-scrolling horizontal streak.
uniform float streak_intensity   : hint_range(0.0, 1.0)   = 0.25;

// Speed of the TIME-driven shimmer animation.
uniform float shimmer_speed      : hint_range(0.0, 4.0)   = 0.4;

void fragment() {
	// 1. Sample the base texture.
	//    texture() with render_mode texture_filter_nearest gives pixel-art crispness.
	vec4 base = texture(TEXTURE, UV);

	// 2. Specular highlight.
	//    Shifting spec_uv by a small sin-wave moves the hot-spot over time.
	vec2 spec_uv = UV + vec2(sin(TIME * shimmer_speed) * 0.015, 0.0);

	// Flat surface: normal always faces the camera.
	vec3 normal = vec3(0.0, 0.0, 1.0);

	// Place the light source at a UV-space anchor derived from light_dir.
	// Per-pixel light vectors make each fragment see a different angle,
	// which is the only way to get spatial specular variation on a flat normal.
	vec2 light_pos = vec2(0.5, 0.0) + normalize(light_dir);
	vec3 light_vec = normalize(vec3(light_pos - spec_uv, 1.0));

	// view_dir is always toward the camera in 2-D.
	vec3  view_dir    = vec3(0.0, 0.0, 1.0);
	vec3  reflect_dir = reflect(-light_vec, normal);
	float spec_val    = pow(max(dot(reflect_dir, view_dir), 0.0), shininess);
	vec3  specular    = specular_color.rgb * spec_val * specular_intensity;

	// 3. Thin horizontal streak scrolling slowly across the surface.
	//    smoothstep(0.48, 0.50) gives a crisp 2 % transition band.
	float streak = smoothstep(0.48, 0.50, fract(UV.y * 2.0 + TIME * 0.06))
	               * streak_intensity;

	// 4. Composite.
	vec3 col = base.rgb + specular + vec3(streak);
	COLOR    = vec4(clamp(col, 0.0, 1.0), base.a);
}
