extends AudioStream
## Lets Godot's own mixer play the fast engine (on computers, and on phones
## without the low-delay sound path).

func _instantiate_playback() -> AudioStreamPlayback:
	return ClassDB.instantiate("SprocketPlayback")


func _get_stream_name() -> String:
	return "Sprocket"


func _get_length() -> float:
	return 0.0


func _is_monophonic() -> bool:
	return true
