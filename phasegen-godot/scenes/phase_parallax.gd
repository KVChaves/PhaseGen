extends Node

var _p : Node  # reference back to the main Phase node

func setup(phase_node: Node) -> void:
	_p = phase_node


func build_background() -> void:
	var layers: Array = _p._phase_data.get("layers", [])
	if layers.is_empty():
		push_warning("[Phase] Sem layers de background")
		return

	var z_map     = {"far": -30, "mid": -20, "intermediary": -15, "near": -10}
	var speed_map = {"far": 0.05, "mid": 0.2, "intermediary": 0.35, "near": 0.5}

	for layer_data in layers:
		var url        = layer_data["image_url"]
		var layer_name = layer_data["layer"]
		var speed      = speed_map.get(layer_name, 0.1)
		var z          = z_map.get(layer_name, -10)

		print("[Phase] Download iniciado — layer '%s'" % layer_name)
		AssetLoader.load_texture(url, func(texture):
			if not is_instance_valid(_p):
				return
			if texture == null:
				push_error("[Phase] Falha ao carregar layer '%s': %s" % [layer_name, url])
				_p._notify_asset_loaded()
				return
			var vp       = Vector2(float(_p.VIEWPORT_W), float(_p.VIEWPORT_H))
			var tex_w    = float(texture.get_width())
			var tex_h    = float(texture.get_height())
			var spr         = Sprite2D.new()
			spr.centered    = false
			spr.name        = layer_name
			spr.z_index     = z
			spr.texture     = texture
			spr.scale       = Vector2(1.0, 1.0)
			_p._gp.add_child(spr)

			if _p.ENABLE_BLUR and (layer_name == "far" or layer_name == "mid"):
				var blur_path   = "res://assets/visual/shaders/blur_premultiply.gdshader" \
								if layer_name == "mid" \
								else "res://assets/visual/shaders/blur.gdshader"
				var blur_shader = load(blur_path)
				if blur_shader == null:
					push_warning("[Phase] %s não carregou — verifique o caminho e reimporte o projeto" % blur_path)
				else:
					var blur_mat    = ShaderMaterial.new()
					blur_mat.shader = blur_shader
					blur_mat.set_shader_parameter("blur_radius",
						_p.FAR_BLUR_RADIUS if layer_name == "far" else _p.MIDDLE_BLUR_RADIUS)
					# mid gets the full edge-vignette pass; far gets brightness/contrast only
					if layer_name == "mid":
						blur_mat.set_shader_parameter("brightness",       float(_p.VIGNETTE_BRIGHTNESS))
						blur_mat.set_shader_parameter("contrast",         float(_p.VIGNETTE_CONTRAST))
						blur_mat.set_shader_parameter("edge_width",       float(_p.VIGNETTE_EDGE_WIDTH))
						blur_mat.set_shader_parameter("edge_strength",    float(_p.VIGNETTE_EDGE_STRENGTH))
						blur_mat.set_shader_parameter("saturation_boost", float(_p.VIGNETTE_SATURATION_BOOST))
					elif layer_name == "far":
						blur_mat.set_shader_parameter("brightness", float(_p.VIGNETTE_BRIGHTNESS))
						blur_mat.set_shader_parameter("contrast",   float(_p.VIGNETTE_CONTRAST))
					spr.material = blur_mat

			if layer_name == "intermediary":
				var pa_shader = load("res://assets/visual/shaders/premultiply_alpha.gdshader")
				if pa_shader == null:
					push_warning("[Phase] premultiply_alpha.gdshader não carregou — verifique o caminho e reimporte o projeto")
				else:
					var pa_mat    = ShaderMaterial.new()
					pa_mat.shader = pa_shader
					pa_mat.set_shader_parameter("brightness",       float(_p.VIGNETTE_BRIGHTNESS))
					pa_mat.set_shader_parameter("contrast",         float(_p.VIGNETTE_CONTRAST))
					pa_mat.set_shader_parameter("edge_width",       float(_p.VIGNETTE_EDGE_WIDTH))
					pa_mat.set_shader_parameter("edge_strength",    float(_p.VIGNETTE_EDGE_STRENGTH))
					pa_mat.set_shader_parameter("saturation_boost", float(_p.VIGNETTE_SATURATION_BOOST))
					spr.material  = pa_mat

			# Near layer: apply premultiply_alpha as default shader (carries B/C uniforms)
			# when no other shader was assigned above. Layer_shaders below may override.
			if layer_name == "near" and spr.material == null:
				var near_shader := load("res://assets/visual/shaders/premultiply_alpha.gdshader") as Shader
				if near_shader != null:
					var near_mat := ShaderMaterial.new()
					near_mat.shader = near_shader
					near_mat.set_shader_parameter("brightness", float(_p.VIGNETTE_BRIGHTNESS))
					near_mat.set_shader_parameter("contrast",   float(_p.VIGNETTE_CONTRAST))
					spr.material = near_mat

			# Per-layer biome shader — applied last so it can override the defaults above.
			# Supports two path formats in BiomeConfig.layer_shaders:
			#   shader_name: "foo"  →  res://assets/visual/shaders/foo.gdshader
			#   shader_path: "res://shaders/foo.gdshader"  →  verbatim path
			var ls_cfg  := BiomeConfig.get_config(_p._phase_data["phase"]["biome"])
			var ls_map  := ls_cfg.get("layer_shaders", {}) as Dictionary
			if ls_map.has(layer_name):
				var ls_entry := ls_map[layer_name] as Dictionary
				var ls_path  : String
				if ls_entry.has("shader_path"):
					ls_path = ls_entry.get("shader_path", "") as String
				else:
					var ls_name := ls_entry.get("shader_name", "") as String
					if ls_name == "":
						push_warning("[Phase] layer_shaders entry for '%s' has no shader_name or shader_path" % layer_name)
					else:
						ls_path = "res://assets/visual/shaders/%s.gdshader" % ls_name
				if ls_path != "":
					var ls_shader := load(ls_path) as Shader
					if ls_shader != null:
						var ls_mat := ShaderMaterial.new()
						ls_mat.shader = ls_shader
						for ls_key in ls_entry:
							if ls_key != "shader_name" and ls_key != "shader_path":
								ls_mat.set_shader_parameter(ls_key, ls_entry[ls_key])
						# Apply B/C to layer_shaders too (all layer shaders now have these uniforms)
						ls_mat.set_shader_parameter("brightness", float(_p.VIGNETTE_BRIGHTNESS))
						ls_mat.set_shader_parameter("contrast",   float(_p.VIGNETTE_CONTRAST))
						spr.material = ls_mat
					else:
						push_warning("[Phase] Layer shader not found: " + ls_path)

			_p._bg_entries.append({
				"sprite":   spr,
				"speed":    speed,
				"scaled_h": tex_h,
				"is_near":  layer_name == "near",
			})
			_p._notify_asset_loaded()
		)


