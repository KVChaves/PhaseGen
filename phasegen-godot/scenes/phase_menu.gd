extends Control

const C_BG     = Color(0.04, 0.04, 0.10)
const C_YELLOW = Color(1.00, 0.95, 0.00)
const C_CYAN   = Color(0.00, 1.00, 0.95)
const C_WHITE  = Color(0.90, 0.90, 0.90)
const C_DIM    = Color(0.35, 0.35, 0.45)

const PHASES_PER_PAGE = 6
const COLS            = 3
const CARD_W          = 260
const CARD_H          = 190
const PREVIEW_H       = 120
const GAP             = 16

var _all_phases      : Array      = []
var _current_page    : int        = 0
var _page_generation : int        = 0  # incremented each _show_page; stale callbacks are ignored
var _phases_ready    : bool       = false  # true once get_phases returns

var _center_container : CenterContainer
var _grid             : GridContainer
var _page_cover       : Control    # full-area overlay shown while thumbnails load
var _page_label       : Label
var _prev_btn         : TextureButton
var _next_btn         : TextureButton
var _loading_img      : TextureRect   # carregando.png while get_phases is pending
var _empty_lbl        : Label         # shown when no phases exist

# ── Character picker state ("Escolher" option) ──────────────────────── #
var _char_all_phases     : Array  = []
var _char_current_page   : int    = 0
var _char_page_generation: int    = 0
var _char_target_phase_id: String = ""
var _char_center      : CenterContainer
var _char_grid        : GridContainer
var _char_page_cover  : Control
var _char_page_label  : Label
var _char_prev_btn    : TextureButton
var _char_next_btn    : TextureButton
var _char_canvas      : CanvasLayer

# Sub-script nodes
var _grid_script  : Node = null
var _cache        : Node = null


func _ready() -> void:
	# Explicitly fill the viewport — do not rely on editor presets surviving export.
	anchor_left   = 0.0
	anchor_top    = 0.0
	anchor_right  = 1.0
	anchor_bottom = 1.0
	offset_left   = 0.0
	offset_top    = 0.0
	offset_right  = 0.0
	offset_bottom = 0.0

	_grid_script = preload("res://scenes/phase_menu_grid.gd").new()
	_grid_script.name = "PhaseMenuGrid"
	add_child(_grid_script)
	_grid_script.setup(self)

	_cache = preload("res://scenes/phase_menu_cache.gd").new()
	_cache.name = "PhaseMenuCache"
	add_child(_cache)
	_cache.setup(self)

	get_tree().root.size_changed.connect(_on_resized)
	_build_ui()
	CacheManager.get_phases(func(phases):
		_phases_ready = true
		if phases == null or phases.is_empty():
			_show_empty()
			return
		_all_phases = phases
		if is_instance_valid(_loading_img):
			_loading_img.visible = false
		_show_page(0)
	)


func _exit_tree() -> void:
	if get_tree() and get_tree().root.size_changed.is_connected(_on_resized):
		get_tree().root.size_changed.disconnect(_on_resized)


func _on_resized() -> void:
	for child in get_children():
		if child == _grid_script or child == _cache:
			continue
		child.free()
	_build_ui()
	if not _phases_ready:
		pass
	elif _all_phases.is_empty():
		_show_empty()
	else:
		_loading_img.visible = false
		_show_page(_current_page)


