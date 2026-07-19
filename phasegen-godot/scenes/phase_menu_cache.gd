extends Node

var _p : Node  # reference back to the main PhaseMenu node

func setup(phase_menu_node: Node) -> void:
	_p = phase_menu_node


func show_character_selection(phase_id: String, data: Dictionary) -> void:
	var other_phases : Array = _p._all_phases.filter(func(p): return str(p.get("id", "")) != phase_id)
	var has_others   : bool  = not other_phases.is_empty()

	var canvas          := CanvasLayer.new()
	canvas.layer        = 50
	_p.add_child(canvas)

	var bg          := ColorRect.new()
	bg.color        = Color(0, 0, 0, 0.88)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(bg)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)

	var panel  := PanelContainer.new()
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color     = _p.C_BG
	pstyle.border_color = _p.C_CYAN
	pstyle.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.anchor_left   = 0.28; panel.anchor_top    = 0.10
	panel.anchor_right  = 0.72; panel.anchor_bottom = 0.90
	root.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	panel.add_child(outer)

	var hdr    := ColorRect.new()
	hdr.color  = Color(0.06, 0.06, 0.16)
	hdr.custom_minimum_size = Vector2(0, 56)
	hdr.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	outer.add_child(hdr)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "ESCOLHA SEU PERSONAGEM"
	hdr_lbl.add_theme_font_size_override("font_size", 20)
	hdr_lbl.add_theme_color_override("font_color", _p.C_YELLOW)
	hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	hdr_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hdr.add_child(hdr_lbl)

	_pi_sep(outer, _p.C_CYAN)

	var content_pad := MarginContainer.new()
	content_pad.add_theme_constant_override("margin_left",   30)
	content_pad.add_theme_constant_override("margin_right",  30)
	content_pad.add_theme_constant_override("margin_top",    26)
	content_pad.add_theme_constant_override("margin_bottom", 26)
	content_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(content_pad)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	content.alignment           = BoxContainer.ALIGNMENT_CENTER
	content.size_flags_vertical  = Control.SIZE_EXPAND_FILL
	content_pad.add_child(content)

	var btn_default := make_char_image_button("res://assets/ui/padrao.png",    "PADRÃO")
	var btn_random  := make_char_image_button("res://assets/ui/aleatorio.png", "ALEATÓRIO")
	var btn_choose  := make_char_image_button("res://assets/ui/escolher.png",  "ESCOLHER")
	content.add_child(_wrap_in_block(btn_default))
	content.add_child(_wrap_in_block(btn_random))
	content.add_child(_wrap_in_block(btn_choose))

	var note_lbl := Label.new()
	note_lbl.text = "Nenhum outro personagem disponível ainda — gere mais fases para desbloquear Aleatório e Escolher."
	note_lbl.add_theme_font_size_override("font_size", 11)
	note_lbl.add_theme_color_override("font_color", _p.C_DIM)
	note_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_lbl.autowrap_mode         = TextServer.AUTOWRAP_WORD_SMART
	note_lbl.visible               = not has_others
	content.add_child(note_lbl)

	if not has_others:
		btn_random.disabled     = true
		btn_choose.disabled     = true
		btn_random.modulate     = UIEffects.DISABLED_MODULATE
		btn_choose.modulate     = UIEffects.DISABLED_MODULATE
		btn_random.tooltip_text = "Nenhum personagem disponível ainda"
		btn_choose.tooltip_text = "Nenhum personagem disponível ainda"

	_pi_sep(outer, Color(0.15, 0.15, 0.22))

	var btn_pad := MarginContainer.new()
	btn_pad.add_theme_constant_override("margin_left",   16)
	btn_pad.add_theme_constant_override("margin_right",  16)
	btn_pad.add_theme_constant_override("margin_top",    8)
	btn_pad.add_theme_constant_override("margin_bottom", 8)
	outer.add_child(btn_pad)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 16)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_pad.add_child(btn_row)

	var btn_back := TextureButton.new()
	btn_back.texture_normal      = load("res://assets/ui/voltar.png") as Texture2D
	btn_back.ignore_texture_size = true
	btn_back.stretch_mode        = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn_back.focus_mode          = Control.FOCUS_NONE
	btn_back.custom_minimum_size = Vector2(160, 52)
	UIEffects.apply_btn_hover(btn_back)
	btn_row.add_child(btn_back)

	btn_back.pressed.connect(func():
		Audio.play_click()
		canvas.queue_free()
		_p._grid_script.show_phase_info(phase_id, data)
	)

	btn_default.pressed.connect(func():
		if btn_default.disabled: return
		btn_default.disabled = true
		btn_random.disabled  = true
		btn_choose.disabled  = true
		canvas.queue_free()
		_p._select_character(phase_id, "")
	)

	btn_random.pressed.connect(func():
		if btn_random.disabled: return
		Audio.play_click()
		btn_default.disabled = true
		btn_random.disabled  = true
		btn_choose.disabled  = true
		var pick    : Dictionary = other_phases[randi() % other_phases.size()]
		var pick_id : String     = str(pick.get("id", ""))
		CacheManager.get_phase(pick_id, func(pdata):
			if not is_instance_valid(canvas):
				return
			var sheet_url := ""
			if pdata != null:
				var sheet = pdata.get("spritesheet")
				sheet_url = sheet.get("image_url", "") if sheet else ""
			canvas.queue_free()
			_p._select_character(phase_id, sheet_url)
		)
	)

	btn_choose.pressed.connect(func():
		if btn_choose.disabled: return
		Audio.play_click()
		canvas.queue_free()
		show_character_picker(phase_id, data, other_phases)
	)


