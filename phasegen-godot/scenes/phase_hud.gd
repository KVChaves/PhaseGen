extends Node

var _p : Node  # reference back to the main Phase node

func setup(phase_node: Node) -> void:
	_p = phase_node


func show_result_screen(win: bool) -> void:
	if not is_instance_valid(_p):
		return

	var time_str := "%02d:%02d" % [int(_p._phase_elapsed / 60), int(_p._phase_elapsed) % 60]
	var phase    := _p._phase_data.get("phase", {}) as Dictionary
	var enemy    := _p._phase_data.get("enemy",  {}) as Dictionary
	var biome    := (phase.get("biome", "?") as String).to_upper()
	var ename    := (str(enemy.get("name", enemy.get("body_type", "?")))).replace("_", " ").to_upper()
	var obj_desc := "—"
	if is_instance_valid(_p._objective_manager) and _p._objective_manager.has_method("_canonical_desc"):
		obj_desc = _p._objective_manager._canonical_desc()
	var win_col := Color(0.20, 1.00, 0.50) if win else Color(1.00, 0.20, 0.20)

	var canvas          := CanvasLayer.new()
	canvas.layer        = 90
	canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	_p._gp.add_child(canvas)

	var dim          := ColorRect.new()
	dim.color        = Color(0, 0, 0, 0)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(dim)

	var center_wrap := CenterContainer.new()
	center_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(center_wrap)

	var panel        := PanelContainer.new()
	panel.custom_minimum_size = Vector2(580, 0)
	var pstyle       := StyleBoxFlat.new()
	pstyle.bg_color      = Color(0.04, 0.04, 0.10)
	pstyle.border_color  = win_col
	pstyle.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", pstyle)
	center_wrap.add_child(panel)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left",   28)
	pad.add_theme_constant_override("margin_right",  28)
	pad.add_theme_constant_override("margin_top",    22)
	pad.add_theme_constant_override("margin_bottom", 22)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	pad.add_child(vbox)

	var g1 := VBoxContainer.new()
	g1.add_theme_constant_override("separation", 8)
	g1.modulate = Color(1, 1, 1, 0)
	vbox.add_child(g1)

	var img_path := "res://assets/ui/" + ("objetivo_concluido.png" if win else "derrota.png")
	var tex      := load(img_path) as Texture2D
	if tex != null:
		var img              := TextureRect.new()
		img.texture          = tex
		img.expand_mode      = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode     = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		img.custom_minimum_size = Vector2(0, 90)
		img.mouse_filter     = Control.MOUSE_FILTER_IGNORE
		g1.add_child(img)
	else:
		push_warning("[Phase] Outcome image não encontrada: " + img_path)
		var fb := Label.new()
		fb.text = "[ VITÓRIA ]" if win else "[ DERROTA ]"
		fb.add_theme_font_size_override("font_size", 38)
		fb.add_theme_color_override("font_color", win_col)
		fb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		g1.add_child(fb)
	_rs_sep(g1, Color(0.15, 0.15, 0.22))

	var g2 := VBoxContainer.new()
	g2.add_theme_constant_override("separation", 7)
	g2.modulate = Color(1, 1, 1, 0)
	vbox.add_child(g2)

	_rs_row(g2, "Fase",          "%s — %s" % [biome, ename],
			Color(0.35, 0.35, 0.45), Color(0.90, 0.90, 0.90))
	_rs_sep(g2, Color(0.10, 0.10, 0.16))
	_rs_row(g2, "Objetivo",      obj_desc,
			Color(0.00, 1.00, 0.95), Color(0.90, 0.90, 0.90))
	_rs_row(g2, "Status",        ("✓  Concluído" if win else "✗  Falhou"),
			Color(0.35, 0.35, 0.45), win_col)
	_rs_sep(g2, Color(0.10, 0.10, 0.16))
	_rs_row(g2, "Tempo",         time_str,
			Color(0.35, 0.35, 0.45), Color(0.90, 0.90, 0.90))
	_rs_row(g2, "Dano recebido", "%.0f" % _p._total_damage_received,
			Color(0.35, 0.35, 0.45), Color(1.00, 0.65, 0.10))
	_rs_sep(g2, Color(0.15, 0.15, 0.22))

	var g3 := HBoxContainer.new()
	g3.add_theme_constant_override("separation", 16)
	g3.alignment = BoxContainer.ALIGNMENT_CENTER
	g3.modulate  = Color(1, 1, 1, 0)
	vbox.add_child(g3)

	var btn_again := _rs_img_btn("res://assets/ui/jogar_novamente.png")
	var btn_menu  := _rs_img_btn("res://assets/ui/voltar_menu.png")
	btn_again.disabled = true
	btn_menu.disabled  = true
	g3.add_child(btn_again)
	g3.add_child(btn_menu)

	btn_again.pressed.connect(func():
		if btn_again.disabled: return
		btn_again.disabled = true; btn_menu.disabled = true
		SceneTransition.transition_to("res://scenes/phase.tscn")
	)
	btn_menu.pressed.connect(func():
		if btn_menu.disabled: return
		btn_again.disabled = true; btn_menu.disabled = true
		SceneTransition.transition_to("res://scenes/main_menu.tscn")
	)

	var t := _p.create_tween()
	t.tween_property(dim, "color:a",     0.88, 0.25)
	t.tween_property(g1,  "modulate:a",  1.0,  0.30)
	t.tween_interval(0.08)
	t.tween_property(g2,  "modulate:a",  1.0,  0.30)
	t.tween_interval(0.08)
	t.tween_property(g3,  "modulate:a",  1.0,  0.25)
	t.tween_callback(func():
		btn_again.disabled = false
		btn_menu.disabled  = false
	)


func play_outcome(win: bool) -> void:
	_p._phase_active = false
	if is_instance_valid(_p._ambience_player):
		_p._ambience_player.stop()
	if is_instance_valid(_p._footstep_player):
		_p._footstep_player.stop()

	show_result_screen(win)

	var path_no_ext = "res://assets/audio/sfx/" + ("success" if win else "loss")
	var stream = _p._load_audio_stream(path_no_ext)
	if stream == null:
		push_warning("[Phase] Outcome audio não encontrado: " + path_no_ext)
		return
	var player       = AudioStreamPlayer.new()
	player.stream    = stream
	player.volume_db = 0.0
	player.bus       = "Master"
	_p._gp.add_child(player)
	print("[Phase] Reproduzindo outcome audio: " + path_no_ext)
	player.play()
	player.finished.connect(player.queue_free)


func _rs_sep(parent: Control, color: Color) -> void:
	var sep                 := ColorRect.new()
	sep.color               = color
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sep)


func _rs_row(parent: Control, label: String, value: String,
		lbl_col: Color, val_col: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label + ":"
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", lbl_col)
	lbl.custom_minimum_size = Vector2(130, 0)
	row.add_child(lbl)
	var val := Label.new()
	val.text = value
	val.add_theme_font_size_override("font_size", 12)
	val.add_theme_color_override("font_color", val_col)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.autowrap_mode         = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(val)


func _rs_img_btn(texture_path: String) -> TextureButton:
	var btn := TextureButton.new()
	btn.texture_normal      = load(texture_path) as Texture2D
	btn.ignore_texture_size = true
	btn.stretch_mode        = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn.focus_mode          = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(210, 60)
	UIEffects.apply_btn_hover(btn)
	return btn