# ------------------------------------------------------------------ #
# UI scaffold
# ------------------------------------------------------------------ #
func _build_ui() -> void:
	# No hardcoded pixel positions. Every element is placed with anchors
	# (0.0–1.0 fractions of the parent rect) + fixed offsets for margins/sizes.

	# ── Background ────────────────────────────────────────────────────── #
	var bg = ColorRect.new()
	bg.color        = C_BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.anchor_left  = 0.0; bg.anchor_top    = 0.0
	bg.anchor_right = 1.0; bg.anchor_bottom = 1.0
	bg.offset_left  = 0.0; bg.offset_top    = 0.0
	bg.offset_right = 0.0; bg.offset_bottom = 0.0
	add_child(bg)

	# Scanlines — visual only; generated at current virtual height.
	var scan = Control.new()
	scan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scan.anchor_left  = 0.0; scan.anchor_top    = 0.0
	scan.anchor_right = 1.0; scan.anchor_bottom = 1.0
	scan.offset_left  = 0.0; scan.offset_top    = 0.0
	scan.offset_right = 0.0; scan.offset_bottom = 0.0
	add_child(scan)
	var si    = 0
	var vp_h  = int(get_viewport_rect().size.y)
	while si < vp_h:
		var ln         = ColorRect.new()
		ln.color       = Color(0, 0, 0, 0.10)
		ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ln.anchor_left  = 0.0;        ln.anchor_right  = 1.0
		ln.anchor_top   = 0.0;        ln.anchor_bottom = 0.0
		ln.offset_top   = float(si);  ln.offset_bottom = float(si) + 1.0
		ln.offset_left  = 0.0;        ln.offset_right  = 0.0
		scan.add_child(ln)
		si += 3

	# ── Header — top-wide strip, 70 px tall ───────────────────────────── #
	var hdr = Control.new()
	hdr.anchor_left   = 0.0; hdr.anchor_top    = 0.0
	hdr.anchor_right  = 1.0; hdr.anchor_bottom = 0.0
	hdr.offset_left   = 0.0; hdr.offset_top    = 0.0
	hdr.offset_right  = 0.0; hdr.offset_bottom = 70.0
	add_child(hdr)

	var hdr_bg = ColorRect.new()
	hdr_bg.color       = Color(0.06, 0.06, 0.16)
	hdr_bg.anchor_left  = 0.0; hdr_bg.anchor_top    = 0.0
	hdr_bg.anchor_right = 1.0; hdr_bg.anchor_bottom = 1.0
	hdr_bg.offset_left  = 0.0; hdr_bg.offset_top    = 0.0
	hdr_bg.offset_right = 0.0; hdr_bg.offset_bottom = 0.0
	hdr.add_child(hdr_bg)

	var title_img          = TextureRect.new()
	title_img.texture      = load("res://assets/ui/selecionar_fase.png") as Texture2D
	title_img.expand_mode  = TextureRect.EXPAND_IGNORE_SIZE
	title_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_img.anchor_left   = 0.0; title_img.anchor_top    = 0.0
	title_img.anchor_right  = 1.0; title_img.anchor_bottom = 1.0
	title_img.offset_left   = 0.0; title_img.offset_top    = 0.0
	title_img.offset_right  = 0.0; title_img.offset_bottom = 0.0
	hdr.add_child(title_img)

	var back                 = TextureButton.new()
	back.texture_normal      = load("res://assets/ui/voltar.png") as Texture2D
	back.ignore_texture_size = true
	back.stretch_mode        = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	back.focus_mode          = Control.FOCUS_NONE
	UIEffects.apply_btn_hover(back)
	back.anchor_left   = 1.0;    back.anchor_top    = 0.5
	back.anchor_right  = 1.0;    back.anchor_bottom = 0.5
	back.offset_left   = -160.0; back.offset_top    = -18.0
	back.offset_right  = -40.0;  back.offset_bottom = 18.0
	back.pressed.connect(func():
		if back.disabled: return
		back.disabled = true
		Audio.play_click()
		SceneTransition.transition_to("res://scenes/main_menu.tscn")
	)
	hdr.add_child(back)

	# Header bottom rule
	var sep = ColorRect.new()
	sep.color        = C_CYAN
	sep.anchor_left  = 0.0;  sep.anchor_top    = 0.0
	sep.anchor_right = 1.0;  sep.anchor_bottom = 0.0
	sep.offset_left  = 0.0;  sep.offset_top    = 70.0
	sep.offset_right = 0.0;  sep.offset_bottom = 71.0
	add_child(sep)

	# ── Pagination bar — bottom-wide strip, 51 px tall ────────────────── #
	var pag_sep = ColorRect.new()
	pag_sep.color       = C_DIM
	pag_sep.anchor_left  = 0.0;   pag_sep.anchor_top    = 1.0
	pag_sep.anchor_right = 1.0;   pag_sep.anchor_bottom = 1.0
	pag_sep.offset_left  = 0.0;   pag_sep.offset_top    = -51.0
	pag_sep.offset_right = 0.0;   pag_sep.offset_bottom = -50.0
	add_child(pag_sep)

	var pag = Control.new()
	pag.anchor_left   = 0.0;   pag.anchor_top    = 1.0
	pag.anchor_right  = 1.0;   pag.anchor_bottom = 1.0
	pag.offset_left   = 0.0;   pag.offset_top    = -50.0
	pag.offset_right  = 0.0;   pag.offset_bottom = 0.0
	add_child(pag)

	# Prev / label / next centred horizontally at anchor 0.5
	_prev_btn                 = TextureButton.new()
	_prev_btn.texture_normal  = load("res://assets/ui/anterior.png") as Texture2D
	_prev_btn.ignore_texture_size = true
	_prev_btn.stretch_mode    = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_prev_btn.focus_mode      = Control.FOCUS_NONE
	UIEffects.apply_btn_hover(_prev_btn)
	_prev_btn.anchor_left   = 0.5;    _prev_btn.anchor_top    = 0.5
	_prev_btn.anchor_right  = 0.5;    _prev_btn.anchor_bottom = 0.5
	_prev_btn.offset_left   = -260.0; _prev_btn.offset_top    = -17.0
	_prev_btn.offset_right  = -130.0; _prev_btn.offset_bottom = 17.0
	_prev_btn.pressed.connect(func():
		if _prev_btn.disabled: return
		_prev_btn.disabled = true
		_next_btn.disabled = true
		Audio.play_click()
		_show_page(_current_page - 1)
	)
	pag.add_child(_prev_btn)

	_page_label = Label.new()
	_page_label.add_theme_font_size_override("font_size", 15)
	_page_label.add_theme_color_override("font_color", C_WHITE)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_page_label.anchor_left   = 0.5;   _page_label.anchor_top    = 0.5
	_page_label.anchor_right  = 0.5;   _page_label.anchor_bottom = 0.5
	_page_label.offset_left   = -55.0; _page_label.offset_top    = -14.0
	_page_label.offset_right  = 55.0;  _page_label.offset_bottom = 14.0
	pag.add_child(_page_label)

	_next_btn                 = TextureButton.new()
	_next_btn.texture_normal  = load("res://assets/ui/proximo.png") as Texture2D
	_next_btn.ignore_texture_size = true
	_next_btn.stretch_mode    = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	_next_btn.focus_mode      = Control.FOCUS_NONE
	UIEffects.apply_btn_hover(_next_btn)
	_next_btn.anchor_left   = 0.5;   _next_btn.anchor_top    = 0.5
	_next_btn.anchor_right  = 0.5;   _next_btn.anchor_bottom = 0.5
	_next_btn.offset_left   = 130.0; _next_btn.offset_top    = -17.0
	_next_btn.offset_right  = 260.0; _next_btn.offset_bottom = 17.0
	_next_btn.pressed.connect(func():
		if _next_btn.disabled: return
		_prev_btn.disabled = true
		_next_btn.disabled = true
		Audio.play_click()
		_show_page(_current_page + 1)
	)
	pag.add_child(_next_btn)

	# ── Content area — fills between header (y=71) and pagination (y=H-51) ── #
	var content = Control.new()
	content.anchor_left   = 0.0;  content.anchor_top    = 0.0
	content.anchor_right  = 1.0;  content.anchor_bottom = 1.0
	content.offset_left   = 0.0;  content.offset_top    = 71.0
	content.offset_right  = 0.0;  content.offset_bottom = -51.0
	add_child(content)

	var title_w := get_viewport_rect().size.x - 210.0
	var loading_center          = CenterContainer.new()
	loading_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	loading_center.anchor_left  = 0.0; loading_center.anchor_top    = 0.0
	loading_center.anchor_right = 1.0; loading_center.anchor_bottom = 1.0
	loading_center.offset_left  = 0.0; loading_center.offset_top    = 0.0
	loading_center.offset_right = 0.0; loading_center.offset_bottom = 0.0
	content.add_child(loading_center)

	_loading_img                     = TextureRect.new()
	_loading_img.texture             = load("res://assets/ui/carregando.png") as Texture2D
	_loading_img.expand_mode         = TextureRect.EXPAND_IGNORE_SIZE
	_loading_img.stretch_mode        = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_loading_img.custom_minimum_size = Vector2(title_w, 70.0)
	_loading_img.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	loading_center.add_child(_loading_img)

	_empty_lbl = Label.new()
	_empty_lbl.add_theme_font_size_override("font_size", 18)
	_empty_lbl.add_theme_color_override("font_color", C_DIM)
	_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_empty_lbl.anchor_left   = 0.0; _empty_lbl.anchor_top    = 0.0
	_empty_lbl.anchor_right  = 1.0; _empty_lbl.anchor_bottom = 1.0
	_empty_lbl.offset_left   = 0.0; _empty_lbl.offset_top    = 0.0
	_empty_lbl.offset_right  = 0.0; _empty_lbl.offset_bottom = 0.0
	_empty_lbl.visible = false
	content.add_child(_empty_lbl)

	_page_cover = Control.new()
	_page_cover.anchor_left   = 0.0; _page_cover.anchor_top    = 0.0
	_page_cover.anchor_right  = 1.0; _page_cover.anchor_bottom = 1.0
	_page_cover.offset_left   = 0.0; _page_cover.offset_top    = 0.0
	_page_cover.offset_right  = 0.0; _page_cover.offset_bottom = 0.0
	_page_cover.visible = false
	content.add_child(_page_cover)

	var cover_center          = CenterContainer.new()
	cover_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover_center.anchor_left  = 0.0; cover_center.anchor_top    = 0.0
	cover_center.anchor_right = 1.0; cover_center.anchor_bottom = 1.0
	cover_center.offset_left  = 0.0; cover_center.offset_top    = 0.0
	cover_center.offset_right = 0.0; cover_center.offset_bottom = 0.0
	_page_cover.add_child(cover_center)

	var cover_img                 = TextureRect.new()
	cover_img.texture             = load("res://assets/ui/carregando.png") as Texture2D
	cover_img.expand_mode         = TextureRect.EXPAND_IGNORE_SIZE
	cover_img.stretch_mode        = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cover_img.custom_minimum_size = Vector2(title_w, 70.0)
	cover_img.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	cover_center.add_child(cover_img)

	_center_container = CenterContainer.new()
	_center_container.anchor_left   = 0.0; _center_container.anchor_top    = 0.0
	_center_container.anchor_right  = 1.0; _center_container.anchor_bottom = 1.0
	_center_container.offset_left   = 0.0; _center_container.offset_top    = 0.0
	_center_container.offset_right  = 0.0; _center_container.offset_bottom = 0.0
	_center_container.visible = false
	content.add_child(_center_container)

	_grid         = GridContainer.new()
	_grid.name    = "Grid"
	_grid.columns = COLS
	_grid.add_theme_constant_override("h_separation", GAP)
	_grid.add_theme_constant_override("v_separation", GAP)
	_center_container.add_child(_grid)


