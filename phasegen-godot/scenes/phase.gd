extends Node2D
# Asset paths updated: textbox.png moved to assets/ui/

var GROUND_Y: float
const PHASE_WIDTH        = 3200.0
const FOOTSTEP_COOLDOWN  = 0.5
const FOOTSTEP_VOLUME_DB = -12.0

const VIEWPORT_W     = 1404
const VIEWPORT_H     = 936
const GAMEPLAY_SCALE = 0.8


# ------------------------------------------------------------------ #
# Post-processing — each effect independently toggleable for testing
# ------------------------------------------------------------------ #
const ENABLE_GRAIN     = true
const ENABLE_BLUR      = true
const ENABLE_SCANLINES = true

const GRAIN_OPACITY        = 0.05   # 0.04-0.06 — barely perceptible film grain
const FAR_BLUR_RADIUS      = 1.5    # px — far background layer
const MIDDLE_BLUR_RADIUS   = 1.0    # px — mid background layer
const SCANLINE_OPACITY     = 0.05   # 0.04-0.06 — alpha of darkened scanline bands
const VIGNETTE_BRIGHTNESS       = -0.15 # -1.0–1.0 — overall brightness shift on mid+intermediary
const VIGNETTE_CONTRAST         = 1.05  #  0.0–2.0 — contrast multiplier (pivot at 0.5)
const VIGNETTE_EDGE_WIDTH       = 0.08  #  0.0–0.3 — how far inward the wet edge extends (UV fraction)
const VIGNETTE_EDGE_STRENGTH    = 0.6   #  0.0–2.0 — darkness of the wet edge
const VIGNETTE_SATURATION_BOOST = 0.3   #  0.0–1.0 — saturation increase at the edges

# Grain/scanlines render above world sprites and the fog overlay (layer 5) but
# below the player HUD (10), objective manager (11) and notifications (12).
const GRAIN_LAYER    = 6
const SCANLINE_LAYER = 7

# ------------------------------------------------------------------ #
# Atmospheric biome extras — smoke columns (volcanic/corrupted) and
# ground fog (swamp/cave). World-space nodes, so they automatically
# render below the grain/scanlines CanvasLayers above.
# ------------------------------------------------------------------ #
const SMOKE_COUNT       = 10     # 8-12 active particles
const SMOKE_SIZE_MIN    = 150.0  # px, randomized per particle
const SMOKE_SIZE_MAX    = 400.0  # px
const SMOKE_OPACITY_MIN = 0.08
const SMOKE_OPACITY_MAX = 0.18
const SMOKE_SPEED_MIN   = 10.0   # px/s upward drift
const SMOKE_SPEED_MAX   = 30.0   # px/s
const SMOKE_TEX_SIZE    = 128.0  # base radial-gradient texture size, for scale conversion

const FOG_SCROLL_SPEED = 20.0  # px/s leftward drift (15-25 range)
const FOG_OPACITY      = 0.16  # 0.12-0.20

# Corrupted biome's chromatic-aberration glitch was too strong at the shader's
# default (0.006) — reduced to ~20% so it stays a subtle visual tell.
const CORRUPTED_GLITCH_STRENGTH = 0.0012

var _phase_data        : Dictionary  = {}
var _loaded            : bool        = false
var _bg_entries        : Array       = []
var _camera_y          : float       = 0.0
var _phase_right       : float       = 0.0
var _assets_pending    : int         = 0
var _phase_built       : bool        = false
var _loading_overlay   : CanvasLayer = null
var _objective_manager : Node        = null
var _reference_texture : ImageTexture = null
var _intro_canvas      : CanvasLayer = null
var _intro_dismissed   : bool        = false
var _ambience_player      : AudioStreamPlayer = null
var _footstep_player      : AudioStreamPlayer = null
var _footstep_timer       : float = 0.0
var _phase_active         : bool  = false
var _phase_elapsed        : float = 0.0
var _total_damage_received: float = 0.0
var _grain_material       : ShaderMaterial = null
var _grain_time           : float = 0.0
var _fog_tiles            : Array  = []
var _fog_offset           : float  = 0.0
var _gp                   : Node2D = null            # gameplay root inside SubViewport
var _svc                  : SubViewportContainer = null
var _dbg_log_timer        : float = 0.0

