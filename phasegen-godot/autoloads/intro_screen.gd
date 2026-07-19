extends Node
# Asset paths updated: IFBA.png moved to assets/ui/

const FADE_IN  : float = 1.5
const HOLD     : float = 14.0
const FADE_OUT : float = 1.5

const TEXT = \
"O PhaseGen é um trabalho de conclusão de curso desenvolvido por Kayran Chaves, " + \
"discente do curso de Análise e Desenvolvimento de Sistemas do Instituto Federal de " + \
"Educação, Ciência e Tecnologia da Bahia, sob orientação do Prof. Antônio Carlos.\n\n" + \
"O projeto investiga a viabilidade da integração entre modelos de linguagem de larga " + \
"escala e modelos de difusão em um pipeline automatizado de geração procedural de " + \
"conteúdo para jogos digitais, tendo como produto a materialização dessa proposta " + \
"em um jogo funcional do gênero beat-em-up 2D."

var _canvas  : CanvasLayer
var _overlay : Control
var _tween   : Tween
var _done    : bool = false


func _ready() -> void:
	# Apply display settings via code so exported builds always honour them,
	# regardless of whether the project.godot values survived the export preset.
	var root = get_tree().root
	root.content_scale_mode   = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size   = Vector2i(1366, 768)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

	# Must process even while tree is paused so tweens and input still work.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	# Pause everything else so nothing in the main scene is interactive.
	get_tree().paused = true
	_run_sequence()


func _build_ui() -> void:
	_canvas              = CanvasLayer.new()
	_canvas.layer        = 128
	_canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_canvas)

	# Permanent black backdrop — covers the menu instantly, never fades.
	var blocker          = ColorRect.new()
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.color        = Color(0.0, 0.0, 0.0, 1.0)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.add_child(blocker)

	# Content container — fades in on top of the black backdrop.
	_overlay                 = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter    = Control.MOUSE_FILTER_IGNORE
	_overlay.process_mode    = Node.PROCESS_MODE_ALWAYS
	_overlay.modulate        = Color(1, 1, 1, 0)
	_canvas.add_child(_overlay)

	var center          = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(center)

	var vbox                    = VBoxContainer.new()
	vbox.alignment              = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 32)
	vbox.mouse_filter           = Control.MOUSE_FILTER_IGNORE
	center.add_child(vbox)

	var logo_tex = load("res://assets/ui/IFBA.png") as Texture2D
	if logo_tex != null:
		var logo              = TextureRect.new()
		logo.texture          = logo_tex
		logo.stretch_mode     = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(0, 30)
		logo.mouse_filter     = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(logo)

	var label                       = Label.new()
	label.text                      = TEXT
	label.autowrap_mode             = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment      = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size       = Vector2(700, 0)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.96, 1.0))
	label.mouse_filter              = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(label)

	var skip_label                      = Label.new()
	skip_label.text                     = "Pressione qualquer tecla para pular"
	skip_label.horizontal_alignment     = HORIZONTAL_ALIGNMENT_CENTER
	skip_label.add_theme_font_size_override("font_size", 13)
	skip_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65, 1.0))
	skip_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	skip_label.offset_top    = -48.0
	skip_label.offset_bottom = -16.0
	skip_label.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(skip_label)


func _run_sequence() -> void:
	_tween = create_tween()
	_tween.tween_property(_overlay, "modulate", Color(1, 1, 1, 1), FADE_IN)
	_tween.tween_interval(HOLD)
	_tween.tween_property(_overlay, "modulate", Color(1, 1, 1, 0), FADE_OUT)
	_tween.tween_callback(_finish)


func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	var is_key    = event is InputEventKey        and event.pressed and not event.echo
	var is_mouse  = event is InputEventMouseButton and event.pressed
	var is_joypad = event is InputEventJoypadButton and event.pressed
	if not (is_key or is_mouse or is_joypad):
		return
	get_viewport().set_input_as_handled()
	_skip()


func _skip() -> void:
	if _done:
		return
	_done = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_overlay, "modulate", Color(1, 1, 1, 0), 0.4)
	_tween.tween_callback(_finish)


func _finish() -> void:
	_done = true
	get_tree().paused = false
	queue_free()