# ------------------------------------------------------------------ #
# Pagination
# ------------------------------------------------------------------ #
func _show_page(page: int) -> void:
	for child in _grid.get_children():
		child.queue_free()

	if _all_phases.is_empty():
		_current_page = 0
		_page_generation += 1
		_page_label.text   = "0 / 0"
		_prev_btn.disabled = true
		_next_btn.disabled = true
		_prev_btn.modulate = UIEffects.DISABLED_MODULATE
		_next_btn.modulate = UIEffects.DISABLED_MODULATE
		_center_container.visible = true
		_page_cover.visible       = false
		return

	var total_pages = max(1, ceili(float(_all_phases.size()) / float(PHASES_PER_PAGE)))

	_current_page    = clamp(page, 0, total_pages - 1)
	_page_generation += 1
	var gen           = _page_generation

	_page_label.text   = "%d / %d" % [_current_page + 1, total_pages]
	_prev_btn.disabled = (_current_page == 0)
	_next_btn.disabled = (_current_page + 1 >= total_pages)
	_prev_btn.modulate = UIEffects.DISABLED_MODULATE if _prev_btn.disabled else UIEffects.NORMAL_MODULATE
	_next_btn.modulate = UIEffects.DISABLED_MODULATE if _next_btn.disabled else UIEffects.NORMAL_MODULATE

	var start = _current_page * PHASES_PER_PAGE
	var end   = min(start + PHASES_PER_PAGE, _all_phases.size())
	var count = end - start

	if count <= 0:
		_center_container.visible = true
		_page_cover.visible       = false
		return

	_center_container.visible = false
	_page_cover.visible       = true

	var pending    = [count]
	var page_cover = _page_cover
	var center_ctr = _center_container
	var on_card_ready = func():
		if gen != _page_generation:
			return
		if not is_instance_valid(page_cover):
			return
		pending[0] -= 1
		if pending[0] <= 0:
			page_cover.visible = false
			center_ctr.visible = true

	for i in range(start, end):
		_grid_script.create_card(_grid, _all_phases[i], on_card_ready)


