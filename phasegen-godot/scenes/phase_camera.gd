extends Node

var _p : Node  # reference back to the main Phase node

func setup(phase_node: Node) -> void:
	_p = phase_node


func apply_camera_limits() -> void:
	if not _p.has_meta("camera"):
		return
	var cam := _p.get_meta("camera") as Camera2D
	if not is_instance_valid(cam):
		return

	var near_tile_w  : float = 0.0
	var near_scaled_h: float = 0.0
	var near_tex_h   : float = 0.0
	var near_spr     : Sprite2D = null
	for entry in _p._bg_entries:
		if entry.get("is_near", false):
			near_spr = entry.get("sprite") as Sprite2D
			if is_instance_valid(near_spr) and near_spr.texture != null:
				near_tile_w   = float(near_spr.texture.get_width())  * near_spr.scale.x
				near_tex_h    = float(near_spr.texture.get_height())
				near_scaled_h = near_tex_h * near_spr.scale.y
			near_scaled_h = max(near_scaled_h, entry.get("scaled_h", 0.0))
			break

	if near_tile_w <= 0.0:
		push_warning("[Phase] Near layer not found — camera limits unchanged")
		return

	var phase_right := near_tile_w * 2.0 - float(_p.VIEWPORT_W)
	_p._phase_right = phase_right

	var rwall := _p._gp.get_node_or_null("RightWall") as StaticBody2D
	if is_instance_valid(rwall):
		var rshape := rwall.get_child(0) as CollisionShape2D
		if is_instance_valid(rshape):
			rshape.position.x = phase_right + float(rshape.shape.size.x) / 2.0

	cam.limit_left   = 0
	cam.limit_right  = int(phase_right)
	cam.limit_bottom = int(float(_p._camera_y) + float(_p.VIEWPORT_H) / 2.0) + 100

	# Place characters at the vertical midpoint of the near layer.
	# near_top  = _camera_y + VIEWPORT_H/2 - near_scaled_h
	# near_mid  = near_top + near_scaled_h/2 = _camera_y + VIEWPORT_H/2 - near_scaled_h/2
	_p.GROUND_Y = float(_p._camera_y) + float(_p.VIEWPORT_H) / 2.0 - near_scaled_h / 2.0

	# Reposition player and enemies. Runs before _dismiss_loading_overlay() so
	# the correction is hidden behind the loading screen.
	if _p.has_meta("player_ref"):
		var player := _p.get_meta("player_ref") as Node2D
		if is_instance_valid(player):
			player.position.y = _p.GROUND_Y
	for enemy in _p.get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(enemy):
			enemy.position.y = _p.GROUND_Y
	var ground_node := _p._gp.get_node_or_null("Ground") as StaticBody2D
	if is_instance_valid(ground_node):
		for child in ground_node.get_children():
			if child is CollisionShape2D:
				child.position.y = _p.GROUND_Y + 100.0
				break



func update(player: Node2D) -> void:
	if _p.has_meta("camera"):
		var cam = _p.get_meta("camera") as Camera2D
		if is_instance_valid(cam):
			cam.global_position = Vector2(player.global_position.x, _p._camera_y)
