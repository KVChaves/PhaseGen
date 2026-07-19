extends CharacterBody2D
# Asset paths updated: lifebar.png moved from assets/visual/ to assets/ui/

signal enemy_died(body_type: String)

# ------------------------------------------------------------------ #
# State machine
# ------------------------------------------------------------------ #
enum State { IDLE, CHASE, ATTACK, HURT, DEAD }

# ------------------------------------------------------------------ #
# Constants
# ------------------------------------------------------------------ #
const GRAVITY         = 980.0
const FRAME_SIZE      = 300.0
const KNOCKBACK_FORCE = 320.0
const KNOCKBACK_DECAY = 12.0

# Collision half-width is 75 px each side; 65 px overlap → min distance = 85 px.
const OVERLAP_MIN     = 85.0
const PUSH_STRENGTH   = 400.0

const DETECT_RANGE    = 4000.0  # start chasing (covers the full 3200 px map)
const CHASE_STOP      = 4500.0  # never give up mid-map
const ATTACK_RANGE          = 110.0  # must be this close to trigger an attack swing
const HIT_OVERLAP_THRESHOLD = 0.35   # fraction of attacker sprite area that must overlap target
const ATTACK_DURATION       = 0.30    # faster swing so player can't outrun the damage check
const ATTACK_COOLDOWN = 1.5     # minimum gap between attacks
const HURT_DURATION   = 0.45    # seconds spent in HURT state

# ------------------------------------------------------------------ #
# Stats (set by _apply_body_type)
# ------------------------------------------------------------------ #
var max_hp     : float = 100.0
var current_hp : float = 100.0
var damage     : float = 100.0

# ------------------------------------------------------------------ #
# Internal state
# ------------------------------------------------------------------ #
var _body_type     : String = "balanced"
var _move_speed    : float = 80.0
var _knockback     : float = 0.0
var _dead          : bool  = false
var _frozen        : bool  = true   # held until the intro textbox is dismissed
var _sq_tween      : Tween

var _state         : State = State.IDLE
var _state_timer   : float = 0.0
var _attack_timer  : float = 0.0
var _attack_landed : bool  = false
var _player_ref    : Node2D = null

@onready var _sprite    : AnimatedSprite2D = $AnimatedSprite2D
@onready var _collision : CollisionShape2D = $CollisionShape2D

var _lifebar    : Sprite2D
var _walk_anim  : String = "run"


# ------------------------------------------------------------------ #
# Setup — called by phase.gd after add_child
# ------------------------------------------------------------------ #
func setup(spritesheet: Dictionary, enemy_data: Dictionary) -> void:
	add_to_group("enemies")

	collision_layer = 4   # layer 4 = enemy body (not player layer 2)
	collision_mask  = 1   # collides with ground/walls (layer 1) only

	var shape           = RectangleShape2D.new()
	shape.size          = Vector2(150.0, 150.0)
	_collision.shape    = shape
	_collision.position = Vector2(0, -shape.size.y / 2.0)

	_body_type = enemy_data.get("body_type", "balanced")
	var movement_type := str(enemy_data.get("movement_type", "normal"))
	var base_speed    := 130.0 if movement_type == "brutal" else 100.0
	_apply_body_type(_body_type, base_speed)
	_build_lifebar()

	var url = spritesheet.get("image_url", "")
	if url == "":
		push_error("[Enemy] image_url vazio")
		return

	AssetLoader.load_texture(url, func(texture):
		if not is_instance_valid(self):
			return
		if texture != null:
			_setup_animation(texture, spritesheet)
		else:
			push_error("[Enemy] Falha ao carregar spritesheet")
		# Walk up the tree — the enemy may be a grandchild of the Phase node
		# (e.g. parented to _gp inside a SubViewport) so check each ancestor.
		var par = get_parent()
		while is_instance_valid(par) and not par.has_method("_notify_asset_loaded"):
			par = par.get_parent()
		if is_instance_valid(par):
			par._notify_asset_loaded()
	)


# ------------------------------------------------------------------ #
# Body-type stat multipliers
# ------------------------------------------------------------------ #
func _apply_body_type(body_type: String, base_speed: float) -> void:
	const BASE_HP  = 100.0
	const BASE_DMG = 10.0
	var hp_mult    : float
	var dmg_mult   : float
	var speed_mult : float

	match body_type:
		"heavy":
			hp_mult = 1.3; dmg_mult = 1.0; speed_mult = 0.7
		"balanced":
			hp_mult = 1.0; dmg_mult = 1.5; speed_mult = 1.0
		"light":
			hp_mult = 0.8; dmg_mult = 0.8; speed_mult = 1.4
		_:
			hp_mult = 1.0; dmg_mult = 1.0; speed_mult = 1.0

	max_hp      = BASE_HP  * hp_mult
	current_hp  = max_hp
	damage      = BASE_DMG * dmg_mult
	_move_speed = base_speed * speed_mult