# Sub-script nodes
var _parallax : Node = null
var _camera   : Node = null
var _loader   : Node = null
var _bounds   : Node = null
var _hud      : Node = null


func _ready() -> void:
	GROUND_Y = float(VIEWPORT_H) - 20.0
	_setup_viewport()

	_parallax = preload("res://scenes/phase_parallax.gd").new()
	_parallax.name = "PhaseParallax"
	add_child(_parallax)
	_parallax.setup(self)

	_camera = preload("res://scenes/phase_camera.gd").new()
	_camera.name = "PhaseCamera"
	add_child(_camera)
	_camera.setup(self)

	_loader = preload("res://scenes/phase_loading.gd").new()
	_loader.name = "PhaseLoading"
	add_child(_loader)
	_loader.setup(self)

	_bounds = preload("res://scenes/phase_bounds.gd").new()
	_bounds.name = "PhaseBounds"
	add_child(_bounds)
	_bounds.setup(self)

	_hud = preload("res://scenes/phase_hud.gd").new()
	_hud.name = "PhaseHud"
	add_child(_hud)
	_hud.setup(self)

	_show_loading_overlay()
	if _loaded:
		return
	_loaded = true

	var selected_id = ProjectSettings.get_setting("phasegen/selected_phase_id", "")
	if selected_id != "":
		_load_phase(selected_id)
	else:
		CacheManager.get_phases(func(phases):
			if not is_instance_valid(self):
				return
			if phases == null or phases.is_empty():
				push_error("[Phase] Nenhuma fase encontrada")
				return
			_load_phase(phases[0]["id"])
		)


func _setup_viewport() -> void:
	var bg_layer = CanvasLayer.new()
	bg_layer.layer = -1
	add_child(bg_layer)

	var black = ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_layer.add_child(black)

	# SubViewportContainer scales the 1024×768 content to fit the window.
	_svc = SubViewportContainer.new()
	_svc.stretch = false
	bg_layer.add_child(_svc)

	var sv = SubViewport.new()
	sv.size            = Vector2i(VIEWPORT_W, VIEWPORT_H)
	sv.transparent_bg  = true
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_svc.add_child(sv)

	_gp = Node2D.new()
	_gp.name  = "GameplayRoot"
	_gp.scale = Vector2(1.0, 1.0)  # SubViewportContainer.stretch handles display scaling; no extra shrink needed
	sv.add_child(_gp)

	_fit_viewport_container()
	get_tree().root.size_changed.connect(_fit_viewport_container)


func _fit_viewport_container() -> void:
	if not is_instance_valid(_svc):
		return
	var win := get_tree().root.get_visible_rect().size
	var sc   := minf(win.x / float(VIEWPORT_W), win.y / float(VIEWPORT_H))
	_svc.size     = Vector2(VIEWPORT_W, VIEWPORT_H)
	_svc.scale    = Vector2(sc, sc)
	_svc.position = (win - Vector2(VIEWPORT_W, VIEWPORT_H) * sc) / 2.0


# ------------------------------------------------------------------ #
# Forwarders to sub-scripts (public API used by external callers)
# ------------------------------------------------------------------ #
func _show_loading_overlay() -> void:
	_loader.show_loading_overlay()


func _notify_asset_loaded() -> void:
	_loader.notify_asset_loaded()


func _dismiss_loading_overlay() -> void:
	_loader.dismiss_loading_overlay()


func _show_intro_textbox() -> void:
	_loader.show_intro_textbox()


func _build_intro_textbox(speech: String) -> void:
	_loader.build_intro_textbox(speech)


func _start_phase() -> void:
	_loader.start_phase()


func _load_phase(phase_id: String) -> void:
	_loader.load_phase(phase_id)


func _build_phase() -> void:
	_loader.build_phase()


func _apply_camera_limits() -> void:
	_camera.apply_camera_limits()


func _build_background() -> void:
	_parallax.build_background()


func _build_ground() -> void:
	_bounds.build_ground()


func _build_player() -> void:
	_bounds.build_player()


func _build_enemy() -> void:
	_bounds.build_enemy()


