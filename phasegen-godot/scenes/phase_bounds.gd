extends Node

# ------------------------------------------------------------------ #
# Level geometry constants
# ------------------------------------------------------------------ #
const WALL_WIDTH              = 64.0
const WALL_HEIGHT             = 3000.0
const FLOOR_HEIGHT            = 200.0
const FLOOR_Y_OFFSET          = 100.0   # floor center is this many px below GROUND_Y
const PLAYER_SPAWN_X          = 150.0
const ENEMY_SPAWN_X           = 600.0
const CAMERA_TOP_LIMIT        = -500
const CAMERA_SMOOTHING_SPEED  = 5.0

var _p : Node  # reference back to the main Phase node

func setup(phase_node: Node) -> void:
	_p = phase_node


func build_ground() -> void:
	var ground  = StaticBody2D.new()
	ground.name = "Ground"
	_p._gp.add_child(ground)

	var floor_shape      = CollisionShape2D.new()
	var floor_rect       = RectangleShape2D.new()
	floor_rect.size      = Vector2(_p.PHASE_WIDTH + 200, FLOOR_HEIGHT)
	floor_shape.shape    = floor_rect
	floor_shape.position = Vector2(_p.PHASE_WIDTH / 2.0, _p.GROUND_Y + FLOOR_Y_OFFSET)
	ground.add_child(floor_shape)

	var lwall        = StaticBody2D.new()
	var lshape       = CollisionShape2D.new()
	var lrect        = RectangleShape2D.new()
	lrect.size       = Vector2(WALL_WIDTH, WALL_HEIGHT)
	lshape.shape     = lrect
	lshape.position  = Vector2(-WALL_WIDTH / 2.0, _p.GROUND_Y - WALL_HEIGHT / 2.0)
	lwall.add_child(lshape)
	_p._gp.add_child(lwall)

	var rwall        = StaticBody2D.new()
	rwall.name       = "RightWall"
	var rshape       = CollisionShape2D.new()
	var rrect        = RectangleShape2D.new()
	rrect.size       = Vector2(WALL_WIDTH, WALL_HEIGHT)
	rshape.shape     = rrect
	rshape.position  = Vector2(_p.PHASE_WIDTH + WALL_WIDTH / 2.0, _p.GROUND_Y - WALL_HEIGHT / 2.0)
	rwall.add_child(rshape)
	_p._gp.add_child(rwall)


func build_player() -> void:
	var player      = preload("res://scenes/player.tscn").instantiate()
	player.name     = "Player"
	player.z_index  = 10
	player.position = Vector2(PLAYER_SPAWN_X, _p.GROUND_Y)
	_p._gp.add_child(player)

	_p._camera_y = _p.GROUND_Y - _p.VIEWPORT_H * 0.25

	var camera                        = Camera2D.new()
	camera.name                       = "Camera"
	camera.limit_left                 = 0
	camera.limit_right                = int(_p.PHASE_WIDTH)
	camera.limit_top                  = CAMERA_TOP_LIMIT
	camera.limit_bottom               = int(_p.GROUND_Y) + FLOOR_Y_OFFSET
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed   = CAMERA_SMOOTHING_SPEED
	camera.global_position            = Vector2(player.global_position.x, _p._camera_y)
	_p._gp.add_child(camera)

	_p.set_meta("camera",     camera)
	_p.set_meta("player_ref", player)
	_p._gp.set_meta("camera",     camera)
	_p._gp.set_meta("player_ref", player)

	player.damage_received.connect(func(amount: float) -> void:
		if is_instance_valid(_p):
			_p._total_damage_received += amount
	)

	var char_sheet_url := str(ProjectSettings.get_setting("phasegen/selected_character_sheet_url", ""))
	if char_sheet_url != "":
		_p._assets_pending += 1
		AssetLoader.load_texture(char_sheet_url, func(texture):
			if not is_instance_valid(_p):
				return
			if texture != null and is_instance_valid(player):
				player._setup_animation(texture)
			_p._notify_asset_loaded()
		)


func build_enemy() -> void:
	var spritesheet = _p._phase_data.get("spritesheet")
	var enemy_data  = _p._phase_data.get("enemy")

	if spritesheet == null:
		push_warning("[Phase] Sem spritesheet")
		return

	var enemy      = preload("res://scenes/enemy.tscn").instantiate()
	enemy.z_index  = 10
	enemy.position = Vector2(ENEMY_SPAWN_X, _p.GROUND_Y)
	_p._gp.add_child(enemy)
	enemy.setup(spritesheet, enemy_data)


