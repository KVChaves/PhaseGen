extends Node

signal objective_completed
signal objective_failed

# ------------------------------------------------------------------ #
# Constants
# ------------------------------------------------------------------ #
const C_YELLOW = Color(1.00, 0.95, 0.00)
const C_CYAN   = Color(0.00, 1.00, 0.95)
const C_WHITE  = Color(0.90, 0.90, 0.90)
const C_DIM    = Color(0.35, 0.35, 0.45)

const VALID_TYPES = [
	"ELIMINATE_ALL", "ELIMINATE_COUNT", "ELIMINATE_FAST",
	"ELIMINATE_WITHOUT_DAMAGE", "ELIMINATE_BODYTYPE", "LAST_STANDING",
	"SURVIVE_TIME", "SURVIVE_LOW_HP", "SURVIVE_WAVES",
]

const FALLBACK_OBJECTIVE = {
	"type":   "ELIMINATE_ALL",
	"params": {},
}

# ------------------------------------------------------------------ #
# Setup data
# ------------------------------------------------------------------ #
var _objective   : Dictionary = {}
var _type        : String     = "ELIMINATE_ALL"
var _params      : Dictionary = {}
var _enemy_data  : Dictionary = {}
var _spritesheet : Dictionary = {}
var _ground_y    : float      = 0.0

# ------------------------------------------------------------------ #
# Runtime tracking
# ------------------------------------------------------------------ #
var _active            : bool  = false
var _completed         : bool  = false
var _failed_flag       : bool  = false
var _resolved          : bool  = false

var _initial_count     : int   = 0   # enemies alive when start() was called
var _enemies_killed    : int   = 0   # total kills so far this phase

var _elapsed           : float = 0.0 # seconds since start() for timed objectives
var _low_hp_timer      : float = 0.0 # consecutive seconds player was below 20% HP

var _player_took_hit   : bool  = false
var _player_hp_ratio   : float = 1.0 # updated on every took_damage signal
var _player_min_ratio  : float = 1.0 # lowest ratio seen — for LAST_STANDING

# ELIMINATE_COUNT specifics
var _target_count      : int   = 1

# ELIMINATE_BODYTYPE specifics
var _target_body_type  : String = ""
var _bodytype_initial  : int    = 0
var _bodytype_kills    : int    = 0

# SURVIVE_WAVES specifics
var _total_waves       : int   = 2
var _current_wave      : int   = 0
var _wave_kills        : int   = 0
var _enemies_per_wave  : int   = 1

# ------------------------------------------------------------------ #
# HUD nodes
# ------------------------------------------------------------------ #
var _hud_canvas      : CanvasLayer
var _owns_hud_canvas : bool  = false   # true only when we created the canvas ourselves
var _desc_label      : Label
var _progress_label  : Label


# ------------------------------------------------------------------ #
# Public API
# ------------------------------------------------------------------ #
func setup(objective: Dictionary, enemy_data: Dictionary,
		spritesheet: Dictionary, ground_y: float) -> void:
	_enemy_data  = enemy_data  if enemy_data  is Dictionary else {}
	_spritesheet = spritesheet if spritesheet is Dictionary else {}
	_ground_y    = ground_y

	# Validate and normalise objective — never crash on bad data
	if not (objective is Dictionary) or objective.get("type", "") not in VALID_TYPES:
		_objective = FALLBACK_OBJECTIVE.duplicate()
	else:
		_objective = objective.duplicate(true)

	_type   = _objective.get("type",   "ELIMINATE_ALL")
	_params = _objective.get("params", {})

	if not (_params is Dictionary):
		_params = {}


