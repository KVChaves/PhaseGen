extends Node

var _p : Node  # reference back to the main PhaseMenu node

func setup(phase_menu_node: Node) -> void:
	_p = phase_menu_node


func create_card(grid: GridContainer, phase: Dictionary, on_ready: Callable) -> void:
	var phase_id    = phase["id"]
	var biome       = phase.get("biome", "unknown")
	var biome_color = _p._biome_color(biome)
	var date_str    = phase.get("created_at", "").substr(0, 10)

	var card = PanelContainer.new()
	card.custom_minimum_size = Vector2(_p.CARD_W, _p.CARD_H)
	var style          = StyleBoxFlat.new()
	style.bg_color     = Color(0.07, 0.07, 0.14)
	style.border_color = biome_color
	style.set_border_width_all(2)
	card.add_theme_stylebox_override("panel", style)
	grid.add_child(card)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	card.add_child(vbox)

	var preview = TextureRect.new()
	preview.custom_minimum_size = Vector2(_p.CARD_W, _p.PREVIEW_H)
	# EXPAND_IGNORE_SIZE keeps the preview fixed at CARD_W x PREVIEW_H regardless of
	# the reference image's aspect; KEEP_ASPECT_COVERED fills that box and crops the
	# overflow. Prevents cards from growing to different heights per image.
	preview.expand_mode    = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode   = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	preview.clip_contents  = true
	var ph_img = Image.create(4, 4, false, Image.FORMAT_RGB8)
	ph_img.fill(Color(0.12, 0.12, 0.20))
	preview.texture = ImageTexture.create_from_image(ph_img)
	vbox.add_child(preview)

	var info_margin = MarginContainer.new()
	info_margin.add_theme_constant_override("margin_left",   8)
	info_margin.add_theme_constant_override("margin_top",    6)
	info_margin.add_theme_constant_override("margin_right",  8)
	info_margin.add_theme_constant_override("margin_bottom", 4)
	vbox.add_child(info_margin)

	var info_row = HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 6)
	info_margin.add_child(info_row)

	var name_lbl = Label.new()
	name_lbl.text = "▸ ..."
	name_lbl.add_theme_font_size_override("font_size", 15)
	name_lbl.add_theme_color_override("font_color", biome_color)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Trim long enemy names with an ellipsis instead of widening the card/column.
	name_lbl.clip_text             = true
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_row.add_child(name_lbl)

	var date_lbl = Label.new()
	date_lbl.text = date_str
	date_lbl.add_theme_font_size_override("font_size", 10)
	date_lbl.add_theme_color_override("font_color", _p.C_DIM)
	date_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info_row.add_child(date_lbl)

	var btn_margin = MarginContainer.new()
	btn_margin.add_theme_constant_override("margin_left",   8)
	btn_margin.add_theme_constant_override("margin_right",  8)
	btn_margin.add_theme_constant_override("margin_bottom", 8)
	vbox.add_child(btn_margin)

	var btn      = Button.new()
	btn.text     = "[ JOGAR ]"
	btn.disabled = true
	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_color_override("font_color", _p.C_BG)

	var style_disabled       = StyleBoxFlat.new()
	style_disabled.bg_color  = biome_color.darkened(0.5)
	btn.add_theme_stylebox_override("normal", style_disabled)

	var style_ready      = StyleBoxFlat.new()
	style_ready.bg_color = biome_color
	var style_hover      = StyleBoxFlat.new()
	style_hover.bg_color = biome_color.lightened(0.3)

	btn.pressed.connect(func():
		if btn.disabled: return
		Audio.play_click()
		show_phase_info(phase_id, CacheManager.peek_phase(phase_id))
	)
	btn_margin.add_child(btn)

	card.mouse_entered.connect(func(): style.set_border_width_all(3))
	card.mouse_exited.connect(func():  style.set_border_width_all(2))

	var _fill_card = func(data: Dictionary) -> void:
		if not is_instance_valid(card):
			return
		var enemy = data.get("enemy")
		if enemy and is_instance_valid(name_lbl):
			var ename = enemy.get("name",
				enemy.get("enemy_name",
				enemy.get("body_type", biome)))
			name_lbl.text = "▸ " + str(ename).to_upper()
		var reference = data.get("reference")
		var ref_url   = reference.get("image_url", "") if reference else ""
		if ref_url != "":
			AssetLoader.load_texture(ref_url, func(texture):
				if not is_instance_valid(card):
					return
				if texture and is_instance_valid(preview):
					var half_h = texture.get_height() / 2
					var atlas  = AtlasTexture.new()
					atlas.atlas  = texture
					atlas.region = Rect2(0, 0, texture.get_width(), half_h)
					preview.texture = atlas
				if is_instance_valid(btn):
					btn.disabled = false
					btn.add_theme_stylebox_override("normal", style_ready)
					btn.add_theme_stylebox_override("hover",  style_hover)
				on_ready.call()
			)
		else:
			if is_instance_valid(btn):
				btn.disabled = false
				btn.add_theme_stylebox_override("normal", style_ready)
				btn.add_theme_stylebox_override("hover",  style_hover)
			on_ready.call()

	CacheManager.get_phase(phase_id, func(data):
		if not is_instance_valid(card):
			return
		if data == null:
			on_ready.call()
			return
		_fill_card.call(data)
	)


