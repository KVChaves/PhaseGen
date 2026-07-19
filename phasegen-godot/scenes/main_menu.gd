extends Control

const C_BG     = Color(0.04, 0.04, 0.10)
const C_YELLOW = Color(1.00, 0.95, 0.00)
const C_CYAN   = Color(0.00, 1.00, 0.95)
const C_DIM    = Color(0.35, 0.35, 0.45)
const C_WHITE  = Color(0.90, 0.90, 0.90)

const BACKGROUND_DIR = "res://assets/ui/background_menu"
const SLIDE_DURATION = 5.0   # seconds each background image stays fully visible
const FADE_DURATION  = 1.5   # seconds for the crossfade between images

# Right-column menu layout — constants shared between _build_ui and _update_cursor
const MENU_BTN_H   : float = 62.0   # button height in px
const MENU_BTN_GAP : float = 105.0  # top-to-top spacing between buttons in px
const MENU_AL      : float = 0.58   # anchor_left of the menu column
const MENU_AR      : float = 0.97   # anchor_right of the menu column
const MENU_AT      : float = 0.31   # anchor_top  for the first button row

var _cursor_idx    : int   = 0
var _cursor_vis    : bool  = true
var _cursor_timer  : float = 0.0
var _option_buttons: Array = []
var _navigating    : bool  = false

var _bg_slides     : Array = []   # two stacked TextureRect nodes used for the crossfade
var _bg_images     : Array = []   # Texture2D list loaded from BACKGROUND_DIR
var _bg_visible    : int   = 0    # index into _bg_slides of the fully-opaque slide
var _bg_image_idx  : int   = 0    # index into _bg_images shown on the visible slide
var _bg_timer      : Timer

var _cursor_marker : Label = null   # ▸ glyph that tracks the selected option


func _ready() -> void:
	anchor_left   = 0.0
	anchor_top    = 0.0
	anchor_right  = 1.0
	anchor_bottom = 1.0
	offset_left   = 0.0
	offset_top    = 0.0
	offset_right  = 0.0
	offset_bottom = 0.0
	get_tree().root.size_changed.connect(_on_resized)
	_build_ui()


func _exit_tree() -> void:
	if get_tree() and get_tree().root.size_changed.is_connected(_on_resized):
		get_tree().root.size_changed.disconnect(_on_resized)


func _on_resized() -> void:
	_option_buttons.clear()
	_cursor_marker = null
	for child in get_children():
		child.free()
	_build_ui()