func make_char_select_button(text: String, color: Color) -> Button:
	var btn := Button.new()
	btn.text = "[ %s ]" % text
	btn.custom_minimum_size   = Vector2(320, 56)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 18)
	btn.add_theme_color_override("font_color",         _p.C_BG)
	btn.add_theme_color_override("font_hover_color",   _p.C_BG)
	btn.add_theme_color_override("font_pressed_color", _p.C_BG)
	btn.add_theme_color_override("font_disabled_color", _p.C_DIM)

	var style_normal := StyleBoxFlat.new()
	style_normal.bg_color = color
	style_normal.set_corner_radius_all(4)
	var style_hover := StyleBoxFlat.new()
	style_hover.bg_color = color.lightened(0.3)
	style_hover.set_corner_radius_all(4)
	var style_disabled := StyleBoxFlat.new()
	style_disabled.bg_color = color.darkened(0.6)
	style_disabled.set_corner_radius_all(4)

	btn.add_theme_stylebox_override("normal",   style_normal)
	btn.add_theme_stylebox_override("hover",    style_hover)
	btn.add_theme_stylebox_override("pressed",  style_hover)
	btn.add_theme_stylebox_override("disabled", style_disabled)
	return btn


# Image-based variant of the character-select buttons (Padrão/Aleatório/Escolher).
# Uses the same dimensions as make_char_select_button so the column layout matches,
# and shares the standard hover/disabled modulate model via UIEffects.
# Falls back to the text button if the texture can't be loaded (e.g. the PNG was
# added but not yet imported by the editor) so the option is never invisible.
func make_char_image_button(texture_path: String, fallback_label: String) -> BaseButton:
	var tex := load(texture_path) as Texture2D
	if tex == null:
		push_warning("[PhaseMenu] Textura ausente (%s) — usando botão de texto" % texture_path)
		return make_char_select_button(fallback_label, _p.C_CYAN)
	var btn := TextureButton.new()
	btn.texture_normal        = tex
	btn.ignore_texture_size   = true
	btn.stretch_mode          = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn.focus_mode            = Control.FOCUS_NONE
	btn.custom_minimum_size   = Vector2(320, 56)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UIEffects.apply_btn_hover(btn)
	return btn


# Wraps a character-select button in a bordered "block" (PanelContainer + padding),
# matching the card styling used across the phase menu. The button keeps its own
# reference in the caller, so disabled/pressed/modulate logic is unaffected.
func _wrap_in_block(btn: BaseButton) -> PanelContainer:
	var block := PanelContainer.new()
	block.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var style          := StyleBoxFlat.new()
	style.bg_color     = Color(0.07, 0.07, 0.14)
	style.border_color = _p.C_CYAN
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left   = 14
	style.content_margin_right  = 14
	style.content_margin_top    = 10
	style.content_margin_bottom = 10
	block.add_theme_stylebox_override("panel", style)
	block.add_child(btn)
	return block