func build_objective_manager() -> void:
	const VALID_TYPES = [
		"ELIMINATE_ALL", "ELIMINATE_COUNT", "ELIMINATE_FAST",
		"ELIMINATE_WITHOUT_DAMAGE", "ELIMINATE_BODYTYPE", "LAST_STANDING",
		"SURVIVE_TIME", "SURVIVE_LOW_HP", "SURVIVE_WAVES",
	]

	var raw = _p._phase_data["phase"].get("objective", null)

	if raw is String:
		var j = JSON.new()
		if j.parse(raw) == OK and j.data is Dictionary:
			raw = j.data
		else:
			raw = null

	var objective: Dictionary
	if raw is Dictionary and raw.get("type", "") in VALID_TYPES:
		objective = raw
	else:
		objective = {
			"type":   "ELIMINATE_ALL",
			"params": {},
		}

	_p._objective_manager = preload("res://scenes/objective_manager.gd").new()
	_p._objective_manager.name = "ObjectiveManager"
	_p._gp.add_child(_p._objective_manager)
	_p._objective_manager.objective_completed.connect(_p._on_objective_completed)
	_p._objective_manager.objective_failed.connect(_p._on_objective_failed)
	_p._objective_manager.setup(
		objective,
		_p._phase_data.get("enemy",       {}),
		_p._phase_data.get("spritesheet", {}),
		_p.GROUND_Y,
	)


func build_pause_menu() -> void:
	var pause = preload("res://scenes/pause_menu.tscn").instantiate()
	_p.add_child(pause)


func spawn_biome_particles(biome: String) -> void:
	for path in BiomeConfig.get_particle_paths(biome):
		if not ResourceLoader.exists(path):
			print("[Phase] TODO: cena de partícula ausente — " + path)
			continue
		var packed = load(path) as PackedScene
		if packed == null:
			print("[Phase] Falha ao carregar cena de partícula: " + path)
			continue
		_p._gp.add_child(packed.instantiate())


func apply_biome_extras(biome: String) -> void:
	var cfg    = BiomeConfig.get_config(biome)
	var extras : Dictionary = cfg.get("extras", {})

	if cfg.get("fog_enabled", false):
		_p._parallax.spawn_fog_overlay(cfg)

	var shader_name : String = cfg.get("shader", "")
	if shader_name != "":
		_spawn_biome_shader(shader_name, cfg.get("shader_params", {}))

	if extras.is_empty():
		return
	if extras.get("directional_light", false):
		spawn_directional_light(cfg)
	if extras.get("chromatic_aberration_overlay", false):
		spawn_chromatic_aberration()
	if extras.get("flickering_lights", false):
		spawn_flickering_lights(cfg)
	if extras.get("smoke_columns", false):
		_p._parallax.spawn_smoke_columns()
	if extras.get("ground_fog", false):
		_p._parallax.spawn_ground_fog()
	if extras.get("light_occluder_on_terrain", false):
		spawn_light_occluder()
	if extras.get("fire_hotspot_lights", false):
		spawn_fire_hotspot_lights(cfg)


func _spawn_biome_shader(shader_name: String, params: Dictionary = {}) -> void:
	var path := "res://assets/visual/shaders/%s.gdshader" % shader_name
	var biome_shader := load(path) as Shader
	if biome_shader == null:
		push_warning("[Phase] Biome shader not found: " + path)
		return
	var canvas        := CanvasLayer.new()
	# Layer 5 — renders after fog (also 5, added earlier) but before grain(6) and
	# scanlines(7), so hint_screen_texture captures the scene without grain/scanlines.
	canvas.layer      = 5
	canvas.name       = "BiomeShaderLayer"
	_p._gp.add_child(canvas)
	var rect          := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat           := ShaderMaterial.new()
	mat.shader        = biome_shader
	for key in params:
		mat.set_shader_parameter(key, params[key])
	rect.material     = mat
	canvas.add_child(rect)


func apply_biome_environment(biome: String) -> void:
	var path = BiomeConfig.get_environment_path(biome)
	var env_res = load(path) as Environment
	if env_res == null:
		push_warning("[Phase] Ambiente não encontrado para bioma: " + biome)
		return
	var world_env      = WorldEnvironment.new()
	world_env.name     = "BiomeEnvironment"
	world_env.environment = env_res
	_p._gp.add_child(world_env)