func start() -> void:
	if _active:
		return
	_active = true

	# Build HUD immediately so player reads the objective as gameplay begins
	_build_hud()

	# Snapshot initial enemy count from the scene
	var enemies = get_tree().get_nodes_in_group("enemies")
	_initial_count = enemies.size()

	# Connect enemy signals
	for enemy in enemies:
		if is_instance_valid(enemy) and enemy.has_signal("enemy_died"):
			if not enemy.enemy_died.is_connected(_on_enemy_died):
				enemy.enemy_died.connect(_on_enemy_died)

	# Connect player signals
	var players = get_tree().get_nodes_in_group("player")
	for player in players:
		if not is_instance_valid(player):
			continue
		_player_hp_ratio  = player.get_hp_ratio()
		_player_min_ratio = _player_hp_ratio
		if player.has_signal("took_damage"):
			player.took_damage.connect(_on_player_took_damage)
		if player.has_signal("player_died"):
			player.player_died.connect(_on_player_died)

	# Type-specific initialisation
	match _type:
		"ELIMINATE_COUNT":
			_target_count = max(1, int(_params.get("count", 1)))
			# Spawn extra enemies if the objective asks for more than currently exist
			var extra = _target_count - _initial_count
			for _i in range(extra):
				_spawn_enemy()
			_initial_count = get_tree().get_nodes_in_group("enemies").size()

		"ELIMINATE_BODYTYPE":
			_target_body_type = str(_params.get("body_type", ""))
			for enemy in get_tree().get_nodes_in_group("enemies"):
				if is_instance_valid(enemy) and enemy.has_method("get_body_type") \
						and enemy.get_body_type() == _target_body_type:
					_bodytype_initial += 1
			if _bodytype_initial == 0:
				# No enemies of this type — immediately complete
				_resolve_complete()
				return

		"SURVIVE_WAVES":
			_total_waves      = max(2, int(_params.get("waves", 2)))
			_current_wave     = 1
			_wave_kills       = 0
			_enemies_per_wave = max(1, _initial_count)

	_update_progress()


func is_complete() -> bool:
	return _completed

func is_failed() -> bool:
	return _failed_flag


# ------------------------------------------------------------------ #
# Signal handlers
# ------------------------------------------------------------------ #
func _on_enemy_died(body_type: String) -> void:
	if not _active or _resolved:
		return

	_enemies_killed += 1

	match _type:
		"ELIMINATE_ALL":
			if _enemies_killed >= _initial_count:
				_resolve_complete()

		"ELIMINATE_COUNT":
			if _enemies_killed >= _target_count:
				_resolve_complete()

		"ELIMINATE_FAST":
			if _enemies_killed >= _initial_count:
				var limit = float(_params.get("time_limit", 60))
				if _elapsed <= limit:
					_resolve_complete()
				else:
					_resolve_fail()

		"ELIMINATE_WITHOUT_DAMAGE":
			if _enemies_killed >= _initial_count:
				if _player_took_hit:
					_resolve_fail()
				else:
					_resolve_complete()

		"ELIMINATE_BODYTYPE":
			if body_type == _target_body_type:
				_bodytype_kills += 1
				if _bodytype_kills >= _bodytype_initial:
					_resolve_complete()

		"LAST_STANDING":
			if _enemies_killed >= _initial_count:
				if _player_min_ratio >= 0.30:
					_resolve_complete()
				else:
					_resolve_fail()

		"SURVIVE_WAVES":
			_wave_kills += 1
			if _wave_kills >= _enemies_per_wave:
				_current_wave += 1
				if _current_wave > _total_waves:
					_resolve_complete()
				else:
					_wave_kills = 0
					_spawn_enemy()

	_update_progress()


func _on_player_took_damage(_new_hp: float) -> void:
	if not _active or _resolved:
		return

	var players = get_tree().get_nodes_in_group("player")
	if not players.is_empty() and is_instance_valid(players[0]):
		_player_hp_ratio = players[0].get_hp_ratio()
	else:
		_player_hp_ratio = 0.0
	if _player_hp_ratio < _player_min_ratio:
		_player_min_ratio = _player_hp_ratio

	_player_took_hit = true

	match _type:
		"ELIMINATE_WITHOUT_DAMAGE":
			# Fail immediately on first hit — no need to wait for kill check
			_resolve_fail()

	_update_progress()


func _on_player_died() -> void:
	if not _active or _resolved:
		return

	match _type:
		"SURVIVE_TIME", "SURVIVE_LOW_HP", "SURVIVE_WAVES":
			_resolve_fail()
		_:
			_resolved    = true
			_failed_flag = true
			_save_result("defeat")
			emit_signal("objective_failed")


# ------------------------------------------------------------------ #
# Process — time-based objectives
# ------------------------------------------------------------------ #
func _process(delta: float) -> void:
	if not _active or _resolved:
		return

	_elapsed += delta

	match _type:
		"ELIMINATE_FAST":
			var limit = float(_params.get("time_limit", 60))
			if _elapsed > limit and _enemies_killed < _initial_count:
				_resolve_fail()

		"SURVIVE_TIME":
			var duration = float(_params.get("duration", 60))
			if _elapsed >= duration:
				_resolve_complete()

		"SURVIVE_LOW_HP":
			var duration = float(_params.get("duration", 15))
			if _player_hp_ratio < 0.20:
				_low_hp_timer += delta
				if _low_hp_timer >= duration:
					_resolve_complete()
			else:
				_low_hp_timer = 0.0  # reset if HP goes above threshold

	_update_progress()


