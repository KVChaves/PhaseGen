extends CharacterBody2D
# Asset paths updated: player.png → assets/visual/sprites/player/, player_lifebar.png → assets/ui/

signal took_damage(new_hp: float)
signal player_died
signal damage_received(amount: float)

const SPEED            = 300.0
const JUMP_FORCE       = -820.0
const GRAVITY          = 980.0
const FRAME_SIZE       = 300.0
const DAMAGE           = 12.0
const OVERLAP_MIN      = 85.0
const PUSH_STRENGTH    = 400.0
const KNOCKBACK_FORCE       = 320.0
const KNOCKBACK_DECAY       = 12.0
const HIT_OVERLAP_THRESHOLD = 0.35  # fraction of attacker sprite area that must overlap target

var max_hp      : float = 100.0
var current_hp  : float = 100.0

var _was_on_floor   : bool  = false
var _attacking      : bool  = false
var _hit_this_swing : bool  = false
var _dead           : bool  = false
var _frozen         : bool  = true   # held until the intro textbox is dismissed
var _knockback      : float = 0.0
var _sq_tween       : Tween

@onready var _sprite    : AnimatedSprite2D = $AnimatedSprite2D
@onready var _collision : CollisionShape2D = $CollisionShape2D

var _hitbox       : Area2D
var _hitbox_shape : CollisionShape2D
var _hurtbox      : Area2D
var _lifebar_bg         : TextureRect = null
var _lifebar_clip       : Control     = null
var _lifebar_fill       : TextureRect = null
var _lifebar_full_width : float       = 0.0
var hud_bar_left        : float       = 0.0
var hud_bar_right       : float       = 0.0
var hud_bar_bottom      : float       = 0.0
var hud_canvas    : CanvasLayer   # public — objective_manager adds its labels here


func _ready() -> void:
	add_to_group("player")
	collision_layer = 2   # layer 2 = player body
	collision_mask  = 1   # collides with ground/walls (layer 1) only

	var shape           = RectangleShape2D.new()
	shape.size          = Vector2(150.0, 150.0)
	_collision.shape    = shape
	_collision.position = Vector2(0, -shape.size.y / 2.0)

	var texture = load("res://assets/visual/sprites/player/player.png") as Texture2D
	if texture != null:
		_setup_animation(texture)
	else:
		_setup_placeholder()

	# Start the phase facing right (flip_h = true = right, per the hitbox side logic).
	_sprite.flip_h = true

	_sprite.animation_finished.connect(_on_animation_finished)
	_build_hitbox()
	_build_hurtbox()
	_build_hud()


