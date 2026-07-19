extends CanvasLayer

## Singleton autoload — survives scene changes.
## All scene switches must go through SceneTransition.transition_to()
## so the fade overlay is always consistent.

const FADE_DURATION := 0.3

var _rect          : ColorRect
var _tween         : Tween
var _transitioning : bool = false


func _ready() -> void:
	layer        = 100
	process_mode = Node.PROCESS_MODE_ALWAYS

	_rect              = ColorRect.new()
	_rect.color        = Color(0, 0, 0, 0)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)


func transition_to(scene_path: String) -> void:
	if _transitioning:
		return
	_transitioning     = true
	_rect.mouse_filter = Control.MOUSE_FILTER_STOP   # block mouse during transition

	# Fade out: transparent → black
	if _tween:
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.tween_property(_rect, "color:a", 1.0, FADE_DURATION)
	await _tween.finished

	get_tree().change_scene_to_file(scene_path)
	await get_tree().process_frame   # let the new scene run its _ready()

	# Fade in: black → transparent
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_rect, "color:a", 0.0, FADE_DURATION)
	await _tween.finished

	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transitioning     = false


func _unhandled_input(_event: InputEvent) -> void:
	if _transitioning:
		get_viewport().set_input_as_handled()


func _unhandled_key_input(_event: InputEvent) -> void:
	if _transitioning:
		get_viewport().set_input_as_handled()
