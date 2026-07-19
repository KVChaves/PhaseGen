extends Control

const C_BG      = Color(0.04, 0.04, 0.10)
const C_YELLOW  = Color(1.00, 0.95, 0.00)
const C_CYAN    = Color(0.00, 1.00, 0.95)
const C_DIM     = Color(0.35, 0.35, 0.45)


func _ready() -> void:
	anchor_left   = 0.0
	anchor_top    = 0.0
	anchor_right  = 1.0
	anchor_bottom = 1.0
	offset_left   = 0.0
	offset_top    = 0.0
	offset_right  = 0.0
	offset_bottom = 0.0

	_build_ui()
	_load_and_display()


func _build_ui() -> void:
	# Background
	var bg = ColorRect.new()
	bg.color        = C_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.anchor_left  = 0.0; bg.anchor_top    = 0.0
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.offset_left  = 0.0; bg.offset_top    = 0.0
	bg.offset_right = 0.0; bg.offset_bottom = 0.0
	add_child(bg)

	# Scanlines — decorative only; count derived from current viewport height.
	var scan = Control.new()
	scan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scan.anchor_left  = 0.0; scan.anchor_top    = 0.0
	scan.anchor_right = 1.0; scan.anchor_bottom = 1.0
	scan.offset_left  = 0.0; scan.offset_top    = 0.0
	scan.offset_right = 0.0; scan.offset_bottom = 0.0
	add_child(scan)
	var si   = 0
	var vp_h = int(get_viewport_rect().size.y)
	while si < vp_h:
		var ln          = ColorRect.new()
		ln.color        = Color(0, 0, 0, 0.10)
		ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ln.anchor_left  = 0.0;        ln.anchor_right  = 1.0
		ln.anchor_top   = 0.0;        ln.anchor_bottom = 0.0
		ln.offset_top   = float(si);  ln.offset_bottom = float(si) + 1.0
		ln.offset_left  = 0.0;        ln.offset_right  = 0.0
		scan.add_child(ln)
		si += 3

	# Header strip — 70 px tall, pinned to the top edge.
	var header = ColorRect.new()
	header.color        = Color(0.06, 0.06, 0.16)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.anchor_left  = 0.0; header.anchor_top    = 0.0
	header.anchor_right = 1.0; header.anchor_bottom = 0.0
	header.offset_left  = 0.0; header.offset_top    = 0.0
	header.offset_right = 0.0; header.offset_bottom = 70.0
	add_child(header)

	# Title — historico.png image, left-aligned in the header.
	# Falls back to the text label if the texture can't be loaded.
	var title_tex := load("res://assets/ui/historico.png") as Texture2D
	if title_tex != null:
		var title_img          = TextureRect.new()
		title_img.texture      = title_tex
		title_img.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
		title_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		title_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_img.anchor_left   = 0.0;   title_img.anchor_top    = 0.0
		title_img.anchor_right  = 0.0;   title_img.anchor_bottom = 0.0
		title_img.offset_left   = 40.0;  title_img.offset_top    = 12.0
		title_img.offset_right  = 440.0; title_img.offset_bottom = 58.0
		add_child(title_img)
	else:
		var title = Label.new()
		title.text = "< HISTÓRICO DE FASES >"
		title.add_theme_font_size_override("font_size", 32)
		title.add_theme_color_override("font_color", C_YELLOW)
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.anchor_left   = 0.0;   title.anchor_top    = 0.0
		title.anchor_right  = 0.75;  title.anchor_bottom = 0.0
		title.offset_left   = 40.0;  title.offset_top    = 0.0
		title.offset_right  = 0.0;   title.offset_bottom = 70.0
		add_child(title)

	# Back button — pinned to the top-right corner.
	var back                 = TextureButton.new()
	back.name                = "BackBtn"
	back.texture_normal      = load("res://assets/ui/voltar.png") as Texture2D
	back.ignore_texture_size = true
	back.stretch_mode        = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	back.focus_mode          = Control.FOCUS_NONE
	UIEffects.apply_btn_hover(back)
	back.anchor_left   = 1.0;    back.anchor_top    = 0.0
	back.anchor_right  = 1.0;    back.anchor_bottom = 0.0
	back.offset_left   = -160.0; back.offset_top    = 17.0
	back.offset_right  = -40.0;  back.offset_bottom = 53.0
	back.pressed.connect(func():
		if back.disabled:
			return
		back.disabled = true
		Audio.play_click()
		SceneTransition.transition_to("res://scenes/main_menu.tscn")
	)
	add_child(back)

	# Separator line below header.
	var sep = ColorRect.new()
	sep.color        = C_CYAN
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sep.anchor_left  = 0.0; sep.anchor_top    = 0.0
	sep.anchor_right = 1.0; sep.anchor_bottom = 0.0
	sep.offset_left  = 0.0; sep.offset_top    = 70.0
	sep.offset_right = 0.0; sep.offset_bottom = 71.0
	add_child(sep)

	# Scrollable list — fills between the header (y=71) and the bottom edge.
	var scroll                    = ScrollContainer.new()
	scroll.name                   = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.anchor_left   = 0.0;  scroll.anchor_top    = 0.0
	scroll.anchor_right  = 1.0;  scroll.anchor_bottom = 1.0
	scroll.offset_left   = 40.0; scroll.offset_top    = 90.0
	scroll.offset_right  = -40.0; scroll.offset_bottom = 0.0
	add_child(scroll)

	var vbox = VBoxContainer.new()
	vbox.name = "List"
	vbox.add_theme_constant_override("separation", 12)
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)

	# Empty-state placeholder — centered inside the scroll area.
	var center = CenterContainer.new()
	center.name         = "EmptyCenter"
	center.visible      = false
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical   = Control.SIZE_EXPAND_FILL
	vbox.add_child(center)

	var empty_lbl = Label.new()
	empty_lbl.text = "Nenhuma fase jogada ainda."
	empty_lbl.add_theme_font_size_override("font_size", 20)
	empty_lbl.add_theme_color_override("font_color", C_DIM)
	empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(empty_lbl)