func _build_ui() -> void:
	# ── Solid fallback background ──────────────────────────────────── #
	var bg = ColorRect.new()
	bg.color        = C_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.anchor_left  = 0.0; bg.anchor_top    = 0.0
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.offset_left  = 0.0; bg.offset_top    = 0.0
	bg.offset_right = 0.0; bg.offset_bottom = 0.0
	add_child(bg)

	# ── Full-bleed slideshow (covers entire screen) ────────────────── #
	var bg_slides = Control.new()
	bg_slides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_slides.anchor_left  = 0.0; bg_slides.anchor_top    = 0.0
	bg_slides.anchor_right = 1.0; bg_slides.anchor_bottom = 1.0
	bg_slides.offset_left  = 0.0; bg_slides.offset_top    = 0.0
	bg_slides.offset_right = 0.0; bg_slides.offset_bottom = 0.0
	add_child(bg_slides)
	_setup_background_slideshow(bg_slides)

	# ── Scanlines ─────────────────────────────────────────────────── #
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
		ln.color        = Color(0, 0, 0, 0.12)
		ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ln.anchor_left  = 0.0;        ln.anchor_right  = 1.0
		ln.anchor_top   = 0.0;        ln.anchor_bottom = 0.0
		ln.offset_top   = float(si);  ln.offset_bottom = float(si) + 1.0
		ln.offset_left  = 0.0;        ln.offset_right  = 0.0
		scan.add_child(ln)
		si += 3

	# ── Right-side legibility gradient ────────────────────────────── #
	# Fades from transparent at the left edge of the menu zone to near-opaque
	# dark at the right edge, ensuring text is readable over any background.
	var grad_sh      = Shader.new()
	grad_sh.code     = """
shader_type canvas_item;
void fragment() {
    float t = smoothstep(0.0, 0.85, UV.x);
    COLOR   = vec4(0.01, 0.01, 0.06, t * 0.85);
}
"""
	var grad_mat     = ShaderMaterial.new()
	grad_mat.shader  = grad_sh
	var grad         = ColorRect.new()
	grad.color       = Color.WHITE
	grad.material    = grad_mat
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grad.anchor_left  = 0.40; grad.anchor_top    = 0.0
	grad.anchor_right = 1.0;  grad.anchor_bottom = 1.0
	grad.offset_left  = 0.0;  grad.offset_top    = 0.0
	grad.offset_right = 0.0;  grad.offset_bottom = 0.0
	add_child(grad)

	# ── Border ────────────────────────────────────────────────────── #
	_build_border()

	# ── Logo — above menu column ──────────────────────────────────── #
	var logo          = TextureRect.new()
	logo.texture      = load("res://assets/ui/phasegen.png") as Texture2D
	logo.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.anchor_left  = MENU_AL; logo.anchor_top    = MENU_AT
	logo.anchor_right = MENU_AR; logo.anchor_bottom = MENU_AT
	logo.offset_left  = 0.0;     logo.offset_top    = -118.0
	logo.offset_right = 0.0;     logo.offset_bottom = -24.0
	add_child(logo)

	# ── Thin rules above and below the menu column ───────────────── #
	for _off in [[-14.0, -13.0], [float(3) * MENU_BTN_GAP + MENU_BTN_H + 12.0,
								   float(3) * MENU_BTN_GAP + MENU_BTN_H + 13.0]]:
		var rule         = ColorRect.new()
		rule.color       = Color("#FF0055")
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule.anchor_left  = MENU_AL; rule.anchor_top    = MENU_AT
		rule.anchor_right = MENU_AR; rule.anchor_bottom = MENU_AT
		rule.offset_left  = 0.0; rule.offset_top    = _off[0]
		rule.offset_right = 0.0; rule.offset_bottom = _off[1]
		add_child(rule)

	# ── Menu image-buttons — right column ─────────────────────────── #
	var btn_paths = [
		"res://assets/ui/jogar.png",
		"res://assets/ui/historico.png",
		"res://assets/ui/creditos.png",
		"res://assets/ui/sair.png",
	]
	for i in range(btn_paths.size()):
		var btn                 = TextureButton.new()
		btn.texture_normal      = load(btn_paths[i]) as Texture2D
		btn.ignore_texture_size = true
		btn.stretch_mode        = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		btn.focus_mode          = Control.FOCUS_NONE
		btn.anchor_left         = MENU_AL; btn.anchor_top    = MENU_AT
		btn.anchor_right        = MENU_AR; btn.anchor_bottom = MENU_AT
		btn.offset_left         = 0.0; btn.offset_top    = float(i) * MENU_BTN_GAP
		btn.offset_right        = 0.0; btn.offset_bottom = float(i) * MENU_BTN_GAP + MENU_BTN_H

		var idx = i
		btn.pressed.connect(func():
			if _navigating:
				return
			_cursor_idx = idx
			_update_cursor()
			Audio.play_click()
			_confirm()
		)
		btn.mouse_entered.connect(func():
			if not _navigating:
				_cursor_idx = idx
				_update_cursor()
		)
		add_child(btn)
		_option_buttons.append(btn)

	# ── ▸ cursor marker — moves vertically to track the selected option #
	var marker = Label.new()
	marker.text = "▸"
	marker.add_theme_font_size_override("font_size", 22)
	marker.add_theme_color_override("font_color", C_YELLOW)
	marker.mouse_filter      = Control.MOUSE_FILTER_IGNORE
	marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	marker.anchor_left       = MENU_AL; marker.anchor_top    = MENU_AT
	marker.anchor_right      = MENU_AL; marker.anchor_bottom = MENU_AT
	marker.offset_left       = -28.0; marker.offset_top    = 0.0
	marker.offset_right      = -4.0;  marker.offset_bottom = MENU_BTN_H
	add_child(marker)
	_cursor_marker = marker

	# ── Footer hint — bottom-left, very small ─────────────────────── #
	var footer = Label.new()
	footer.text = "↑↓  NAVEGAR     ENTER  CONFIRMAR"
	footer.add_theme_font_size_override("font_size", 10)
	footer.add_theme_color_override("font_color", C_DIM)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	footer.anchor_left   = 0.0;  footer.anchor_top    = 1.0
	footer.anchor_right  = 0.55; footer.anchor_bottom = 1.0
	footer.offset_left   = 22.0; footer.offset_top    = -40.0
	footer.offset_right  = 0.0;  footer.offset_bottom = -26.0
	add_child(footer)

	_update_cursor()


