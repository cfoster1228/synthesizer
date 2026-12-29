extends RefCounted
## The recordings that the listening lessons use (lessons/audio/*.ogg). They are
## put on the tape, so everything that works on a tape track works on them: mute,
## level, pan, FX pads, the room. How they were made: tools/lesson_audio.
##
## Every clip is eight bars long. Clips that belong together have the same bar
## length, a number of samples; the tempo follows from that.

const Cfg = preload("res://core/config.gd")
const DIR := "res://lessons/audio"
## Samples in one bar of the racer's kit (172 beats a minute).
const BAR := 61504
const BARS := 8

static var _cache := {}


## The tempo that makes Sprocket's bars exactly as long as the clips'. It is a
## hair slow on purpose: loop points are rounded down to whole blocks.
static func tempo(bar: int = BAR) -> float:
	return 240.0 * Cfg.SR / (bar + 0.02)


## One clip as plain samples, or nothing if there is no such clip.
static func samples(clip: String) -> PackedFloat32Array:
	if _cache.has(clip):
		return _cache[clip]
	var path := "%s/%s.ogg" % [DIR, clip]
	var stream: AudioStreamOggVorbis = null
	if ResourceLoader.exists(path):
		stream = load(path) as AudioStreamOggVorbis
	elif FileAccess.file_exists(path):               # run straight from the source, before the editor has prepared the clips
		stream = AudioStreamOggVorbis.load_from_file(path)
	if stream == null:
		return PackedFloat32Array()
	var need := roundi(stream.get_length() * Cfg.SR)
	stream.loop = true
	var playback := stream.instantiate_playback()
	playback.start(0.0)
	# Godot converts to its own output rate on the way; asking for the same factor back cancels that.
	# Its converter also starts two samples late.
	var frames := playback.mix_audio(AudioServer.get_mix_rate() / Cfg.SR * 1.000001, need + 2).slice(2)
	# The clips are mono, so the left side is all there is. Pulling it out one number at a time would take
	# a phone a while; dropping a color channel of a picture is the same job, done by fast code.
	var bytes := frames.to_byte_array()
	var wide := 512
	@warning_ignore("integer_division")
	var tall := (need + wide - 1) / wide
	bytes.resize(wide * tall * 8)
	var picture := Image.create_from_data(wide, tall, false, Image.FORMAT_RGF, bytes)
	picture.convert(Image.FORMAT_RF)
	var out := picture.get_data().to_float32_array()
	out.resize(need)
	_cache[clip] = out
	return out


## Pieces of clips after each other: [[clip, bar on the tape, how many bars, first bar inside the clip], ...]
## in the order they are heard. The last three may be left out. A piece longer than its clip goes round again.
static func compose(pieces: Array, bar: int = BAR) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p: Array in pieces:
		var data := samples(String(p[0]))
		var at := int(p[1]) if p.size() > 1 else 0
		var left := int(p[2]) if p.size() > 2 else BARS
		var from := int(p[3]) if p.size() > 3 else 0
		if out.size() < at * bar:
			var gap := PackedFloat32Array()
			gap.resize(at * bar - out.size())
			out.append_array(gap)
		while left > 0 and not data.is_empty():
			var take := mini(left, BARS - from)
			out.append_array(data if take == BARS else data.slice(from * bar, (from + take) * bar))
			left -= take
			from = 0
	return out


## Lessons share a few clips; nothing else needs them in memory.
static func forget() -> void:
	_cache.clear()
