extends Node

var _p : Node  # reference back to the main Phase node

func setup(phase_node: Node) -> void:
	_p = phase_node


func show_loading_overlay() -> void:
	_p._loading_overlay       = CanvasLayer.new()
	_p._loading_overlay.layer = 100
	_p._gp.add_child(_p._loading_overlay)

	var root = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_p._loading_overlay.add_child(root)

	var bg       = ColorRect.new()
	bg.color     = Color(0.02, 0.02, 0.06, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)

	var title_w : float = float(_p.VIEWPORT_W) - 210.0
	var load_center    = CenterContainer.new()
	load_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	load_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(load_center)

	var load_img              = TextureRect.new()
	load_img.texture          = load("res://assets/ui/carregando.png") as Texture2D
	load_img.expand_mode      = TextureRect.EXPAND_IGNORE_SIZE
	load_img.stretch_mode     = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	load_img.custom_minimum_size = Vector2(title_w, 70.0)
	load_img.mouse_filter     = Control.MOUSE_FILTER_IGNORE
	load_center.add_child(load_img)

	var tween = load_img.create_tween().set_loops()
	tween.bind_node(load_img)
	tween.tween_property(load_img, "modulate:a", 0.3, 0.7)
	tween.tween_property(load_img, "modulate:a", 1.0, 0.7)


func notify_asset_loaded() -> void:
	_p._assets_pending = max(0, _p._assets_pending - 1)
	print("[Phase] Asset carregado — pendentes restantes: %d" % _p._assets_pending)
	if _p._assets_pending == 0 and _p._phase_built:
		print("[Phase] Todos os assets prontos — ajustando limites e dispensando tela de carregamento")
		_p._camera.apply_camera_limits()
		dismiss_loading_overlay()


func dismiss_loading_overlay() -> void:
	print("[Phase] _dismiss_loading_overlay chamado")
	if not is_instance_valid(_p._loading_overlay):
		push_warning("[Phase] _loading_overlay já foi liberado ou é inválido")
		return
	var overlay = _p._loading_overlay
	_p._loading_overlay = null
	var root = overlay.get_node_or_null("Root")
	if not is_instance_valid(root):
		overlay.queue_free()
		show_intro_textbox()
		return
	var t = _p.create_tween().set_trans(Tween.TRANS_SINE)
	t.tween_property(root, "modulate:a", 0.0, 0.4)
	t.tween_callback(func():
		if is_instance_valid(overlay):
			overlay.queue_free()
		if is_instance_valid(_p):
			show_intro_textbox()
	)


func show_intro_textbox() -> void:
	var intro_speech := ""
	if _p._phase_data.has("phase"):
		var raw = _p._phase_data["phase"].get("intro_speech", null)
		if raw is String:
			intro_speech = raw.strip_edges()
	if intro_speech == "":
		start_phase()
		return
	build_intro_textbox(intro_speech)


func build_intro_textbox(speech: String) -> void:
	var canvas       = CanvasLayer.new()
	canvas.layer     = 80
	_p._gp.add_child(canvas)
	_p._intro_canvas = canvas

	var root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)

	const BOX_H = 210.0

	var biome      = _p._phase_data["phase"].get("biome", "")
	var name_color = _p._biome_color(biome)
	var enemy_data = _p._phase_data.get("enemy", {})
	var enemy_name = str(enemy_data.get("name",
		enemy_data.get("body_type", "???"))).replace("_", " ").to_upper()

	var panel          = TextureRect.new()
	panel.texture      = preload("res://assets/ui/textbox.png")
	panel.stretch_mode = TextureRect.STRETCH_SCALE
	panel.modulate     = Color.WHITE
	panel.anchor_left  = 0.0;   panel.anchor_top    = 1.0
	panel.anchor_right = 1.0;   panel.anchor_bottom = 1.0
	panel.offset_left  = 0.0;   panel.offset_top    = -BOX_H
	panel.offset_right = 0.0;   panel.offset_bottom = 0.0
	root.add_child(panel)

	var hbox = HBoxContainer.new()
	hbox.anchor_left  = 0.0;    hbox.anchor_top    = 1.0
	hbox.anchor_right = 1.0;    hbox.anchor_bottom = 1.0
	hbox.offset_left  = 20.0;   hbox.offset_top    = -BOX_H + 16.0
	hbox.offset_right = -20.0;  hbox.offset_bottom = -16.0
	hbox.add_theme_constant_override("separation", 20)
	root.add_child(hbox)

	const CELL_H = 140.0
	var cell_w   = CELL_H
	var atlas: AtlasTexture = null
	if _p._reference_texture != null:
		var iw  = _p._reference_texture.get_width()
		var ih  = _p._reference_texture.get_height()
		var cw  = iw / 3.0
		var ch  = ih / 3.0
		cell_w  = CELL_H * (cw / ch)
		atlas        = AtlasTexture.new()
		atlas.atlas  = _p._reference_texture
		atlas.region = Rect2(cw, 0, cw, ch)

	var left = VBoxContainer.new()
	left.custom_minimum_size = Vector2(cell_w, 0)
	left.add_theme_constant_override("separation", 6)
	hbox.add_child(left)

	var border_panel = Panel.new()
	border_panel.custom_minimum_size = Vector2(cell_w, CELL_H)
	border_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var border_style          = StyleBoxFlat.new()
	border_style.bg_color     = Color(0, 0, 0, 0)
	border_style.border_color = name_color
	border_style.set_border_width_all(2)
	border_panel.add_theme_stylebox_override("panel", border_style)
	left.add_child(border_panel)

	var sprite_rect = TextureRect.new()
	sprite_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	sprite_rect.offset_left   =  2; sprite_rect.offset_top    =  2
	sprite_rect.offset_right  = -2; sprite_rect.offset_bottom = -2
	sprite_rect.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
	sprite_rect.stretch_mode = TextureRect.STRETCH_SCALE
	sprite_rect.texture      = atlas
	border_panel.add_child(sprite_rect)

	var name_lbl = Label.new()
	name_lbl.text = enemy_name
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", name_color)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(name_lbl)

	var right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	hbox.add_child(right)

	var speech_lbl = Label.new()
	speech_lbl.text = speech
	speech_lbl.add_theme_font_size_override("font_size", 20)
	speech_lbl.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92))
	speech_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speech_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speech_lbl.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	right.add_child(speech_lbl)

	var hint = Label.new()
	hint.text = "[ CLIQUE OU PRESSIONE QUALQUER TECLA ]"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.40, 0.40, 0.50))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(hint)

	var tween = hint.create_tween().set_loops()
	tween.bind_node(hint)
	tween.tween_property(hint, "modulate:a", 0.3, 0.6)
	tween.tween_property(hint, "modulate:a", 1.0, 0.6)