func show_phase_info(phase_id: String, data: Dictionary) -> void:
	var phase      := data.get("phase", {}) as Dictionary
	var enemy      := data.get("enemy", {}) as Dictionary
	var biome      := _or_dash(phase.get("biome", null)).to_upper()
	var enemy_name := _or_dash(enemy.get("name",  null))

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
	pstyle.bg_color     = Color(0.04, 0.04, 0.10)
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
	hdr_lbl.text = "%s  —  %s" % [enemy_name.to_upper(), biome]
	hdr_lbl.add_theme_font_size_override("font_size", 20)
	hdr_lbl.add_theme_color_override("font_color", _p.C_YELLOW)
	hdr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	hdr_lbl.anchor_left  = 0.0; hdr_lbl.anchor_top    = 0.0
	hdr_lbl.anchor_right = 1.0; hdr_lbl.anchor_bottom = 1.0
	hdr.add_child(hdr_lbl)

	_pi_sep(outer, _p.C_CYAN)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical    = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left",    22)
	pad.add_theme_constant_override("margin_right",  22)
	pad.add_theme_constant_override("margin_top",    14)
	pad.add_theme_constant_override("margin_bottom", 14)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pad)

	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 7)
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_child(cv)

	var title_w : float = _p.get_viewport_rect().size.x - 210.0
	var lc           := CenterContainer.new()
	lc.set_anchors_preset(Control.PRESET_FULL_RECT)
	lc.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	cv.add_child(lc)
	var li               := TextureRect.new()
	li.texture           = load("res://assets/ui/carregando.png") as Texture2D
	li.expand_mode       = TextureRect.EXPAND_IGNORE_SIZE
	li.stretch_mode      = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	li.custom_minimum_size = Vector2(title_w, 70.0)
	li.mouse_filter      = Control.MOUSE_FILTER_IGNORE
	lc.add_child(li)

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

	var btn_play := TextureButton.new()
	btn_play.texture_normal      = load("res://assets/ui/jogar.png") as Texture2D
	btn_play.ignore_texture_size = true
	btn_play.stretch_mode        = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn_play.focus_mode          = Control.FOCUS_NONE
	btn_play.custom_minimum_size = Vector2(160, 52)
	UIEffects.apply_btn_hover(btn_play)
	btn_row.add_child(btn_play)

	var btn_back := TextureButton.new()
	btn_back.texture_normal      = load("res://assets/ui/voltar.png") as Texture2D
	btn_back.ignore_texture_size = true
	btn_back.stretch_mode        = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	btn_back.focus_mode          = Control.FOCUS_NONE
	btn_back.custom_minimum_size = Vector2(160, 52)
	UIEffects.apply_btn_hover(btn_back)
	btn_row.add_child(btn_back)

	btn_play.pressed.connect(func():
		if btn_play.disabled: return
		btn_play.disabled = true
		btn_back.disabled = true
		Audio.play_click()
		canvas.queue_free()
		_p._cache.show_character_selection(phase_id, data)
	)
	btn_back.pressed.connect(func():
		if btn_back.disabled: return
		Audio.play_click()
		canvas.queue_free()
	)

	var layers_raw : Array = data.get("layers", [])
	for child in cv.get_children():
		child.queue_free()
	fill_info_content(cv, data, layers_raw)