# ------------------------------------------------------------------ #
# Lifebar
# ------------------------------------------------------------------ #
func _build_lifebar() -> void:
	var tex = load("res://assets/ui/lifebar.png") as Texture2D
	if tex == null:
		push_warning("[Enemy] lifebar.png não encontrada")
		return

	_lifebar          = Sprite2D.new()
	_lifebar.texture  = tex
	_lifebar.hframes  = 12
	_lifebar.vframes  = 1
	_lifebar.frame    = 0
	_lifebar.scale    = Vector2(3.0, 3.0)
	_lifebar.position = Vector2(0, -370)
	add_child(_lifebar)


func _update_lifebar() -> void:
	if _lifebar == null:
		return
	var ratio = clamp(current_hp / max_hp, 0.0, 1.0)
	_lifebar.frame = int((1.0 - ratio) * 11.0)


# ------------------------------------------------------------------ #
# Hit reception
# ------------------------------------------------------------------ #
func take_damage(amount: float, attacker_pos: Vector2) -> void:
	if _dead:
		return

	current_hp -= amount
	_update_lifebar()
	_play_hit_squash()
	Audio.play_hit()

	var dir = sign(global_position.x - attacker_pos.x)
	if dir == 0:
		dir = 1.0
	_knockback = dir * KNOCKBACK_FORCE

	if current_hp <= 0:
		_die()
		return

	_set_state(State.HURT)


func _play_hit_squash() -> void:
	if _sq_tween:
		_sq_tween.kill()
	_sq_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.4, 0.6), 0.06)
	_sq_tween.tween_property(_sprite, "scale", Vector2(0.8, 1.3), 0.08)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.0, 1.0), 0.12)


func _die() -> void:
	_dead = true
	enemy_died.emit(_body_type)
	_set_state(State.DEAD)
	_collision.set_deferred("disabled", true)
	if _sq_tween:
		_sq_tween.kill()
	var t = create_tween().set_trans(Tween.TRANS_SINE)
	t.tween_property(_sprite,  "scale",    Vector2(1.5, 0.1),  0.18)
	t.tween_property(self,     "modulate", Color(1, 1, 1, 0),  0.25)
	t.tween_callback(queue_free)


# ------------------------------------------------------------------ #
# State machine
# ------------------------------------------------------------------ #
func _set_state(new_state: State) -> void:
	_state = new_state
	match new_state:
		State.ATTACK:
			_state_timer   = ATTACK_DURATION
			_attack_landed = false
			if _sprite.sprite_frames and _sprite.sprite_frames.has_animation("attack"):
				_sprite.play("attack")
			# Brief bright flash to signal the swing — kill any pending squash first.
			modulate = Color(1.4, 1.1, 1.1)
			if _sq_tween:
				_sq_tween.kill()
			_sq_tween = create_tween()
			_sq_tween.tween_property(self, "modulate", Color(1, 1, 1), 0.15)
		State.HURT:
			_state_timer = HURT_DURATION
			if _sprite.sprite_frames:
				_sprite.play(_walk_anim)
		State.IDLE, State.CHASE:
			if _sprite.sprite_frames:
				_sprite.play(_walk_anim)


func _update_ai(delta: float, player_dist: float, player_dir: float) -> void:
	_state_timer  = max(0.0, _state_timer  - delta)
	_attack_timer = max(0.0, _attack_timer - delta)

	match _state:
		State.IDLE:
			if player_dist < DETECT_RANGE:
				_set_state(State.CHASE)

		State.CHASE:
			if player_dist > CHASE_STOP:
				_set_state(State.IDLE)
			elif player_dist <= ATTACK_RANGE and _attack_timer <= 0.0:
				_set_state(State.ATTACK)

		State.ATTACK:
			if _state_timer <= 0.0:
				# Land the hit at the end of the swing
				if not _attack_landed and is_instance_valid(_player_ref):
					_attack_landed = true
					if _player_ref.has_method("take_damage") and _player_ref.has_method("get_sprite_rect"):
						var my_rect     : Rect2 = get_sprite_rect()
						var target_rect : Rect2 = _player_ref.get_sprite_rect()
						var overlap     : Rect2 = my_rect.intersection(target_rect)
						var overlap_area: float = overlap.size.x * overlap.size.y
						if overlap_area >= my_rect.size.x * my_rect.size.y * HIT_OVERLAP_THRESHOLD:
							_player_ref.take_damage(damage, global_position)
				_attack_timer = ATTACK_COOLDOWN
				_set_state(State.CHASE)

		State.HURT:
			if _state_timer <= 0.0:
				_set_state(State.CHASE)