func setup_grain_overlay() -> void:
	var shader_path = "res://assets/visual/shaders/grain.gdshader"
	if not ResourceLoader.exists(shader_path):
		push_warning("[Phase] grain.gdshader não encontrado")
		return

	var canvas   = CanvasLayer.new()
	canvas.layer = _p.GRAIN_LAYER
	_p._gp.add_child(canvas)

	var rect          = TextureRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var noise          = FastNoiseLite.new()
	noise.noise_type   = FastNoiseLite.TYPE_VALUE
	noise.frequency    = 0.5

	var noise_tex      = NoiseTexture2D.new()
	noise_tex.seamless = true
	noise_tex.width    = 256
	noise_tex.height   = 256
	noise_tex.noise    = noise

	var mat    = ShaderMaterial.new()
	mat.shader = load(shader_path)
	mat.set_shader_parameter("noise_tex", noise_tex)
	mat.set_shader_parameter("opacity", _p.GRAIN_OPACITY)

	var vp = Vector2(_p.VIEWPORT_W, _p.VIEWPORT_H)
	mat.set_shader_parameter("tile_scale", vp / Vector2(256.0, 256.0))

	rect.material   = mat
	_p._grain_material = mat
	canvas.add_child(rect)


func setup_scanlines_overlay() -> void:
	var shader_path = "res://assets/visual/shaders/scanlines.gdshader"
	if not ResourceLoader.exists(shader_path):
		push_warning("[Phase] scanlines.gdshader não encontrado")
		return

	var canvas   = CanvasLayer.new()
	canvas.layer = _p.SCANLINE_LAYER
	_p._gp.add_child(canvas)

	var rect          = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var mat    = ShaderMaterial.new()
	mat.shader = load(shader_path)
	mat.set_shader_parameter("scanline_opacity", _p.SCANLINE_OPACITY)
	rect.material = mat

	canvas.add_child(rect)


func spawn_fog_overlay(cfg: Dictionary) -> void:
	var fog_color   : Color = cfg.get("fog_color", Color.WHITE)
	var fog_density : float = cfg.get("fog_density", 0.01)
	var alpha = clamp(fog_density * 6.0, 0.06, 0.38)

	var canvas        = CanvasLayer.new()
	canvas.layer      = 5
	_p._gp.add_child(canvas)

	var rect          = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color        = Color(fog_color.r, fog_color.g, fog_color.b, alpha)
	canvas.add_child(rect)