func show_character_picker(phase_id: String, data: Dictionary, other_phases: Array) -> void:
	_p._char_target_phase_id = phase_id
	_p._char_all_phases      = other_phases
	_p._char_current_page    = 0

	var canvas          := CanvasLayer.new()
	canvas.layer        = 50
	_p._char_canvas     = canvas
	_p.add_child(canvas)

	var bg          := ColorRect.new()
	bg.color        = Color(0, 0, 0, 0.88)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(bg)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)

	var panel  := PanelContainer.new()
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color     = _p.C_BG
	pstyle.border_color = _p.C_CYAN
	pstyle.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.anchor_left   = 0.08; panel.anchor_top    = 0.04
	panel.anchor_right  = 0.92; panel.anchor_bottom = 0.96
	root.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	panel.add_child(outer)

	var hdr    := ColorRect.new()
	hdr.color  = Color(0.06, 0.06, 0.16)
	hdr.custom_minimum_size = Vector2(0, 56)
	hdr.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	outer.add_child(hdr)
	var hdr_lbl := Label.new()
	hdr_lbl.text = "ESCOLHER PERSONAGEM"
	hdr_lbl.add_theme_font_size_override("font_size", 20)
	hdr_lbl.add_theme_color_override("font_color", _p.C_YELLOW)
	hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	hdr_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hdr.add_child(hdr_lbl)

	_pi_sep(outer, _p.C_CYAN)

	var content := Control.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(content)

	_p._char_center = CenterContainer.new()
	_p._char_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_p._char_center.visible = false
	content.add_child(_p._char_center)

	_p._char_grid         = GridContainer.new()
	_p._char_grid.columns = _p.COLS
	_p._char_grid.add_theme_constant_override("h_separation", _p.GAP)
	_p._char_grid.add_theme_constant_override("v_separation", _p.GAP)
	_p._char_center.add_child(_p._char_grid)

	_p._char_page_cover = Control.new()
	_p._char_page_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_p._char_page_cover.visible = false
	content.add_child(_p._char_page_cover)

	var cover_center          := CenterContainer.new()
	cover_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_p._char_page_cover.add_child(cover_center)

	var title_w : float = _p.get_viewport_rect().size.x - 210.0
	var cover_img                 := TextureRect.new()
	cover_img.texture             = load("res://assets/ui/carregando.png") as Texture2D
	cover_img.expand_mode         = TextureRect.EXPAND_IGNORE_SIZE
	cover_img.stretch_mode        = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cover_img.custom_minimum_size = Vector2(title_w, 70.0)
	cover_img.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	cover_center.add_child(cover_img)

	_pi_sep(outer, _p.C_DIM)

	var pag := Control.new()
	pag.custom_minimum_size = Vector2(0, 50)
	outer.add_child(pag)

	_p._char_prev_btn                = TextureButton.new()
	_p._char_prev_btn.texture_normal = load("res://assets/ui/anterior.png") as Texture2D
	_p._char_prev_btn.ignore_texture_size = true
	_p._char_prev_btn.stretch_mode    = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_p._char_prev_btn.focus_mode       = Control.FOCUS_NONE
	UIEffects.apply_btn_hover(_p._char_prev_btn)
	_p._char_prev_btn.anchor_left   = 0.5;    _p._char_prev_btn.anchor_top    = 0.5
	_p._char_prev_btn.anchor_right  = 0.5;    _p._char_prev_btn.anchor_bottom = 0.5
	_p._char_prev_btn.offset_left   = -260.0; _p._char_prev_btn.offset_top    = -17.0
	_p._char_prev_btn.offset_right  = -130.0; _p._char_prev_btn.offset_bottom = 17.0
	_p._char_prev_btn.pressed.connect(func():
		if _p._char_prev_btn.disabled: return
		_p._char_prev_btn.disabled = true
		_p._char_next_btn.disabled = true
		Audio.play_click()
		show_char_page(_p._char_current_page - 1)
	)
	pag.add_child(_p._char_prev_btn)

	_p._char_page_label = Label.new()
	_p._char_page_label.add_theme_font_size_override("font_size", 15)
	_p._char_page_label.add_theme_color_override("font_color", _p.C_WHITE)
	_p._char_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_p._char_page_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_p._char_page_label.anchor_left   = 0.5;   _p._char_page_label.anchor_top    = 0.5
	_p._char_page_label.anchor_right  = 0.5;   _p._char_page_label.anchor_bottom = 0.5
	_p._char_page_label.offset_left   = -55.0; _p._char_page_label.offset_top    = -14.0
	_p._char_page_label.offset_right  = 55.0;  _p._char_page_label.offset_bottom = 14.0
	pag.add_child(_p._char_page_label)

	_p._char_next_btn                = TextureButton.new()
	_p._char_next_btn.texture_normal = load("res://assets/ui/proximo.png") as Texture2D
	_p._char_next_btn.ignore_texture_size = true
	_p._char_next_btn.stretch_mode    = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_p._char_next_btn.focus_mode       = Control.FOCUS_NONE
	UIEffects.apply_btn_hover(_p._char_next_btn)
	_p._char_next_btn.anchor_left   = 0.5;   _p._char_next_btn.anchor_top    = 0.5
	_p._char_next_btn.anchor_right  = 0.5;   _p._char_next_btn.anchor_bottom = 0.5
	_p._char_next_btn.offset_left   = 130.0; _p._char_next_btn.offset_top    = -17.0
	_p._char_next_btn.offset_right  = 260.0; _p._char_next_btn.offset_bottom = 17.0
	_p._char_next_btn.pressed.connect(func():
		if _p._char_next_btn.disabled: return
		_p._char_prev_btn.disabled = true
		_p._char_next_btn.disabled = true
		Audio.play_click()
		show_char_page(_p._char_current_page + 1)
	)
	pag.add_child(_p._char_next_btn)

	_pi_sep(outer, Color(0.15, 0.15, 0.22))

	var btn_pad2 := MarginContainer.new()
	btn_pad2.add_theme_constant_override("margin_left",   16)
	btn_pad2.add_theme_constant_override("margin_right",  16)
	btn_pad2.add_theme_constant_override("margin_top",    8)
	btn_pad2.add_theme_constant_override("margin_bottom", 8)
	outer.add_child(btn_pad2)

	var btn_row2 := HBoxContainer.new()
	btn_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_pad2.add_child(btn_row2)

	var btn_back2 := make_char_select_button("VOLTAR", _p.C_DIM)
	btn_row2.add_child(btn_back2)
	btn_back2.pressed.connect(func():
		Audio.play_click()
		canvas.queue_free()
		show_character_selection(phase_id, data)
	)

	show_char_page(0)