func _load_and_display() -> void:
	var history = _load_history()
	var vbox    = get_node("Scroll/List")

	if history.is_empty():
		get_node("Scroll/List/EmptyCenter").visible = true
		return

	# Pre-insert one placeholder Node per entry so each row's visual slot is reserved
	# in sorted order before any async callbacks fire. Callbacks move the row into the
	# slot's index then free the slot — order is preserved regardless of callback timing.
	var slots : Array = []
	for _entry in history:
		var slot = Node.new()
		vbox.add_child(slot)
		slots.append(slot)

	for i in range(history.size()):
		var entry     = history[i]
		var phase_id  = entry["id"]
		var result    = entry.get("result", null)
		var played_at = entry.get("played_at", "")
		var slot      = slots[i]
		CacheManager.get_phase(phase_id, func(data):
			if not is_instance_valid(self) or not is_instance_valid(vbox):
				return
			var pos : int = slot.get_index() if is_instance_valid(slot) else vbox.get_child_count()
			if is_instance_valid(slot):
				slot.queue_free()
			if data == null:
				return
			var row = _make_row(data, result, played_at)
			vbox.add_child(row)
			vbox.move_child(row, pos)
		)


func _make_row(data: Dictionary, result, played_at: String = "") -> PanelContainer:
	var phase     = data.get("phase", {})
	var biome     = phase.get("biome", "unknown")
	var date      = played_at.substr(0, 10) if played_at != "" else phase.get("created_at", "").substr(0, 10)
	var biome_col = _biome_color(biome)

	var enemy      = data.get("enemy", {})
	var enemy_name = str(enemy.get("name",
		enemy.get("enemy_name",
		enemy.get("body_type", biome)))).to_upper()

	var row = PanelContainer.new()
	row.custom_minimum_size   = Vector2(0, 60)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var style          = StyleBoxFlat.new()
	style.bg_color     = Color(0.07, 0.07, 0.14)
	style.border_color = biome_col
	style.set_border_width_all(1)
	style.set_border_width(SIDE_LEFT, 4)
	row.add_theme_stylebox_override("panel", style)

	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left",  16)
	margin.add_theme_constant_override("margin_right", 16)
	row.add_child(margin)

	var hbox = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	margin.add_child(hbox)

	var name_lbl = Label.new()
	name_lbl.text = "▸ " + enemy_name
	name_lbl.add_theme_font_size_override("font_size", 20)
	name_lbl.add_theme_color_override("font_color", biome_col)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.vertical_alignment    = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(name_lbl)

	var result_text  : String
	var result_color : Color
	match result:
		"victory":
			result_text  = "[ VITÓRIA ]"
			result_color = Color(0.20, 1.00, 0.50)
		"defeat":
			result_text  = "[ DERROTA ]"
			result_color = Color(1.00, 0.20, 0.20)
		_:
			result_text  = "[ --- ]"
			result_color = C_DIM

	var result_lbl = Label.new()
	result_lbl.text = result_text
	result_lbl.add_theme_font_size_override("font_size", 14)
	result_lbl.add_theme_color_override("font_color", result_color)
	result_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(result_lbl)

	var date_lbl = Label.new()
	date_lbl.text = date
	date_lbl.add_theme_font_size_override("font_size", 12)
	date_lbl.add_theme_color_override("font_color", C_DIM)
	date_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(date_lbl)

	return row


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
		_:            return Color(0.0,  1.0,  0.95)


func _load_history() -> Array:
	var file_path = "user://history.json"
	if not FileAccess.file_exists(file_path):
		return []
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return []
	var json  = JSON.new()
	json.parse(file.get_as_text())
	file.close()
	if not json.data is Array:
		return []
	# Migrate old format (array of ID strings) to new format (array of dicts)
	var result: Array = []
	for entry in json.data:
		if entry is String:
			result.append({"id": entry, "result": null})
		elif entry is Dictionary and entry.has("id"):
			result.append(entry)
	# ISO 8601 strings sort lexicographically = chronologically, so plain string
	# comparison is correct. Entries without played_at sort to the end.
	result.sort_custom(func(a, b):
		return a.get("played_at", "") > b.get("played_at", "")
	)
	return result