func spawn_light_occluder() -> void:
	var path := "res://assets/visual/shaders/light_occluder.gdshader"
	var shader := load(path) as Shader
	if shader == null:
		push_warning("[Phase] light_occluder.gdshader not found")
		return
	var canvas        := CanvasLayer.new()
	canvas.layer      = 5   # below grain/scanlines, above world sprites
	canvas.name       = "LightOccluderLayer"
	_p._gp.add_child(canvas)
	var rect          := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat           := ShaderMaterial.new()
	mat.shader        = shader
	rect.material     = mat
	canvas.add_child(rect)


func spawn_directional_light(cfg: Dictionary) -> void:
	var light              = DirectionalLight2D.new()
	light.color            = cfg.get("light_color", Color.WHITE)
	light.energy           = min(cfg.get("light_energy", 1.0) * 0.15, 0.12)
	light.rotation_degrees = 95.0
	light.blend_mode       = Light2D.BLEND_MODE_ADD
	light.max_distance     = 2048.0
	_p._gp.add_child(light)


func spawn_chromatic_aberration() -> void:
	var shader_path = "res://shaders/chromatic_aberration.gdshader"
	if not ResourceLoader.exists(shader_path):
		push_warning("[Phase] Shader de aberração cromática não encontrado")
		return
	var canvas         = CanvasLayer.new()
	canvas.layer       = 99
	_p._gp.add_child(canvas)
	var rect           = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	var mat            = ShaderMaterial.new()
	mat.shader         = load(shader_path)
	mat.set_shader_parameter("strength", _p.CORRUPTED_GLITCH_STRENGTH)
	rect.material      = mat
	canvas.add_child(rect)


func spawn_flickering_lights(cfg: Dictionary) -> void:
	var light_color  : Color = cfg.get("light_color", Color.WHITE)
	var light_energy : float = cfg.get("light_energy", 1.0)

	var grad = Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(0, 0, 0, 0))
	var tex           = GradientTexture2D.new()
	tex.gradient      = grad
	tex.fill          = GradientTexture2D.FILL_RADIAL
	tex.fill_from     = Vector2(0.5, 0.5)
	tex.fill_to       = Vector2(1.0, 0.5)
	tex.width         = 256
	tex.height        = 256

	var x_fractions = [0.125, 0.375, 0.656, 0.906]
	for xf in x_fractions:
		var light           = PointLight2D.new()
		light.position      = Vector2(_p.PHASE_WIDTH * xf, _p.GROUND_Y - 200.0)
		light.color         = light_color
		light.energy        = light_energy
		light.texture       = tex
		light.texture_scale = 4.0
		_p._gp.add_child(light)

		var base_e = light_energy
		var tween  = light.create_tween().set_loops()
		tween.bind_node(light)
		tween.tween_property(light, "energy", base_e * randf_range(0.1, 0.4), randf_range(0.05, 0.15))
		tween.tween_property(light, "energy", base_e, randf_range(0.05, 0.2))
		tween.tween_interval(randf_range(0.3, 2.5))


func spawn_fire_hotspot_lights(_cfg: Dictionary) -> void:
	# Smaller, more localized lights at ground level suggesting lava pools / fire pits.
	# Same radial gradient texture as spawn_flickering_lights but smaller scale.
	var grad = Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(0, 0, 0, 0))
	var tex       := GradientTexture2D.new()
	tex.gradient  = grad
	tex.fill      = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to   = Vector2(1.0, 0.5)
	tex.width     = 128
	tex.height    = 128

	# Three fixed hotspot positions — staggered so they don't align symmetrically.
	var x_fractions : Array = [0.20, 0.52, 0.80]
	var base_e      : float = 2.2  # brighter than flickering_lights (2.0) — direct fire source

	for xf in x_fractions:
		var light           := PointLight2D.new()
		light.color         = Color(1.0, 0.25, 0.0)  # hot orange-red, hotter than the warm flickers
		light.energy        = base_e
		light.texture       = tex
		light.texture_scale = 2.2   # tighter radius — localized source, not ambient fill
		light.position      = Vector2(_p.PHASE_WIDTH * xf, float(_p.GROUND_Y) - 40.0)
		_p._gp.add_child(light)

		# More erratic than spawn_flickering_lights — fire source, not distant glow.
		var tween := light.create_tween().set_loops()
		tween.bind_node(light)
		tween.tween_property(light, "energy", base_e * randf_range(0.05, 0.25), randf_range(0.02, 0.08))
		tween.tween_property(light, "energy", base_e,                            randf_range(0.03, 0.12))
		tween.tween_interval(randf_range(0.04, 0.45))