func _build_border() -> void:
	var thickness = 3
	var margin    = 12
	var color     = Color("#FF0055")

	_border_rect(color, 0.0, 0.0, 1.0, 0.0,
		float(margin), float(margin), float(-margin), float(margin + thickness))
	_border_rect(color, 0.0, 1.0, 1.0, 1.0,
		float(margin), float(-margin - thickness), float(-margin), float(-margin))
	_border_rect(color, 0.0, 0.0, 0.0, 1.0,
		float(margin), float(margin), float(margin + thickness), float(-margin))
	_border_rect(color, 1.0, 0.0, 1.0, 1.0,
		float(-margin - thickness), float(margin), float(-margin), float(-margin))


func _border_rect(color: Color,
		al: float, at: float, ar: float, ab: float,
		ol: float, ot: float, or_: float, ob: float) -> void:
	var r = ColorRect.new()
	r.color        = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.anchor_left   = al; r.anchor_top    = at
	r.anchor_right  = ar; r.anchor_bottom = ab
	r.offset_left   = ol; r.offset_top    = ot
	r.offset_right  = or_; r.offset_bottom = ob
	add_child(r)


# ------------------------------------------------------------------ #
# Cursor (blink + ▸ marker tracking)
# ------------------------------------------------------------------ #
func _update_cursor() -> void:
	for i in range(_option_buttons.size()):
		if i == _cursor_idx:
			_option_buttons[i].modulate = Color(1, 1, 1, 1) if _cursor_vis else Color(0.68, 0.68, 0.68, 1)
		else:
			_option_buttons[i].modulate = Color(0.36, 0.36, 0.36, 1)

	if is_instance_valid(_cursor_marker):
		var y : float = float(_cursor_idx) * MENU_BTN_GAP
		_cursor_marker.offset_top    = y
		_cursor_marker.offset_bottom = y + MENU_BTN_H
		_cursor_marker.modulate      = Color(1, 1, 1, 1) if _cursor_vis else Color(0.45, 0.45, 0.45, 1)


func _process(delta: float) -> void:
	_cursor_timer += delta
	if _cursor_timer >= 0.5:
		_cursor_timer = 0.0
		_cursor_vis   = !_cursor_vis
		_update_cursor()


# ------------------------------------------------------------------ #
# Input
# ------------------------------------------------------------------ #
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_UP:
				_cursor_idx = (_cursor_idx - 1 + _option_buttons.size()) % _option_buttons.size()
				_update_cursor()
				Audio.play_click()
			KEY_DOWN:
				_cursor_idx = (_cursor_idx + 1) % _option_buttons.size()
				_update_cursor()
				Audio.play_click()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				Audio.play_click()
				_confirm()