# ------------------------------------------------------------------ #
# Helpers
# ------------------------------------------------------------------ #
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
		_:            return C_CYAN


func _show_empty() -> void:
	if is_instance_valid(_loading_img):
		_loading_img.visible = false
	if is_instance_valid(_empty_lbl):
		_empty_lbl.text    = "[ NENHUMA FASE DISPONÍVEL ]\nInicie o pipeline para gerar fases."
		_empty_lbl.visible = true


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
	var result: Array = []
	for entry in json.data:
		if entry is String:
			result.append({"id": entry, "result": null})
		elif entry is Dictionary and entry.has("id"):
			result.append(entry)
	return result


func _save_history(history: Array) -> void:
	var file = FileAccess.open("user://history.json", FileAccess.WRITE)
	if file == null:
		push_warning("[PhaseMenu] Não foi possível salvar histórico")
		return
	file.store_string(JSON.stringify(history))
	file.close()


# ------------------------------------------------------------------ #
# Phase entry
# ------------------------------------------------------------------ #
func _on_phase_selected(phase_id: String) -> void:
	Audio.play_click()
	var history = _load_history()
	history = history.filter(func(e): return e.get("id", "") != phase_id)
	history.append({"id": phase_id, "result": null, "played_at": Time.get_datetime_string_from_system()})
	_save_history(history)
	ProjectSettings.set_setting("phasegen/selected_phase_id", phase_id)
	SceneTransition.transition_to("res://scenes/phase.tscn")


func _select_character(phase_id: String, sheet_url: String) -> void:
	ProjectSettings.set_setting("phasegen/selected_character_sheet_url", sheet_url)
	_on_phase_selected(phase_id)
