extends Node

@onready var player: AudioStreamPlayer = $MusicPlayer

func _ready() -> void:
	play_track(player.stream)

func play_track(stream: AudioStream, fade_in: bool = false) -> void:
	if player.stream == stream and player.playing:
		return
	player.stream = stream
	player.volume_db = -40.0 if fade_in else 0.0
	player.play()
	if fade_in:
		var tween := create_tween()
		tween.tween_property(player, "volume_db", 0.0, 1.0)

func stop_music() -> void:
	player.stop()