# ------------------------------------------------------------------ #
# Resolution
# ------------------------------------------------------------------ #
func _resolve_complete() -> void:
	if _resolved:
		return
	_resolved  = true
	_completed = true
	_save_result("victory")
	emit_signal("objective_completed")


func _resolve_fail() -> void:
	if _resolved:
		return
	_resolved    = true
	_failed_flag = true
	_save_result("defeat")
	emit_signal("objective_failed")


func _save_result(result: String) -> void:
	var phase_id  = ProjectSettings.get_setting("phasegen/selected_phase_id", "")
	if phase_id == "":
		return
	var file_path = "user://history.json"
	if not FileAccess.file_exists(file_path):
		return
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_warning("[ObjectiveManager] Não foi possível ler histórico")
		return
	var json = JSON.new()
	json.parse(file.get_as_text())
	file.close()
	if not json.data is Array:
		return
	var now     = Time.get_datetime_string_from_system()
	var history = json.data.duplicate()
	for i in range(history.size() - 1, -1, -1):
		var entry = history[i]
		if entry is Dictionary and entry.get("id", "") == phase_id:
			history[i] = entry.duplicate()
			history[i]["result"]    = result
			history[i]["played_at"] = now
			break
		elif entry is String and entry == phase_id:
			history[i] = {"id": phase_id, "result": result, "played_at": now}
			break
	var write_file = FileAccess.open(file_path, FileAccess.WRITE)
	if write_file == null:
		push_warning("[ObjectiveManager] Não foi possível escrever histórico")
		return
	write_file.store_string(JSON.stringify(history))
	write_file.close()


# ------------------------------------------------------------------ #
# Enemy spawning (for ELIMINATE_COUNT extras and SURVIVE_WAVES)
# ------------------------------------------------------------------ #
func _spawn_enemy() -> void:
	var phase = get_parent()
	if not is_instance_valid(phase):
		return

	var enemy_scene = load("res://scenes/enemy.tscn") as PackedScene
	if enemy_scene == null:
		push_error("[ObjectiveManager] enemy.tscn não encontrada")
		return

	var enemy      = enemy_scene.instantiate()
	enemy.z_index  = 10
	# Spawn away from player start (x=150) on a random position in the level
	enemy.position = Vector2(randf_range(800.0, 2400.0), _ground_y)
	phase.add_child(enemy)

	if _spritesheet and _enemy_data:
		enemy.setup(_spritesheet, _enemy_data)

	if enemy.has_signal("enemy_died"):
		enemy.enemy_died.connect(_on_enemy_died)

	# Immediately active since the phase is already running
	enemy.unfreeze()


# ------------------------------------------------------------------ #
# HUD
# ------------------------------------------------------------------ #
func _canonical_desc() -> String:
	match _type:
		"ELIMINATE_ALL":
			return "Derrote todos os inimigos"
		"ELIMINATE_COUNT":
			return "Derrote %d inimigos" % max(1, int(_params.get("count", 1)))
		"ELIMINATE_FAST":
			return "Derrote todos antes do tempo acabar"
		"ELIMINATE_WITHOUT_DAMAGE":
			return "Derrote todos sem tomar dano"
		"ELIMINATE_BODYTYPE":
			return "Derrote os inimigos do tipo [%s]" % str(_params.get("body_type", "?"))
		"LAST_STANDING":
			return "Vença mantendo pelo menos 30% de HP"
		"SURVIVE_TIME":
			return "Sobreviva por %ds" % int(_params.get("duration", 60))
		"SURVIVE_LOW_HP":
			return "Sobreviva com HP crítico por %ds" % int(_params.get("duration", 15))
		"SURVIVE_WAVES":
			return "Sobreviva por %d ondas" % max(2, int(_params.get("waves", 2)))
		_:
			return "Cumpra o objetivo"