# ------------------------------------------------------------------ #
# Animation
# ------------------------------------------------------------------ #
func _setup_animation(texture: ImageTexture, data: Dictionary) -> void:
	var h_frames = int(texture.get_width()  / FRAME_SIZE)
	var v_frames = int(texture.get_height() / FRAME_SIZE)
	_walk_anim   = data.get("animation_name", "run")

	var frames = SpriteFrames.new()
	var fw = int(FRAME_SIZE)
	var fh = int(FRAME_SIZE)

	# Row 0 — walk/run (looping)
	frames.add_animation(_walk_anim)
	frames.set_animation_loop(_walk_anim, true)
	frames.set_animation_speed(_walk_anim, 8)
	for col in range(h_frames):
		var atlas    = AtlasTexture.new()
		atlas.atlas  = texture
		atlas.region = Rect2(col * fw, 0, fw, fh)
		frames.add_frame(_walk_anim, atlas)

	# Idle — static first frame of the walk row, held while frozen
	frames.add_animation("idle")
	frames.set_animation_loop("idle", true)
	var idle_atlas    = AtlasTexture.new()
	idle_atlas.atlas  = texture
	idle_atlas.region = Rect2(0, 0, fw, fh)
	frames.add_frame("idle", idle_atlas)

	# Row 1 — attack (non-looping, speed timed to ATTACK_DURATION)
	if v_frames >= 2:
		frames.add_animation("attack")
		frames.set_animation_loop("attack", false)
		frames.set_animation_speed("attack", float(h_frames) / ATTACK_DURATION)
		for col in range(h_frames):
			var atlas    = AtlasTexture.new()
			atlas.atlas  = texture
			atlas.region = Rect2(col * fw, fh, fw, fh)
			frames.add_frame("attack", atlas)

	_sprite.sprite_frames = frames
	_sprite.play("idle" if _frozen else _walk_anim)
	_sprite.position.y = -FRAME_SIZE / 2.0

	var _edge_shader := load("res://assets/visual/shaders/edge_blur.gdshader") as Shader
	if _edge_shader != null:
		var _edge_mat := ShaderMaterial.new()
		_edge_mat.shader = _edge_shader
		_edge_mat.set_shader_parameter("blur_radius", 0.8)
		_sprite.material = _edge_mat


func get_sprite_rect() -> Rect2:
	var center := _sprite.global_position
	var half_w := FRAME_SIZE * 0.5 * _sprite.scale.x
	var half_h := FRAME_SIZE * 0.5 * _sprite.scale.y
	return Rect2(center.x - half_w, center.y - half_h, half_w * 2.0, half_h * 2.0)


func unfreeze() -> void:
	_frozen = false
	if _sprite.sprite_frames and _sprite.sprite_frames.has_animation(_walk_anim):
		_sprite.play(_walk_anim)


func get_body_type() -> String:
	return _body_type


func is_moving_on_ground() -> bool:
	return is_on_floor() and _state == State.CHASE and not _frozen and not _dead


# ------------------------------------------------------------------ #
# Physics
# ------------------------------------------------------------------ #
func _physics_process(delta: float) -> void:
	if _frozen or _dead:
		return

	# Lazily acquire the player reference from the phase scene's meta.
	if not is_instance_valid(_player_ref):
		var parent = get_parent()
		if parent and parent.has_meta("player_ref"):
			_player_ref = parent.get_meta("player_ref")

	# Gather player direction data.
	# Euclidean distance ensures an airborne player (y far away) won't trigger melee.
	var player_dist : float = INF
	var player_dir  : float = 0.0
	if is_instance_valid(_player_ref):
		var diff    = _player_ref.global_position - global_position
		player_dist = diff.length()
		player_dir  = sign(diff.x)
		# Sprite faces left by default — flip when player is to the right.
		_sprite.flip_h = diff.x > 0

	_update_ai(delta, player_dist, player_dir)

	# Gravity
	if not is_on_floor():
		velocity.y += GRAVITY * delta
	else:
		velocity.y = 0.0

	# Soft overlap push — horizontal axis only, and only when both characters
	# are at similar heights (skips when the player is airborne above the enemy).
	var push_vel : float = 0.0
	if is_instance_valid(_player_ref):
		var dx = global_position.x - _player_ref.global_position.x
		var dy = abs(global_position.y - _player_ref.global_position.y)
		var dist = abs(dx)
		if dist < OVERLAP_MIN and dist > 0.5 and dy < 160.0:
			push_vel = sign(dx) * (OVERLAP_MIN - dist) / OVERLAP_MIN * PUSH_STRENGTH

	# Apply knockback decay.
	_knockback = lerpf(_knockback, 0.0, KNOCKBACK_DECAY * delta)

	# Horizontal velocity by state.
	match _state:
		State.IDLE:
			velocity.x = push_vel
		State.CHASE:
			velocity.x = _move_speed * player_dir + _knockback + push_vel
		State.ATTACK, State.HURT:
			velocity.x = _knockback + push_vel

	move_and_slide()
