extends Node

# ------------------------------------------------------------------ #
# WeatherSystem — instancia partículas de clima baseado no bioma
# Uso: Weather.apply(biome, parent_node)
# ------------------------------------------------------------------ #

const PRESETS = {
	"snow": {
		"amount":    150,
		"lifetime":  4.0,
		"speed_min": 40.0,
		"speed_max": 80.0,
		"gravity":   Vector2(10, 60),
		"color":     Color(1.0, 1.0, 1.0, 0.8),
		"size_min":  2.0,
		"size_max":  4.0,
		"spread":    20.0,
	},
	"desert": {
		"amount":    200,
		"lifetime":  2.0,
		"speed_min": 100.0,
		"speed_max": 200.0,
		"gravity":   Vector2(150, 20),
		"color":     Color(0.87, 0.72, 0.45, 0.5),
		"size_min":  1.0,
		"size_max":  2.0,
		"spread":    10.0,
	},
	"fire": {
		"amount":    80,
		"lifetime":  3.0,
		"speed_min": 20.0,
		"speed_max": 60.0,
		"gravity":   Vector2(0, -80),
		"color":     Color(1.0, 0.4, 0.0, 0.7),
		"size_min":  2.0,
		"size_max":  5.0,
		"spread":    40.0,
	},
	"volcanic": {
		"amount":    120,
		"lifetime":  5.0,
		"speed_min": 10.0,
		"speed_max": 40.0,
		"gravity":   Vector2(5, 15),
		"color":     Color(0.5, 0.5, 0.5, 0.5),
		"size_min":  2.0,
		"size_max":  5.0,
		"spread":    30.0,
	},
	"swamp": {
		"amount":    60,
		"lifetime":  6.0,
		"speed_min": 5.0,
		"speed_max": 15.0,
		"gravity":   Vector2(0, 0),
		"color":     Color(0.3, 0.6, 0.2, 0.3),
		"size_min":  8.0,
		"size_max":  20.0,
		"spread":    60.0,
	},
	"cave": {
		"amount":    80,
		"lifetime":  3.0,
		"speed_min": 30.0,
		"speed_max": 60.0,
		"gravity":   Vector2(0, 80),
		"color":     Color(0.4, 0.6, 0.9, 0.6),
		"size_min":  1.0,
		"size_max":  2.0,
		"spread":    5.0,
	},
	"ocean": {
		"amount":    100,
		"lifetime":  4.0,
		"speed_min": 20.0,
		"speed_max": 50.0,
		"gravity":   Vector2(30, 5),
		"color":     Color(1.0, 1.0, 1.0, 0.4),
		"size_min":  3.0,
		"size_max":  8.0,
		"spread":    30.0,
	},
	"graveyard": {
		"amount":    80,
		"lifetime":  7.0,
		"speed_min": 5.0,
		"speed_max": 20.0,
		"gravity":   Vector2(8, 0),
		"color":     Color(0.8, 0.8, 0.9, 0.25),
		"size_min":  10.0,
		"size_max":  25.0,
		"spread":    50.0,
	},
	"jungle": {
		"amount":    250,
		"lifetime":  1.5,
		"speed_min": 200.0,
		"speed_max": 350.0,
		"gravity":   Vector2(0, 300),
		"color":     Color(0.6, 0.7, 1.0, 0.6),
		"size_min":  1.0,
		"size_max":  2.0,
		"spread":    5.0,
	},
	"forest": {
		"amount":    60,
		"lifetime":  5.0,
		"speed_min": 20.0,
		"speed_max": 50.0,
		"gravity":   Vector2(20, 30),
		"color":     Color(0.4, 0.7, 0.2, 0.7),
		"size_min":  3.0,
		"size_max":  6.0,
		"spread":    35.0,
	},
	# ---- biomes added in v2 ----
	"crystal": {
		"amount":    120,
		"lifetime":  3.5,
		"speed_min": 15.0,
		"speed_max": 45.0,
		"gravity":   Vector2(0, -20),
		"color":     Color(0.63, 0.50, 1.0, 0.7),
		"size_min":  1.0,
		"size_max":  3.0,
		"spread":    60.0,
	},
	"ruins": {
		"amount":    80,
		"lifetime":  6.0,
		"speed_min": 8.0,
		"speed_max": 25.0,
		"gravity":   Vector2(15, 10),
		"color":     Color(0.78, 0.69, 0.56, 0.4),
		"size_min":  1.0,
		"size_max":  3.0,
		"spread":    25.0,
	},
	"mechanical": {
		"amount":    100,
		"lifetime":  2.5,
		"speed_min": 30.0,
		"speed_max": 70.0,
		"gravity":   Vector2(0, -60),
		"color":     Color(0.85, 0.90, 0.95, 0.5),
		"size_min":  2.0,
		"size_max":  5.0,
		"spread":    15.0,
	},
	"corrupted": {
		"amount":    150,
		"lifetime":  4.0,
		"speed_min": 20.0,
		"speed_max": 80.0,
		"gravity":   Vector2(-5, -10),
		"color":     Color(0.53, 0.0, 1.0, 0.6),
		"size_min":  2.0,
		"size_max":  6.0,
		"spread":    80.0,
	},
}