# ------------------------------------------------------------------ #
# HUD
# ------------------------------------------------------------------ #
func _build_hud() -> void:
	var bg_tex   = load("res://assets/ui/no_health_bar.png") as Texture2D
	var fill_tex = load("res://assets/ui/health_bar.png")    as Texture2D
	if bg_tex == null:
		push_warning("[Player] no_health_bar.png não encontrada")
		return
	if fill_tex == null:
		push_warning("[Player] health_bar.png não encontrada")
		return

	hud_canvas       = CanvasLayer.new()
	hud_canvas.layer = 10
	get_parent().add_child(hud_canvas)

	var hud_root          = Control.new()
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_canvas.add_child(hud_root)

	const BAR_SCALE  : float = 2.625  # 2.1 + 25% — health bar + objective block enlarged
	const MARGIN     : float = 12.0
	const OBJ_HEIGHT : float = 56.0   # space reserved below bar for objective_manager labels (45 + 25%)
	var bar_w : float = float(bg_tex.get_width())  * BAR_SCALE
	var bar_h : float = float(bg_tex.get_height()) * BAR_SCALE
	_lifebar_full_width = bar_w
	hud_bar_left   = MARGIN
	hud_bar_right  = MARGIN + bar_w
	hud_bar_bottom = MARGIN + bar_h

	# Unified fading panel — covers health bar + objective area with soft edge vignette
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 bg_color : source_color = vec4(0.04, 0.04, 0.10, 0.82);
uniform float edge_fade = 0.03;
void fragment() {
    float ax = smoothstep(0.0, edge_fade, UV.x) * smoothstep(1.0, 1.0 - edge_fade, UV.x);
    float ay = smoothstep(0.0, edge_fade, UV.y)  * smoothstep(1.0, 1.0 - edge_fade, UV.y);
    COLOR = vec4(bg_color.rgb, bg_color.a * ax * ay);
}
"""
	var sh_mat := ShaderMaterial.new()
	sh_mat.shader = sh

	var panel          = ColorRect.new()
	panel.color        = Color.WHITE
	panel.material     = sh_mat
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left   = 0.0; panel.anchor_top    = 0.0
	panel.anchor_right  = 0.0; panel.anchor_bottom = 0.0
	panel.offset_left   = MARGIN - 10.0
	panel.offset_top    = MARGIN - 10.0
	panel.offset_right  = MARGIN + bar_w + 10.0
	panel.offset_bottom = MARGIN + bar_h + 4.0 + OBJ_HEIGHT + 10.0
	hud_root.add_child(panel)

	# Background bar — static, always at full width
	_lifebar_bg              = TextureRect.new()
	_lifebar_bg.texture      = bg_tex
	_lifebar_bg.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
	_lifebar_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_lifebar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lifebar_bg.anchor_left   = 0.0; _lifebar_bg.anchor_top    = 0.0
	_lifebar_bg.anchor_right  = 0.0; _lifebar_bg.anchor_bottom = 0.0
	_lifebar_bg.offset_left   = MARGIN;         _lifebar_bg.offset_top    = MARGIN
	_lifebar_bg.offset_right  = MARGIN + bar_w; _lifebar_bg.offset_bottom = MARGIN + bar_h
	hud_root.add_child(_lifebar_bg)

	# Clip container — offset_right shrinks as HP drops
	_lifebar_clip               = Control.new()
	_lifebar_clip.clip_contents = true
	_lifebar_clip.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	_lifebar_clip.anchor_left   = 0.0; _lifebar_clip.anchor_top    = 0.0
	_lifebar_clip.anchor_right  = 0.0; _lifebar_clip.anchor_bottom = 0.0
	_lifebar_clip.offset_left   = MARGIN;         _lifebar_clip.offset_top    = MARGIN
	_lifebar_clip.offset_right  = MARGIN + bar_w; _lifebar_clip.offset_bottom = MARGIN + bar_h
	hud_root.add_child(_lifebar_clip)

	# Fill — full width inside clip; clipping does the masking
	_lifebar_fill              = TextureRect.new()
	_lifebar_fill.texture      = fill_tex
	_lifebar_fill.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
	_lifebar_fill.stretch_mode = TextureRect.STRETCH_SCALE
	_lifebar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lifebar_fill.anchor_left   = 0.0;   _lifebar_fill.anchor_top    = 0.0
	_lifebar_fill.anchor_right  = 0.0;   _lifebar_fill.anchor_bottom = 0.0
	_lifebar_fill.offset_left   = 0.0;   _lifebar_fill.offset_top    = 0.0
	_lifebar_fill.offset_right  = bar_w; _lifebar_fill.offset_bottom = bar_h
	_lifebar_clip.add_child(_lifebar_fill)

	_update_lifebar()


func get_hp_ratio() -> float:
	return current_hp / max(1.0, max_hp)


func is_walking_on_ground() -> bool:
	return is_on_floor() and abs(velocity.x) > 10.0 and not _attacking and not _dead


func unfreeze() -> void:
	_frozen = false


func _exit_tree() -> void:
	if is_instance_valid(hud_canvas):
		hud_canvas.queue_free()


func _update_lifebar() -> void:
	if _lifebar_clip == null:
		return
	var ratio = clamp(current_hp / max_hp, 0.0, 1.0)
	_lifebar_clip.offset_right = _lifebar_clip.offset_left + _lifebar_full_width * ratio


# ------------------------------------------------------------------ #
# Damage & death
# ------------------------------------------------------------------ #
func take_damage(amount: float, from_pos: Vector2) -> void:
	if _dead:
		return
	var actual_damage: float = min(amount, current_hp)
	damage_received.emit(actual_damage)
	current_hp = max(0.0, current_hp - amount)
	took_damage.emit(current_hp)
	_update_lifebar()
	_play_hit_squash()
	Audio.play_hit()
	var dir = sign(global_position.x - from_pos.x)
	if dir == 0:
		dir = 1.0
	_knockback = dir * KNOCKBACK_FORCE
	if current_hp <= 0.0:
		_die()


func _play_hit_squash() -> void:
	if _sq_tween:
		_sq_tween.kill()
	_sq_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.4, 0.6), 0.06)
	_sq_tween.tween_property(_sprite, "scale", Vector2(0.8, 1.3), 0.08)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.0, 1.0), 0.12)


func _die() -> void:
	_dead = true
	player_died.emit()
	set_physics_process(false)
	_collision.set_deferred("disabled", true)
	var t = create_tween().set_trans(Tween.TRANS_SINE)
	t.tween_property(_sprite, "modulate", Color(1.0, 0.3, 0.3, 0.0), 0.7)


# ------------------------------------------------------------------ #
# Animation setup
# ------------------------------------------------------------------ #
func _setup_animation(texture: Texture2D) -> void:
	var h = int(texture.get_width() / FRAME_SIZE)
	var frames = SpriteFrames.new()

	_add_row(frames, "walk", texture, 0, h, true, 8)

	frames.add_animation("idle")
	frames.set_animation_loop("idle", true)
	frames.set_animation_speed("idle", 2)
	_add_frame(frames, "idle", texture, 0, 0)
	_add_frame(frames, "idle", texture, 1, 0)

	frames.add_animation("jump")
	frames.set_animation_loop("jump", false)
	frames.set_animation_speed("jump", 1)
	_add_frame(frames, "jump", texture, 0, 1)

	_add_row(frames, "attack", texture, 1, h, false, 10)

	_sprite.sprite_frames = frames
	_sprite.play("idle")
	_sprite.position.y = -FRAME_SIZE / 2.0

	var _edge_shader := load("res://assets/visual/shaders/edge_blur.gdshader") as Shader
	if _edge_shader != null:
		var _edge_mat := ShaderMaterial.new()
		_edge_mat.shader = _edge_shader
		_edge_mat.set_shader_parameter("blur_radius", 0.8)
		_sprite.material = _edge_mat


func _add_row(frames: SpriteFrames, anim: String, tex: Texture2D,
		row: int, cols: int, loop: bool, fps: float) -> void:
	frames.add_animation(anim)
	frames.set_animation_loop(anim, loop)
	frames.set_animation_speed(anim, fps)
	for col in range(cols):
		_add_frame(frames, anim, tex, row, col)


func _add_frame(frames: SpriteFrames, anim: String, tex: Texture2D,
		row: int, col: int) -> void:
	var atlas        = AtlasTexture.new()
	atlas.atlas      = tex
	atlas.region     = Rect2(col * FRAME_SIZE, row * FRAME_SIZE, FRAME_SIZE, FRAME_SIZE)
	frames.add_frame(anim, atlas)


func _setup_placeholder() -> void:
	var image = Image.create(64, 128, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.6, 1.0))
	var tex   = ImageTexture.create_from_image(image)

	var frames = SpriteFrames.new()
	var atlas  = AtlasTexture.new()
	atlas.atlas  = tex
	atlas.region = Rect2(0, 0, 64, 128)
	for anim in ["walk", "idle", "jump", "attack"]:
		frames.add_animation(anim)
		frames.add_frame(anim, atlas)

	_sprite.sprite_frames = frames
	_sprite.play("idle")
	_sprite.position = Vector2(-32, -128)


# ------------------------------------------------------------------ #
# Hitbox
# ------------------------------------------------------------------ #
func _build_hitbox() -> void:
	_hitbox = Area2D.new()
	_hitbox.collision_layer = 0
	_hitbox.collision_mask  = 4  # detects enemy bodies (layer 4)
	_hitbox.monitoring      = false

	_hitbox_shape = CollisionShape2D.new()
	var rect      = RectangleShape2D.new()
	rect.size     = Vector2(100.0, 200.0)
	_hitbox_shape.shape    = rect
	_hitbox_shape.position = Vector2(90.0, -75.0)
	_hitbox.add_child(_hitbox_shape)
	add_child(_hitbox)

	_hitbox.body_entered.connect(_on_hitbox_body_entered)


func _build_hurtbox() -> void:
	_hurtbox = Area2D.new()
	_hurtbox.collision_layer = 8  # dedicated hurtbox layer (separate from enemy body layer 4)
	_hurtbox.collision_mask  = 0
	_hurtbox.monitoring      = false
	_hurtbox.monitorable     = true

	var shape = CollisionShape2D.new()
	var rect  = RectangleShape2D.new()
	rect.size      = Vector2(150.0, 150.0)
	shape.shape    = rect
	shape.position = Vector2(0.0, -75.0)
	_hurtbox.add_child(shape)
	add_child(_hurtbox)


func _activate_hitbox() -> void:
	var side = -1.0 if not _sprite.flip_h else 1.0
	_hitbox_shape.position = Vector2(side * 90.0, -75.0)
	_hitbox.monitoring = true


func get_sprite_rect() -> Rect2:
	var center := _sprite.global_position
	var half_w := FRAME_SIZE * 0.5 * _sprite.scale.x
	var half_h := FRAME_SIZE * 0.5 * _sprite.scale.y
	return Rect2(center.x - half_w, center.y - half_h, half_w * 2.0, half_h * 2.0)


func _on_hitbox_body_entered(body: Node2D) -> void:
	if _hit_this_swing:
		return
	if not body.has_method("take_damage"):
		return
	if not body.has_method("get_sprite_rect"):
		return
	var my_rect     : Rect2 = get_sprite_rect()
	var target_rect : Rect2 = body.get_sprite_rect()
	var overlap     : Rect2 = my_rect.intersection(target_rect)
	var overlap_area: float = overlap.size.x * overlap.size.y
	if overlap_area < my_rect.size.x * my_rect.size.y * HIT_OVERLAP_THRESHOLD:
		return
	_hit_this_swing = true
	body.take_damage(DAMAGE, global_position)


# ------------------------------------------------------------------ #
# Physics
# ------------------------------------------------------------------ #
func _physics_process(delta: float) -> void:
	if _frozen:
		velocity = Vector2.ZERO
		if _sprite.animation != "idle":
			_sprite.play("idle")
		move_and_slide()
		return

	var on_floor = is_on_floor()

	if on_floor and not _was_on_floor:
		_land_squash()
	_was_on_floor = on_floor

	if not on_floor:
		velocity.y += GRAVITY * delta
	else:
		velocity.y = 0.0

	_knockback = lerpf(_knockback, 0.0, KNOCKBACK_DECAY * delta)

	var dir = Input.get_axis("ui_left", "ui_right")
	velocity.x = dir * SPEED + _knockback

	# Soft overlap push — horizontal only, skipped when airborne above an enemy.
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy):
			continue
		var dx   = global_position.x - enemy.global_position.x
		var dy   = abs(global_position.y - enemy.global_position.y)
		var dist = abs(dx)
		if dist < OVERLAP_MIN and dist > 0.5 and dy < 160.0:
			velocity.x += sign(dx) * (OVERLAP_MIN - dist) / OVERLAP_MIN * PUSH_STRENGTH

	if dir != 0:
		_sprite.flip_h = dir > 0

	if Input.is_action_just_pressed("ui_up") and on_floor:
		velocity.y = JUMP_FORCE
		_jump_squash()

	if Input.is_action_just_pressed("ui_accept") and not _attacking:
		_attacking      = true
		_hit_this_swing = false
		_sprite.play("attack")
		_activate_hitbox()

	if not _attacking:
		var anim: String
		if not on_floor:
			anim = "jump"
		elif dir != 0:
			anim = "walk"
		else:
			anim = "idle"
		if _sprite.animation != anim:
			_sprite.play(anim)

	move_and_slide()


func _on_animation_finished() -> void:
	if _sprite.animation == "attack":
		_attacking = false
		_hitbox.monitoring = false


# ------------------------------------------------------------------ #
# Squash & stretch
# ------------------------------------------------------------------ #
func _jump_squash() -> void:
	if _sq_tween:
		_sq_tween.kill()
	_sq_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.35, 0.65), 0.07)
	_sq_tween.tween_property(_sprite, "scale", Vector2(0.75, 1.35), 0.12)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.0, 1.0), 0.18)


func _land_squash() -> void:
	if _sq_tween:
		_sq_tween.kill()
	_sq_tween = create_tween().set_trans(Tween.TRANS_BOUNCE)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.4, 0.6), 0.07)
	_sq_tween.tween_property(_sprite, "scale", Vector2(0.9, 1.1), 0.1)
	_sq_tween.tween_property(_sprite, "scale", Vector2(1.0, 1.0), 0.1)