func _build_hud() -> void:
	# Prefer the player's existing hud_canvas so the objective labels share the
	# same fading panel that player.gd already created behind the health bar.
	var bar_left  : float = 12.0
	var bar_right : float = 200.0
	var obj_top   : float = 60.0
	var target_canvas : CanvasLayer = null
	var players = get_tree().get_nodes_in_group("player")
	if not players.is_empty() and is_instance_valid(players[0]):
		var p = players[0]
		if p.hud_bar_right > p.hud_bar_left:
			bar_left  = p.hud_bar_left
			bar_right = p.hud_bar_right
			obj_top   = p.hud_bar_bottom + 4.0
		if is_instance_valid(p.hud_canvas):
			target_canvas = p.hud_canvas

	if target_canvas == null:
		_hud_canvas       = CanvasLayer.new()
		_hud_canvas.layer = 10
		get_parent().add_child(_hud_canvas)
		_owns_hud_canvas  = true
		target_canvas     = _hud_canvas
	else:
		_hud_canvas      = target_canvas
		_owns_hud_canvas = false

	const OBJ_HEIGHT : float = 56.0   # 45 + 25% — enlarged with the health bar block
	var obj_bottom := obj_top + OBJ_HEIGHT

	# Objective description
	_desc_label = Label.new()
	_desc_label.text = _canonical_desc()
	_desc_label.add_theme_font_size_override("font_size", 11)
	_desc_label.add_theme_color_override("font_color", C_YELLOW)
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desc_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_desc_label.autowrap_mode         = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.mouse_filter          = Control.MOUSE_FILTER_IGNORE
	_desc_label.anchor_left  = 0.0; _desc_label.anchor_top    = 0.0
	_desc_label.anchor_right = 0.0; _desc_label.anchor_bottom = 0.0
	_desc_label.offset_left  = bar_left;  _desc_label.offset_top    = obj_top
	_desc_label.offset_right = bar_right; _desc_label.offset_bottom = obj_top + 32.0
	target_canvas.add_child(_desc_label)

	# Progress indicator
	_progress_label = Label.new()
	_progress_label.add_theme_font_size_override("font_size", 10)
	_progress_label.add_theme_color_override("font_color", C_CYAN)
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress_label.mouse_filter          = Control.MOUSE_FILTER_IGNORE
	_progress_label.anchor_left  = 0.0; _progress_label.anchor_top    = 0.0
	_progress_label.anchor_right = 0.0; _progress_label.anchor_bottom = 0.0
	_progress_label.offset_left  = bar_left;  _progress_label.offset_top    = obj_top + 33.0
	_progress_label.offset_right = bar_right; _progress_label.offset_bottom = obj_bottom - 2.0
	target_canvas.add_child(_progress_label)


func _update_progress() -> void:
	if not is_instance_valid(_progress_label):
		return

	var text := ""

	match _type:
		"ELIMINATE_ALL":
			text = "Inimigos derrotados: %d / %d" % [_enemies_killed, _initial_count]

		"ELIMINATE_COUNT":
			text = "Eliminados: %d / %d" % [_enemies_killed, _target_count]

		"ELIMINATE_FAST":
			var limit = int(_params.get("time_limit", 60))
			var left  = max(0, limit - int(_elapsed))
			text = "Mortos: %d / %d  |  Tempo restante: %ds" % [_enemies_killed, _initial_count, left]

		"ELIMINATE_WITHOUT_DAMAGE":
			var status = "SEM DANO ✓" if not _player_took_hit else "DANO RECEBIDO ✗"
			text = "%s  |  Mortos: %d / %d" % [status, _enemies_killed, _initial_count]

		"ELIMINATE_BODYTYPE":
			text = "Corpo [%s] eliminados: %d / %d" % [_target_body_type, _bodytype_kills, _bodytype_initial]

		"LAST_STANDING":
			var pct = int(_player_min_ratio * 100)
			text = "HP mínimo: %d%%  |  Mortos: %d / %d" % [pct, _enemies_killed, _initial_count]

		"SURVIVE_TIME":
			var duration = int(_params.get("duration", 60))
			var elapsed  = int(_elapsed)
			text = "Sobrevivência: %ds / %ds" % [elapsed, duration]

		"SURVIVE_LOW_HP":
			var duration = int(_params.get("duration", 15))
			var timer    = int(_low_hp_timer)
			text = "Tempo em baixo HP: %ds / %ds" % [timer, duration]

		"SURVIVE_WAVES":
			text = "Onda %d / %d" % [_current_wave, _total_waves]

	_progress_label.text = text


func _exit_tree() -> void:
	if _owns_hud_canvas and is_instance_valid(_hud_canvas):
		_hud_canvas.queue_free()
	if not get_tree():
		return
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(enemy) and enemy.has_signal("enemy_died"):
			if enemy.enemy_died.is_connected(_on_enemy_died):
				enemy.enemy_died.disconnect(_on_enemy_died)
	for player in get_tree().get_nodes_in_group("player"):
		if not is_instance_valid(player):
			continue
		if player.has_signal("took_damage") and player.took_damage.is_connected(_on_player_took_damage):
			player.took_damage.disconnect(_on_player_took_damage)
		if player.has_signal("player_died") and player.player_died.is_connected(_on_player_died):
			player.player_died.disconnect(_on_player_died)