func handle_input(event: InputEvent) -> void:
	var dismiss = (
		(event is InputEventKey and event.pressed) or
		(event is InputEventMouseButton and event.pressed)
	)
	if dismiss:
		_p._intro_dismissed = true
		if is_instance_valid(_p._intro_canvas):
			_p._intro_canvas.queue_free()
		_p._intro_canvas = null
		start_phase()


func start_phase() -> void:
	_p._phase_elapsed = 0.0
	var biome := _p._phase_data["phase"].get("biome", "") as String
	start_ambience(biome)
	init_footstep(biome)
	_p._phase_active = true

	if _p.has_meta("player_ref"):
		var player = _p.get_meta("player_ref")
		if is_instance_valid(player) and player.has_method("unfreeze"):
			player.unfreeze()
	for enemy in _p.get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(enemy) and enemy.has_method("unfreeze"):
			enemy.unfreeze()
	if is_instance_valid(_p._objective_manager):
		_p._objective_manager.start()


func start_ambience(biome: String) -> void:
	var stream = _p._load_audio_stream(
		"res://assets/audio/sfx/ambience/%s_ambience" % biome)
	if stream == null:
		push_warning("[Phase] Ambience não encontrado para bioma: " + biome)
		return
	_p._ambience_player           = AudioStreamPlayer.new()
	_p._ambience_player.stream    = stream
	_p._ambience_player.volume_db = -12.0
	_p._gp.add_child(_p._ambience_player)
	_p._ambience_player.play()
	_p._ambience_player.finished.connect(_p._ambience_player.play)


func init_footstep(biome: String) -> void:
	var stream = _p._load_audio_stream(
		"res://assets/audio/sfx/footsteps/%s_footsteps" % biome)
	if stream == null:
		push_warning("[Phase] Footsteps não encontrado para bioma: " + biome)
		return
	_p._footstep_player           = AudioStreamPlayer.new()
	_p._footstep_player.stream    = stream
	_p._footstep_player.volume_db = _p.FOOTSTEP_VOLUME_DB
	_p._gp.add_child(_p._footstep_player)
	_p._footstep_timer = 0.0


func process_footsteps(delta: float) -> void:
	if _p._phase_active and is_instance_valid(_p._footstep_player):
		_p._footstep_timer = max(0.0, _p._footstep_timer - delta)
		if _p._footstep_timer <= 0.0 and _p._any_character_walking():
			_p._footstep_player.play()
			_p._footstep_timer = _p.FOOTSTEP_COOLDOWN


func load_phase(phase_id: String) -> void:
	print("[Phase] Carregando fase: ", phase_id)
	CacheManager.get_phase(phase_id, func(data):
		if not is_instance_valid(_p):
			return
		if data == null:
			push_error("[Phase] Falha ao carregar fase")
			return
		_p._phase_data = data
		build_phase()
	)


func build_phase() -> void:
	var biome      : String = _p._phase_data["phase"]["biome"]
	var layers     : Array  = _p._phase_data.get("layers", [])
	var spritesheet         = _p._phase_data.get("spritesheet")
	var sp_url     : String = spritesheet.get("image_url", "") if spritesheet else ""
	var reference           = _p._phase_data.get("reference")
	var ref_url    : String = reference.get("image_url", "") if reference else ""

	_p._assets_pending = layers.size() + (1 if sp_url != "" else 0) + (1 if ref_url != "" else 0)
	_p._phase_built    = true
	print("[Phase] Downloads pendentes: %d  (layers=%d sp=%s ref=%s)" % [
		_p._assets_pending, layers.size(),
		"sim" if sp_url != "" else "não",
		"sim" if ref_url != "" else "não",
	])

	_p._parallax.build_background()
	_p._bounds.build_ground()
	_p._bounds.build_player()
	_p._bounds.build_enemy()
	_p._bounds.build_objective_manager()
	_p._bounds.build_pause_menu()
	_p._bounds.apply_biome_environment(biome)
	_p._bounds.spawn_biome_particles(biome)
	_p._bounds.apply_biome_extras(biome)
	Weather.apply(biome, _p._gp)

	if _p.ENABLE_GRAIN:
		_p._parallax.setup_grain_overlay()
	if _p.ENABLE_SCANLINES:
		_p._parallax.setup_scanlines_overlay()

	if ref_url != "":
		AssetLoader.load_texture(ref_url, func(texture):
			if not is_instance_valid(_p):
				return
			_p._reference_texture = texture
			_p._notify_asset_loaded()
		)

	print("[Phase] Fase montada")

	if _p._assets_pending == 0:
		_p._dismiss_loading_overlay()
