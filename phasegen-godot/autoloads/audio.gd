extends Node
# Asset paths updated: audio moved to assets/audio/sfx/

var _click_player : AudioStreamPlayer
var _hit_player   : AudioStreamPlayer


func _ready() -> void:
	_click_player        = AudioStreamPlayer.new()
	_click_player.stream = load("res://assets/audio/sfx/click.ogg")
	_click_player.volume_db = -6.0
	add_child(_click_player)

	_hit_player        = AudioStreamPlayer.new()
	_hit_player.stream = load("res://assets/audio/sfx/hit.ogg")
	_hit_player.volume_db = -3.0
	add_child(_hit_player)


func play_click() -> void:
	_click_player.stop()
	_click_player.play()


func play_hit() -> void:
	_hit_player.stop()
	_hit_player.play()
