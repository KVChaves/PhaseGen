extends CanvasLayer

const C_BG      = Color(0.04, 0.04, 0.10, 0.85)
const C_YELLOW  = Color(1.00, 0.95, 0.00)
const C_CYAN    = Color(0.00, 1.00, 0.95)
const C_RED     = Color(1.00, 0.20, 0.20)
const C_DIM     = Color(0.35, 0.35, 0.45)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# 50 = above gameplay CanvasLayers (5–12) but below the CRT monitor bezel (120)
	layer   = 50
	visible = false
	_build_ui()


func _build_ui() -> void:
	var W = get_viewport().get_visible_rect().size.x
	var H = get_viewport().get_visible_rect().size.y

	# Fundo semitransparente
	var bg       = ColorRect.new()
	bg.color     = C_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# Painel central
	var panel        = PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 280)
	var style        = StyleBoxFlat.new()
	style.bg_color   = Color(0.06, 0.06, 0.14)
	style.border_color = C_CYAN
	style.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", style)
	# Anchor to screen center; offsets define the panel extents around that point.
	panel.anchor_left   = 0.5;  panel.anchor_right  = 0.5
	panel.anchor_top    = 0.5;  panel.anchor_bottom = 0.5
	panel.offset_left   = -160; panel.offset_right  = 160
	panel.offset_top    = -140; panel.offset_bottom = 140
	add_child(panel)

	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	var margin = MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   24)
	margin.add_theme_constant_override("margin_right",  24)
	margin.add_theme_constant_override("margin_top",    24)
	margin.add_theme_constant_override("margin_bottom", 24)
	margin.add_child(vbox)
	panel.add_child(margin)

	# Título
	var title      = Label.new()
	title.text     = "|| PAUSADO"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", C_YELLOW)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Separador
	var sep       = ColorRect.new()
	sep.color     = C_CYAN
	sep.custom_minimum_size = Vector2(0, 1)
	vbox.add_child(sep)

	# Botão continuar
	vbox.add_child(_make_btn("[ CONTINUAR ]", C_CYAN, _on_continue))

	# Botão seleção de fases
	vbox.add_child(_make_btn("[ SELEÇÃO DE FASES ]", C_YELLOW, _on_phase_select))

	# Botão fechar jogo
	vbox.add_child(_make_btn("[ FECHAR JOGO ]", C_RED, _on_quit))

	# Dica de teclado
	var hint      = Label.new()
	hint.text     = "ESC — continuar"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", C_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)


func _make_btn(text: String, color: Color, callback: Callable) -> Button:
	var btn      = Button.new()
	btn.text     = text
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", color)

	var normal        = StyleBoxFlat.new()
	normal.bg_color   = Color(0.08, 0.08, 0.18)
	normal.border_color = color
	normal.set_border_width_all(1)
	btn.add_theme_stylebox_override("normal", normal)

	var hover         = StyleBoxFlat.new()
	hover.bg_color    = Color(color.r * 0.2, color.g * 0.2, color.b * 0.2)
	hover.border_color = color
	hover.set_border_width_all(2)
	btn.add_theme_stylebox_override("hover", hover)

	btn.pressed.connect(callback)
	return btn


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Audio.play_click()
		if visible:
			_on_continue()
		else:
			_open()


func _open() -> void:
	visible           = true
	get_tree().paused = true


func _on_continue() -> void:
	Audio.play_click()
	visible           = false
	get_tree().paused = false


func _on_phase_select() -> void:
	Audio.play_click()
	get_tree().paused = false
	SceneTransition.transition_to("res://scenes/phase_menu.tscn")


func _on_quit() -> void:
	Audio.play_click()
	get_tree().paused = false
	get_tree().quit()