func _confirm() -> void:
	if _navigating:
		return
	match _cursor_idx:
		0:
			_navigating = true
			SceneTransition.transition_to("res://scenes/phase_menu.tscn")
		1:
			_navigating = true
			SceneTransition.transition_to("res://scenes/history.tscn")
		2:
			_show_credits()
		3:
			_navigating = true
			get_tree().quit()


func _show_credits() -> void:
	var node := Node.new()
	node.set_script(load("res://autoloads/intro_screen.gd"))
	add_child(node)


# ------------------------------------------------------------------ #
# Slideshow background — logic unchanged, only called from _build_ui
# ------------------------------------------------------------------ #
func _setup_background_slideshow(parent: Control) -> void:
	_bg_slides    = []
	_bg_images    = _load_background_images()
	_bg_visible   = 0
	_bg_image_idx = 0

	for i in range(2):
		var slide := TextureRect.new()
		slide.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
		slide.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		slide.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slide.anchor_left   = 0.0; slide.anchor_top    = 0.0
		slide.anchor_right  = 1.0; slide.anchor_bottom = 1.0
		slide.offset_left   = 0.0; slide.offset_top    = 0.0
		slide.offset_right  = 0.0; slide.offset_bottom = 0.0
		slide.modulate = Color(1, 1, 1, 0)
		parent.add_child(slide)
		_bg_slides.append(slide)

	if _bg_images.is_empty():
		return  # no images — the plain dark background shows through

	_bg_slides[0].texture  = _bg_images[0]
	_bg_slides[0].modulate = Color(1, 1, 1, 1)

	if _bg_images.size() <= 1:
		return  # single image — display statically, no transition

	_bg_timer           = Timer.new()
	_bg_timer.wait_time = SLIDE_DURATION
	_bg_timer.one_shot  = false
	_bg_timer.autostart = true
	_bg_timer.timeout.connect(_on_bg_slide_timeout)
	add_child(_bg_timer)


func _load_background_images() -> Array:
	const IMG_EXTS := ["png", "jpg", "jpeg", "webp", "bmp"]
	var seen : Dictionary = {}
	var entries : Array = []
	var dir := DirAccess.open(BACKGROUND_DIR)
	if dir == null:
		return entries

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir():
			# In exported builds the source image is stripped from the .pck and
			# replaced by an import marker ("name.png.import" / "name.png.remap").
			# The editor still sees the raw "name.png". Strip those suffixes so we
			# recover the loadable resource path in both cases, deduping the two
			# entries the editor shows for the same image.
			var base := file_name
			if base.ends_with(".import"):
				base = base.trim_suffix(".import")
			elif base.ends_with(".remap"):
				base = base.trim_suffix(".remap")
			var ext := base.get_extension().to_lower()
			if ext in IMG_EXTS and not seen.has(base):
				seen[base] = true
				entries.append(base)
		file_name = dir.get_next()
	dir.list_dir_end()

	entries.sort()

	var images : Array = []
	for fname in entries:
		var tex := load("%s/%s" % [BACKGROUND_DIR, fname]) as Texture2D
		if tex != null:
			images.append(tex)
	return images


func _on_bg_slide_timeout() -> void:
	if _bg_images.size() <= 1:
		return

	var hidden_idx := 1 - _bg_visible
	_bg_image_idx   = (_bg_image_idx + 1) % _bg_images.size()

	var incoming : TextureRect = _bg_slides[hidden_idx]
	incoming.texture  = _bg_images[_bg_image_idx]
	incoming.modulate = Color(1, 1, 1, 0)
	incoming.get_parent().move_child(incoming, incoming.get_parent().get_child_count() - 1)

	var tween := create_tween()
	tween.tween_property(incoming, "modulate:a", 1.0, FADE_DURATION)
	tween.finished.connect(func():
		_bg_visible = hidden_idx
	)