func show_char_page(page: int) -> void:
	for child in _p._char_grid.get_children():
		child.queue_free()

	if _p._char_all_phases.is_empty():
		_p._char_current_page = 0
		_p._char_page_generation += 1
		_p._char_page_label.text   = "0 / 0"
		_p._char_prev_btn.disabled = true
		_p._char_next_btn.disabled = true
		_p._char_prev_btn.modulate = UIEffects.DISABLED_MODULATE
		_p._char_next_btn.modulate = UIEffects.DISABLED_MODULATE
		_p._char_center.visible     = true
		_p._char_page_cover.visible = false
		return

	var total_pages = max(1, ceili(float(_p._char_all_phases.size()) / float(_p.PHASES_PER_PAGE)))

	_p._char_current_page     = clamp(page, 0, total_pages - 1)
	_p._char_page_generation += 1
	var gen                = _p._char_page_generation

	_p._char_page_label.text   = "%d / %d" % [_p._char_current_page + 1, total_pages]
	_p._char_prev_btn.disabled = (_p._char_current_page == 0)
	_p._char_next_btn.disabled = (_p._char_current_page + 1 >= total_pages)
	_p._char_prev_btn.modulate = UIEffects.DISABLED_MODULATE if _p._char_prev_btn.disabled else UIEffects.NORMAL_MODULATE
	_p._char_next_btn.modulate = UIEffects.DISABLED_MODULATE if _p._char_next_btn.disabled else UIEffects.NORMAL_MODULATE

	var start = _p._char_current_page * _p.PHASES_PER_PAGE
	var end   = min(start + _p.PHASES_PER_PAGE, _p._char_all_phases.size())
	var count = end - start

	if count <= 0:
		_p._char_center.visible     = true
		_p._char_page_cover.visible = false
		return

	_p._char_center.visible     = false
	_p._char_page_cover.visible = true

	var pending    = [count]
	var page_cover = _p._char_page_cover
	var center_ctr = _p._char_center
	var on_card_ready = func():
		if gen != _p._char_page_generation:
			return
		if not is_instance_valid(page_cover):
			return
		pending[0] -= 1
		if pending[0] <= 0:
			page_cover.visible = false
			center_ctr.visible = true

	for i in range(start, end):
		create_char_card(_p._char_grid, _p._char_all_phases[i], on_card_ready)