# ------------------------------------------------------------------ #
# Snow biome — diagonal micro-particle layer (wind-blown snow flecks)
# ------------------------------------------------------------------ #
const SNOW_MICRO_COUNT       = 250
const SNOW_MICRO_SPEED_MIN   = 80.0
const SNOW_MICRO_SPEED_MAX   = 160.0
const SNOW_MICRO_SIZE_MIN    = 0.5
const SNOW_MICRO_SIZE_MAX    = 1.5
const SNOW_MICRO_OPACITY_MIN = 0.3
const SNOW_MICRO_OPACITY_MAX = 0.7
const SNOW_MICRO_DIRECTION   = Vector2(0.3, 1.0)


# Biomes that need more than one particle system.
# Each entry is an Array of preset dicts; same keys as PRESETS plus
# an optional "direction" Vector3 (defaults to Vector3(0,1,0) if absent).
const MULTI: Dictionary = {
	"snow": [
		{
			"name":      "snow_fall",
			"amount":    600,
			"lifetime":  6.0,
			"speed_min": 40.0,
			"speed_max": 110.0,
			"gravity":   Vector2(25, 95),
			"direction": Vector3(0.2, 1.0, 0),
			"color":     Color(0.93, 0.97, 1.0, 0.92),
			"size_min":  3.0,
			"size_max":  9.0,
			"spread":    14.0,
		},
		{
			"name":      "wind_drift",
			"amount":    180,
			"lifetime":  2.5,
			"speed_min": 200.0,
			"speed_max": 380.0,
			"gravity":   Vector2(110, 6),
			"direction": Vector3(1.0, 0.05, 0),
			"color":     Color(1.0, 1.0, 1.0, 0.22),
			"size_min":  1.5,
			"size_max":  4.0,
			"spread":    4.0,
		},
		{
			"name":         "snow_micro",
			"amount":       SNOW_MICRO_COUNT,
			"lifetime":     6.0,
			"speed_min":    SNOW_MICRO_SPEED_MIN,
			"speed_max":    SNOW_MICRO_SPEED_MAX,
			"gravity":      Vector2(0, 0),
			"direction":    Vector3(SNOW_MICRO_DIRECTION.x, SNOW_MICRO_DIRECTION.y, 0),
			"size_min":     SNOW_MICRO_SIZE_MIN,
			"size_max":     SNOW_MICRO_SIZE_MAX,
			"opacity_min":  SNOW_MICRO_OPACITY_MIN,
			"opacity_max":  SNOW_MICRO_OPACITY_MAX,
			"spread":       0.0,
			"full_screen":  true,
			"z_index":      21,
		},
	],
}


func apply(biome: String, parent: Node) -> void:
	var vp_size = parent.get_viewport().get_visible_rect().size

	var canvas       = CanvasLayer.new()
	canvas.name      = "WeatherLayer"
	canvas.layer     = 20
	parent.add_child(canvas)

	if MULTI.has(biome):
		for preset in MULTI[biome]:
			_create_particles(canvas, preset, vp_size)
		print("[Weather] Clima aplicado: " + biome)
		return

	if not PRESETS.has(biome):
		return

	_create_particles(canvas, PRESETS[biome], vp_size)
	print("[Weather] Clima aplicado: " + biome)


func _create_particles(canvas: CanvasLayer, preset: Dictionary, vp_size: Vector2) -> void:
	var particles              = GPUParticles2D.new()
	particles.name             = preset.get("name", "WeatherParticles")
	particles.amount           = preset["amount"]
	particles.lifetime         = preset["lifetime"]
	particles.emitting         = true
	particles.z_index          = preset.get("z_index", 20)

	var material                  = ParticleProcessMaterial.new()
	material.emission_shape        = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	material.gravity               = Vector3(preset["gravity"].x, preset["gravity"].y, 0)
	material.initial_velocity_min  = preset["speed_min"]
	material.initial_velocity_max  = preset["speed_max"]
	material.spread                = preset["spread"]
	material.direction             = preset.get("direction", Vector3(0, 1, 0)).normalized()
	material.scale_min             = preset["size_min"]
	material.scale_max             = preset["size_max"]

	if preset.get("full_screen", false):
		# Emission box covers the whole viewport, so as particles cycle they
		# keep refilling the screen — reads as an endless diagonal drift/wrap.
		particles.position             = Vector2(vp_size.x / 2.0, vp_size.y / 2.0)
		material.emission_box_extents  = Vector3(vp_size.x / 2.0, vp_size.y / 2.0, 0)
		particles.preprocess           = preset["lifetime"]
	else:
		particles.position             = Vector2(vp_size.x / 2.0, -10)
		material.emission_box_extents  = Vector3(vp_size.x / 2.0, 1, 0)

	if preset.has("opacity_min"):
		# Per-particle opacity variation — color_initial_ramp assigns each
		# particle a random point along the gradient, fixed for its lifetime.
		var grad = Gradient.new()
		grad.set_color(0, Color(1, 1, 1, preset["opacity_min"]))
		grad.set_color(1, Color(1, 1, 1, preset["opacity_max"]))
		var ramp_tex = GradientTexture1D.new()
		ramp_tex.gradient = grad
		material.color_initial_ramp = ramp_tex
		material.color = Color(1, 1, 1, 1)
	else:
		material.color = preset["color"]

	particles.process_material = material
	canvas.add_child(particles)