func _build_objective_manager() -> void:
	_bounds.build_objective_manager()


func _build_pause_menu() -> void:
	_bounds.build_pause_menu()


func _spawn_biome_particles(biome: String) -> void:
	_bounds.spawn_biome_particles(biome)


func _apply_biome_extras(biome: String) -> void:
	_bounds.apply_biome_extras(biome)


func _apply_biome_environment(biome: String) -> void:
	_bounds.apply_biome_environment(biome)


func _show_result_screen(win: bool) -> void:
	_hud.show_result_screen(win)


func _play_outcome(win: bool) -> void:
	_hud.play_outcome(win)


# ------------------------------------------------------------------ #
# Signal handlers
# ------------------------------------------------------------------ #
func _on_objective_completed() -> void:
	_play_outcome(true)


func _on_objective_failed() -> void:
	_play_outcome(false)


# ------------------------------------------------------------------ #
# Utility methods used by sub-scripts
# ------------------------------------------------------------------ #
func _load_audio_stream(path_no_ext: String) -> AudioStream:
	for ext in ["ogg", "wav", "mp3"]:
		var p = path_no_ext + "." + ext
		if ResourceLoader.exists(p):
			return load(p) as AudioStream
	return null


func _any_character_walking() -> bool:
	if has_meta("player_ref"):
		var player = get_meta("player_ref") as Node2D
		if is_instance_valid(player) and player.has_method("is_walking_on_ground"):
			if player.is_walking_on_ground():
				return true
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(enemy) and enemy.has_method("is_moving_on_ground"):
			if enemy.is_moving_on_ground():
				return true
	return false


func _biome_color(biome: String) -> Color:
	match biome:
		"snow":       return Color(0.7,  0.9,  1.0)
		"desert":     return Color(1.0,  0.8,  0.2)
		"forest":     return Color(0.2,  0.9,  0.3)
		"jungle":     return Color(0.1,  1.0,  0.4)
		"swamp":      return Color(0.4,  0.7,  0.2)
		"cave":       return Color(0.5,  0.4,  0.7)
		"crystal":    return Color(0.63, 0.5,  1.0)
		"volcanic":   return Color(1.0,  0.3,  0.1)
		"graveyard":  return Color(0.6,  0.6,  0.7)
		"ruins":      return Color(0.78, 0.69, 0.56)
		"mechanical": return Color(0.85, 0.9,  0.95)
		"corrupted":  return Color(0.53, 0.0,  1.0)
		_:            return Color(0.0,  1.00, 0.95)


# ------------------------------------------------------------------ #
# Input — delegates intro dismiss to loader
# ------------------------------------------------------------------ #
func _input(event: InputEvent) -> void:
	if _intro_canvas == null or _intro_dismissed:
		return
	if _loader:
		_loader.handle_input(event)


# ------------------------------------------------------------------ #
# Process — delegates all per-frame work to sub-scripts
# ------------------------------------------------------------------ #
func _process(delta: float) -> void:
	if _phase_active:
		_phase_elapsed += delta

	if not has_meta("player_ref"):
		return
	var player = get_meta("player_ref") as Node2D
	if not is_instance_valid(player):
		return

	# Camera update
	_camera.update(player)

	# Clamp all characters to phase bounds
	if _phase_right > 0.0:
		player.position.x = clampf(player.position.x, 0.0, _phase_right)
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if is_instance_valid(enemy):
				enemy.position.x = clampf(enemy.position.x, 0.0, _phase_right)

	# Compute camera screen center for parallax
	var vp    = Vector2(float(VIEWPORT_W), float(VIEWPORT_H))
	var cam_x : float = vp.x / 2.0
	var cam_y : float = vp.y / 2.0
	if has_meta("camera"):
		var cam = get_meta("camera") as Camera2D
		if is_instance_valid(cam):
			var sc = cam.get_screen_center_position()
			cam_x  = sc.x
			cam_y  = sc.y

	var viewport_left : float = cam_x - vp.x / 2.0

	# Parallax + fog + grain update
	_parallax.update(delta, cam_x, cam_y, viewport_left)

	# Footstep audio
	_loader.process_footsteps(delta)
