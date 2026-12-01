extends Node

@onready var player: AudioStreamPlayer = $MusicPlayer

var _music_enabled := true

func _ready() -> void:
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.stream_paused = false
	if player.stream is AudioStreamWAV:
		var wav_stream := (player.stream as AudioStreamWAV).duplicate() as AudioStreamWAV
		# Imported WAVs need an explicit loop end before loop mode is enabled.
		wav_stream.loop_begin = 0
		wav_stream.loop_end = int(wav_stream.get_length() * wav_stream.mix_rate)
		wav_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		player.stream = wav_stream
	get_tree().scene_changed.connect(_on_scene_changed)
	play_track(player.stream)

func _on_scene_changed() -> void:
	if _music_enabled and player.stream != null and not player.playing:
		player.play()

func play_track(stream: AudioStream, fade_in: bool = false) -> void:
	_music_enabled = true
	if player.stream == stream and player.playing:
		return
	player.stream = stream
	player.volume_db = -40.0 if fade_in else 0.0
	player.play()
	if fade_in:
		var tween := create_tween()
		tween.tween_property(player, "volume_db", 0.0, 1.0)

func stop_music() -> void:
	_music_enabled = false
	player.stop()