func spawn_smoke_columns() -> void:
	var grad = Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var smoke_tex      = GradientTexture2D.new()
	smoke_tex.gradient = grad
	smoke_tex.fill     = GradientTexture2D.FILL_RADIAL
	smoke_tex.fill_from = Vector2(0.5, 0.5)
	smoke_tex.fill_to   = Vector2(1.0, 0.5)
	smoke_tex.width     = int(_p.SMOKE_TEX_SIZE)
	smoke_tex.height    = int(_p.SMOKE_TEX_SIZE)

	var op_grad = Gradient.new()
	op_grad.set_color(0, Color(1, 1, 1, _p.SMOKE_OPACITY_MIN))
	op_grad.set_color(1, Color(1, 1, 1, _p.SMOKE_OPACITY_MAX))
	var op_ramp      = GradientTexture1D.new()
	op_ramp.gradient = op_grad

	var fade_grad = Gradient.new()
	fade_grad.set_color(0, Color(1, 1, 1, 0))
	fade_grad.set_color(1, Color(1, 1, 1, 0))
	fade_grad.add_point(0.2, Color(1, 1, 1, 1))
	fade_grad.add_point(0.8, Color(1, 1, 1, 1))
	var fade_ramp      = GradientTexture1D.new()
	fade_ramp.gradient = fade_grad

	var material                   = ParticleProcessMaterial.new()
	material.emission_shape        = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	material.emission_box_extents  = Vector3(_p.PHASE_WIDTH / 2.0, 1, 0)
	material.direction              = Vector3(0, -1, 0)
	material.spread                 = 12.0
	material.gravity                = Vector3(0, 0, 0)
	material.initial_velocity_min   = _p.SMOKE_SPEED_MIN
	material.initial_velocity_max   = _p.SMOKE_SPEED_MAX
	material.scale_min              = _p.SMOKE_SIZE_MIN / _p.SMOKE_TEX_SIZE
	material.scale_max              = _p.SMOKE_SIZE_MAX / _p.SMOKE_TEX_SIZE
	material.color                  = Color(1, 1, 1, 1)
	material.color_initial_ramp     = op_ramp
	material.color_ramp             = fade_ramp

	var particles              = GPUParticles2D.new()
	particles.name             = "SmokeColumns"
	particles.texture          = smoke_tex
	particles.amount           = _p.SMOKE_COUNT
	particles.lifetime         = 8.0
	particles.randomness       = 0.25
	particles.preprocess       = 8.0
	particles.emitting         = true
	particles.z_index          = -1
	particles.position         = Vector2(_p.PHASE_WIDTH / 2.0, _p.GROUND_Y)
	particles.process_material = material
	_p._gp.add_child(particles)


func spawn_ground_fog() -> void:
	var vp     = Vector2(float(_p.VIEWPORT_W), float(_p.VIEWPORT_H))
	var fog_h  = vp.y / 3.0

	var grad = Gradient.new()
	grad.set_color(0, Color(0.85, 0.87, 0.85, 0.0))
	grad.set_color(1, Color(0.85, 0.87, 0.85, 0.0))
	grad.add_point(0.15, Color(0.85, 0.87, 0.85, _p.FOG_OPACITY))
	grad.add_point(0.85, Color(0.85, 0.87, 0.85, _p.FOG_OPACITY))

	var fog_tex      = GradientTexture2D.new()
	fog_tex.gradient = grad
	fog_tex.fill     = GradientTexture2D.FILL_LINEAR
	fog_tex.fill_from = Vector2(0, 0)
	fog_tex.fill_to   = Vector2(0, 1)
	fog_tex.width     = 8
	fog_tex.height    = 256

	_p._fog_tiles.clear()
	for i in range(2):
		var spr      = Sprite2D.new()
		spr.name     = "GroundFog%d" % i
		spr.centered = false
		spr.texture  = fog_tex
		spr.scale    = Vector2(vp.x / 8.0, fog_h / 256.0)
		spr.z_index  = -1
		spr.position = Vector2(i * vp.x, _p.GROUND_Y - fog_h + 40.0)
		_p._gp.add_child(spr)
		_p._fog_tiles.append(spr)


func update(delta: float, cam_x: float, cam_y: float, viewport_left: float) -> void:
	var vp = Vector2(float(_p.VIEWPORT_W), float(_p.VIEWPORT_H))

	for entry in _p._bg_entries:
		var spr      = entry.get("sprite") as Sprite2D
		var speed    : float = entry["speed"]
		var scaled_h : float = entry.get("scaled_h", vp.y)

		if not is_instance_valid(spr):
			continue

		var pos_x : float = viewport_left * (1.0 - speed)
		var pos_y : float = cam_y + vp.y / 2.0 - scaled_h
		spr.position = Vector2(pos_x, pos_y)

	if not _p._fog_tiles.is_empty():
		_p._fog_offset += _p.FOG_SCROLL_SPEED * delta
		var tile_w = vp.x
		var x0     = viewport_left - fposmod(_p._fog_offset, tile_w)
		for i in range(_p._fog_tiles.size()):
			var tile = _p._fog_tiles[i]
			if is_instance_valid(tile):
				tile.position.x = x0 + float(i) * tile_w

	if _p.ENABLE_GRAIN and is_instance_valid(_p._grain_material):
		_p._grain_time += delta
		_p._grain_material.set_shader_parameter("uv_offset", Vector2(_p._grain_time * 0.015, _p._grain_time * 0.01))