func create_char_card(grid: GridContainer, phase_summary: Dictionary, on_ready: Callable) -> void:
	var phase_id : String = str(phase_summary.get("id", ""))

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(_p.CARD_W, _p.CARD_H)
	var style          := StyleBoxFlat.new()
	style.bg_color     = Color(0.07, 0.07, 0.14)
	style.border_color = _p.C_CYAN
	style.set_border_width_all(2)
	card.add_theme_stylebox_override("panel", style)
	grid.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var preview := TextureRect.new()
	preview.custom_minimum_size = Vector2(_p.CARD_W, _p.PREVIEW_H)
	preview.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var ph_img := Image.create(4, 4, false, Image.FORMAT_RGB8)
	ph_img.fill(Color(0.12, 0.12, 0.20))
	preview.texture = ImageTexture.create_from_image(ph_img)
	vbox.add_child(preview)

	var name_lbl := Label.new()
	name_lbl.text = "▸ ..."
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", _p.C_CYAN)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(name_lbl)

	var btn_margin := MarginContainer.new()
	btn_margin.add_theme_constant_override("margin_left",   8)
	btn_margin.add_theme_constant_override("margin_right",  8)
	btn_margin.add_theme_constant_override("margin_top",    4)
	btn_margin.add_theme_constant_override("margin_bottom", 8)
	vbox.add_child(btn_margin)

	var btn      := Button.new()
	btn.text     = "[ SELECIONAR ]"
	btn.disabled = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_color_override("font_color", _p.C_BG)
	btn.add_theme_color_override("font_disabled_color", _p.C_DIM)

	var style_disabled      := StyleBoxFlat.new()
	style_disabled.bg_color  = _p.C_CYAN.darkened(0.6)
	btn.add_theme_stylebox_override("normal", style_disabled)

	var style_ready      := StyleBoxFlat.new()
	style_ready.bg_color = _p.C_CYAN
	var style_hover      := StyleBoxFlat.new()
	style_hover.bg_color = _p.C_CYAN.lightened(0.3)

	btn_margin.add_child(btn)

	card.mouse_entered.connect(func(): style.set_border_width_all(3))
	card.mouse_exited.connect(func():  style.set_border_width_all(2))

	var sheet_url_box := [""]

	btn.pressed.connect(func():
		if btn.disabled: return
		if is_instance_valid(_p._char_canvas):
			_p._char_canvas.queue_free()
		_p._select_character(_p._char_target_phase_id, sheet_url_box[0])
	)

	CacheManager.get_phase(phase_id, func(pdata):
		if not is_instance_valid(card):
			return
		if pdata == null:
			on_ready.call()
			return
		var enemy = pdata.get("enemy")
		if enemy and is_instance_valid(name_lbl):
			var ename = enemy.get("name", enemy.get("body_type", "???"))
			name_lbl.text = "▸ " + str(ename).to_upper()
		var sheet = pdata.get("spritesheet")
		sheet_url_box[0] = sheet.get("image_url", "") if sheet else ""
		var reference = pdata.get("reference")
		var ref_url : String = reference.get("image_url", "") if reference else ""
		if ref_url != "":
			AssetLoader.load_texture(ref_url, func(texture):
				if not is_instance_valid(card):
					return
				if texture and is_instance_valid(preview):
					var iw = texture.get_width()
					var ih = texture.get_height()
					var cw = iw / 3.0
					var ch = ih / 3.0
					var atlas := AtlasTexture.new()
					atlas.atlas  = texture
					atlas.region = Rect2(cw, 0, cw, ch)
					preview.texture = atlas
				if is_instance_valid(btn) and sheet_url_box[0] != "":
					btn.disabled = false
					btn.add_theme_stylebox_override("normal", style_ready)
					btn.add_theme_stylebox_override("hover",  style_hover)
				on_ready.call()
			)
		else:
			on_ready.call()
	)


func _pi_sep(parent: Control, color: Color) -> void:
	var sep                 := ColorRect.new()
	sep.color               = color
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sep)
