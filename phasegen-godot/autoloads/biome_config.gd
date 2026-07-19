extends Node

# BiomeConfig — central biome configuration for Godot tool settings.
# Access via the BiomeConfig autoload: BiomeConfig.get_config("snow")
#
# Fields per biome:
#   ambient_light_color  Color   — WorldEnvironment ambient colour
#   fog_enabled          bool
#   fog_color            Color
#   fog_density          float
#   glow_enabled         bool
#   glow_intensity       float
#   particle_sets        Array   — particle scene names (res://particles/<name>.tscn)
#   light_color          Color   — PointLight2D tint
#   light_energy         float   — PointLight2D energy
#   shader               String  — shader preset name for background sprite ("" = none)
#   extras               Dictionary — optional biome-specific flags (omitted when empty)

const BIOMES: Dictionary = {
	"snow": {
		"ambient_light_color": Color(0.690, 0.769, 0.871),  # #B0C4DE
		"fog_enabled":         true,
		"fog_color":           Color(1.0, 1.0, 1.0),          # #FFFFFF
		"fog_density":         0.025,
		"glow_enabled":        false,
		"glow_intensity":      0.0,
		"particle_sets":       ["snow_fall", "wind_drift", "snow_micro"],
		"light_color":         Color(0.839, 0.910, 1.0),       # #D6E8FF
		"light_energy":        0.6,
		"shader":              "",
		"layer_shaders": {
			"near": {
				# ice_specular lives outside assets/visual/shaders/ — use full path
				"shader_path":   "res://shaders/ice_specular.gdshader",
				"shimmer_speed": 0.2,  # default 0.4 — reduced to soften the ripple
			},
		},
		"extras":              {"directional_light": true},
	},
	"desert": {
		"ambient_light_color": Color(0.910, 0.659, 0.439),  # #E8A870
		"fog_enabled":         true,
		"fog_color":           Color(0.961, 0.871, 0.702),     # #F5DEB3
		"fog_density":         0.012,   # bumped from 0.008 — thin atmospheric haze, more visible
		"glow_enabled":        true,
		"glow_intensity":      0.4,
		"particle_sets":       ["sand_drift", "sand_storm"],
		"light_color":         Color(1.0, 0.961, 0.800),       # #FFF5CC
		"light_energy":        1.8,
		"shader":              "heat_distortion",
		"shader_params":       {"amplitude": 0.006, "frequency": 14.0, "speed": 0.8},
	},
	"forest": {
		"ambient_light_color": Color(0.482, 0.686, 0.431),  # #7BAF6E
		"fog_enabled":         false,
		"fog_color":           Color(0.0, 0.0, 0.0),
		"fog_density":         0.0,
		"glow_enabled":        true,
		"glow_intensity":      0.2,
		"particle_sets":       ["leaves_fall", "light_dust"],
		"light_color":         Color(1.0, 0.894, 0.627),       # #FFE4A0
		"light_energy":        1.2,
		"shader":              "",  # sway is per-layer, not full-screen
		"layer_shaders": {
			"near": {
				"shader_name": "foliage_sway_layer",
				"amplitude":   0.004,
				"frequency":   2.5,
				"speed":       0.65,
			},
		},
	},
	"jungle": {
		"ambient_light_color": Color(0.176, 0.353, 0.153),  # #2D5A27
		"fog_enabled":         true,
		"fog_color":           Color(0.290, 0.404, 0.255),     # #4A6741
		"fog_density":         0.015,  # reduced from 0.02 — rain_heavy + ground_mist already supply density
		"glow_enabled":        false,
		"glow_intensity":      0.0,
		"particle_sets":       ["rain_heavy", "ground_mist"],
		"light_color":         Color(0.659, 1.0, 0.816),       # #A8FFD0
		"light_energy":        0.8,
		"shader":              "",  # wet sheen applied per-layer, not full-screen
		"layer_shaders": {
			"near": {
				"shader_name":    "wet_surface_layer",
				"warp_amplitude": 0.0015,
				"sheen_opacity":  0.05,
				"speed":          0.35,
			},
		},
	},
	"swamp": {
		"ambient_light_color": Color(0.239, 0.290, 0.165),  # #3D4A2A
		"fog_enabled":         true,
		"fog_color":           Color(0.420, 0.478, 0.227),     # #6B7A3A
		"fog_density":         0.03,
		"glow_enabled":        true,
		"glow_intensity":      0.3,
		"particle_sets":       ["mud_bubbles", "toxic_mist"],
		"light_color":         Color(0.690, 1.0, 0.502),       # #B0FF80
		"light_energy":        0.5,
		"shader":              "",  # slime warp applied per-layer, not full-screen
		"layer_shaders": {
			"near": {
				"shader_name": "slime_distortion_layer",
				"amplitude":   0.003,
				"speed":       0.2,
			},
		},
		"extras":              {"ground_fog": true},
	},
	"cave": {
		"ambient_light_color": Color(0.102, 0.102, 0.180),  # #1A1A2E
		"fog_enabled":         true,
		"fog_color":           Color(0.165, 0.165, 0.227),     # #2A2A3A
		"fog_density":         0.030,  # reduced from 0.04 — light_occluder adds ceiling/edge darkening; fog alone at 0.04 combined too dark
		"glow_enabled":        false,
		"glow_intensity":      0.0,
		"particle_sets":       ["water_drips", "rock_dust"],
		"light_color":         Color(1.0, 0.549, 0.259),       # #FF8C42
		"light_energy":        1.5,
		"shader":              "",
		"extras":              {"light_occluder_on_terrain": true, "ground_fog": true},
	},
	"crystal": {
		"ambient_light_color": Color(0.353, 0.290, 0.729),  # #5A4ABA
		"fog_enabled":         false,
		"fog_color":           Color(0.0, 0.0, 0.0),
		"fog_density":         0.0,
		"glow_enabled":        true,
		"glow_intensity":      1.2,
		"particle_sets":       ["crystal_sparks"],
		"light_color":         Color(0.627, 0.502, 1.0),       # #A080FF
		"light_energy":        1.8,
		"shader":              "crystal_refraction",
		# base_offset slightly above default — no fog so refraction is the sole atmospheric layer.
		# pulse_depth kept moderate to avoid doubling the chromatic noise already created by glow 1.2.
		"shader_params":       {"base_offset": 0.004, "pulse_speed": 0.5, "pulse_depth": 0.4},
		"extras":              {"light_occluder_on_terrain": true},
	},
	"volcanic": {
		"ambient_light_color": Color(0.545, 0.145, 0.0),    # #8B2500
		"fog_enabled":         true,
		"fog_color":           Color(0.420, 0.188, 0.125),     # #6B3020
		"fog_density":         0.012,
		"glow_enabled":        true,
		"glow_intensity":      0.9,
		"particle_sets":       ["embers_rising", "smoke_heavy"],
		"light_color":         Color(1.0, 0.333, 0.0),         # #FF5500
		"light_energy":        2.0,
		"shader":              "heat_distortion",
		# Stronger than desert (amplitude 0.006) — volcanic heat is far more intense.
		# Lower frequency = longer, heavier distortion waves; faster speed = urgent shimmer.
		"shader_params":       {"amplitude": 0.007, "frequency": 12.0, "speed": 1.0},
		"extras":              {"fire_hotspot_lights": true, "smoke_columns": true, "flickering_lights": true},
	},
	"graveyard": {
		"ambient_light_color": Color(0.118, 0.165, 0.227),  # #1E2A3A
		"fog_enabled":         true,
		"fog_color":           Color(0.502, 0.565, 0.627),     # #8090A0
		"fog_density":         0.018,
		"glow_enabled":        true,
		"glow_intensity":      0.15,
		"particle_sets":       ["ground_mist_grey", "dry_leaves"],
		"light_color":         Color(0.784, 0.847, 1.0),       # #C8D8FF
		"light_energy":        0.7,
		"shader":              "ghost_flicker",
		# Slow, shallow flicker — unsettling presence, not an obvious strobe.
		# ghost_tint left at shader default (0.78, 0.84, 1.0) — already matches this palette.
		"shader_params":       {"flicker_speed": 1.5, "flicker_depth": 0.04},
	},
	"ruins": {
		"ambient_light_color": Color(0.627, 0.502, 0.376),  # #A08060
		"fog_enabled":         true,
		"fog_color":           Color(0.784, 0.690, 0.565),     # #C8B090
		"fog_density":         0.006,  # lightest fog of all biomes — open sky, sunlit
		"glow_enabled":        true,
		"glow_intensity":      0.3,
		"particle_sets":       ["stone_dust", "light_rays"],
		"light_color":         Color(1.0, 0.816, 0.502),       # #FFD080
		"light_energy":        1.4,
		# No screen shader: light_occluder_on_terrain doesn't suit open sunlit ruins
		# (ceiling darkening contradicts the "light streaming in" brief); a dust haze
		# shader would stack redundantly on the fog overlay that already covers that role.
		# Atmosphere comes from warm ambient + glow 0.3 + stone_dust + light_rays.
		"shader":              "",
	},
	"mechanical": {
		"ambient_light_color": Color(0.314, 0.376, 0.439),  # #506070
		"fog_enabled":         true,
		"fog_color":           Color(0.816, 0.847, 0.878),     # #D0D8E0
		"fog_density":         0.010,
		"glow_enabled":        true,
		"glow_intensity":      0.4,
		"particle_sets":       ["steam_vents", "welding_sparks"],
		"light_color":         Color(1.0, 0.910, 0.627),       # #FFE8A0
		"light_energy":        1.6,
		"shader":              "",  # specular sweep applied per-layer, not full-screen
		"layer_shaders": {
			"near": {
				"shader_name":    "metal_specular_layer",
				"sweep_speed":    0.25,
				"sweep_width":    0.04,
				"sweep_opacity":  0.18,
			},
		},
		"extras":              {"flickering_lights": true},
	},
	"corrupted": {
		"ambient_light_color": Color(0.051, 0.0, 0.063),    # #0D0010
		"fog_enabled":         true,
		"fog_color":           Color(0.102, 0.0, 0.188),       # #1A0030
		"fog_density":         0.020,  # reduced from 0.025 — particles + glow 1.5 already supply density
		"glow_enabled":        true,
		"glow_intensity":      1.5,
		"particle_sets":       ["void_particles", "energy_wisps"],
		"light_color":         Color(0.533, 0.0, 1.0),         # #8800FF
		"light_energy":        1.2,
		"shader":              "void_distortion",
		# Stronger/slower than any other biome — void_distortion is the primary atmospheric layer.
		# swirl_strength raised significantly (0.007→0.010); speed lowered (0.18→0.14) for
		# imposing slow rotation. Kept below max to leave CA's 1.6px split readable on top.
		"shader_params":       {"swirl_speed": 0.14, "swirl_strength": 0.010, "sine_strength": 0.005},
		"extras":              {
			"light_mix_mode":              "subtract",
			"chromatic_aberration_overlay": true,
			"smoke_columns":                true,
		},
	},
}


func get_config(biome: String) -> Dictionary:
	return BIOMES.get(biome, {})


func get_environment_path(biome: String) -> String:
	return "res://environments/biome_%s.tres" % biome


# Returns every particle scene path that should be spawned for a biome.
# Scenes are expected at res://particles/<name>.tscn — add a TODO there if missing.
func get_particle_paths(biome: String) -> Array[String]:
	var cfg: Dictionary = get_config(biome)
	if cfg.is_empty():
		return []
	var paths: Array[String] = []
	for name in cfg.get("particle_sets", []):
		paths.append("res://particles/%s.tscn" % name)
	return paths