func fill_info_content(cv: VBoxContainer, data: Dictionary, layers_arr: Array) -> void:
	var phase      := data.get("phase",      {}) as Dictionary
	var enemy      := data.get("enemy",       {}) as Dictionary
	var sheet      := data.get("spritesheet", {}) as Dictionary

	var created_at   := str(phase.get("created_at", "—")).substr(0, 10)
	var intro_speech := _or_dash(phase.get("intro_speech",  null))
	var body_type    := _or_dash(enemy.get("body_type",     null))
	var movement_t   := _or_dash(enemy.get("movement_type", null))
	var llm_prov     := _or_dash(sheet.get("llm_provider",  null))
	var npc_prompt   := _or_dash(sheet.get("prompt",        null))

	var obj_dict  := _pi_parse_obj(phase.get("objective", null))
	var obj_type  := _or_dash(obj_dict.get("type", null))
	var obj_label := _pi_obj_label(obj_dict)

	var layer_prompts : Dictionary = {}
	for ld in layers_arr:
		if ld is Dictionary:
			layer_prompts[str(ld.get("layer", ""))] = _or_dash(ld.get("prompt", null))

	_pi_row(cv, "Corpo",        body_type,  _p.C_DIM, _p.C_WHITE)
	_pi_row(cv, "Movimento",    movement_t, _p.C_DIM, _p.C_WHITE)
	_pi_row(cv, "Provedor LLM", llm_prov,   _p.C_DIM, _p.C_CYAN)
	_pi_row(cv, "Data",         created_at, _p.C_DIM, _p.C_WHITE)

	_pi_sep(cv, Color(0.12, 0.12, 0.18))
	_pi_section(cv, "OBJETIVO")
	_pi_row(cv, "Tipo",      obj_type,  _p.C_DIM, _p.C_YELLOW)
	_pi_row(cv, "Descrição", obj_label, _p.C_DIM, _p.C_WHITE)

	_pi_sep(cv, Color(0.12, 0.12, 0.18))
	_pi_section(cv, "FALA DE INTRODUÇÃO")
	_pi_block(cv, intro_speech)

	_pi_sep(cv, Color(0.12, 0.12, 0.18))
	_pi_section(cv, "PROMPTS")
	_pi_prompt(cv, "NPC",           npc_prompt)
	_pi_prompt(cv, "Far Layer",     layer_prompts.get("far",          "—"))
	_pi_prompt(cv, "Middle Layer",  layer_prompts.get("mid",          "—"))
	_pi_prompt(cv, "Intermediary",  layer_prompts.get("intermediary", "—"))
	_pi_prompt(cv, "Near Layer",    layer_prompts.get("near",         "—"))


# ── Phase info helpers ──────────────────────────────────────────────── #

func _or_dash(value) -> String:
	if value == null: return "—"
	var s := str(value).strip_edges()
	return s if s != "" else "—"


func _pi_parse_obj(raw) -> Dictionary:
	if raw is Dictionary: return raw
	if raw is String and raw != "":
		var j := JSON.new()
		if j.parse(raw) == OK and j.data is Dictionary:
			return j.data
	return {}


func _pi_obj_label(obj: Dictionary) -> String:
	var t := obj.get("type", "") as String
	var p := obj.get("params", {}) as Dictionary
	match t:
		"ELIMINATE_ALL":            return "Eliminar todos os inimigos"
		"ELIMINATE_COUNT":          return "Eliminar %d inimigos" % int(p.get("count", 1))
		"ELIMINATE_FAST":           return "Eliminar todos em até %ds" % int(p.get("time_limit", 60))
		"ELIMINATE_WITHOUT_DAMAGE": return "Eliminar todos sem tomar dano"
		"ELIMINATE_BODYTYPE":       return "Eliminar inimigos do tipo [%s]" % str(p.get("body_type", "?"))
		"LAST_STANDING":            return "Vença mantendo pelo menos 30% de HP"
		"SURVIVE_TIME":             return "Sobreviver por %ds" % int(p.get("duration", 60))
		"SURVIVE_LOW_HP":           return "Sobreviver com HP crítico por %ds" % int(p.get("duration", 15))
		"SURVIVE_WAVES":            return "Sobreviver por %d ondas" % int(p.get("waves", 2))
		_:                          return t if t != "" else "—"


func _pi_sep(parent: Control, color: Color) -> void:
	var sep                 := ColorRect.new()
	sep.color               = color
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	parent.add_child(sep)


func _pi_section(parent: Control, title: String) -> void:
	var lbl := Label.new()
	lbl.text = "— %s —" % title
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", _p.C_DIM)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter         = Control.MOUSE_FILTER_IGNORE
	parent.add_child(lbl)


func _pi_row(parent: Control, label: String, value: String,
		lbl_col: Color, val_col: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var lbl := Label.new()
	lbl.text = label + ":"
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", lbl_col)
	lbl.custom_minimum_size = Vector2(130, 0)
	lbl.vertical_alignment  = VERTICAL_ALIGNMENT_TOP
	row.add_child(lbl)
	var val := Label.new()
	val.text = value
	val.add_theme_font_size_override("font_size", 12)
	val.add_theme_color_override("font_color", val_col)
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.autowrap_mode         = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(val)


func _pi_block(parent: Control, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.80, 0.80, 0.90))
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.autowrap_mode         = TextServer.AUTOWRAP_WORD_SMART
	lbl.mouse_filter          = Control.MOUSE_FILTER_IGNORE
	parent.add_child(lbl)


func _pi_prompt(parent: Control, label: String, text: String) -> void:
	var lbl := Label.new()
	lbl.text = label + ":"
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", _p.C_DIM)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(lbl)
	var txt := Label.new()
	txt.text = text
	txt.add_theme_font_size_override("font_size", 10)
	txt.add_theme_color_override("font_color", Color(0.55, 0.55, 0.65))
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.autowrap_mode         = TextServer.AUTOWRAP_WORD_SMART
	txt.mouse_filter          = Control.MOUSE_FILTER_IGNORE
	parent.add_child(txt)
