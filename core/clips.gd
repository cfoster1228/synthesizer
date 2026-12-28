extends RefCounted
## The recordings that the lessons on sound compare (lessons/audio/*.ogg). They
## are put on the tape, so everything that works on a tape track works on them:
## mute, level, pan, FX pads, the room. How they were made: tools/lesson_audio.

const Cfg = preload("res://core/config.gd")
const DIR := "res://lessons/audio"
## Samples in one bar of the clips. Eight of these are one whole clip.
const BAR := 61504
const BARS := 8
## The tempo that makes Sprocket's bars exactly as long as the clips'. It is a
## hair slow on purpose: loop points are rounded down to whole blocks.
const TEMPO := 240.0 * Cfg.SR / (BAR + 0.02)

static var _cache := {}


## One clip as plain samples, or nothing if there is no such clip.
static func samples(clip: String) -> PackedFloat32Array:
	if _cache.has(clip):
		return _cache[clip]
	var stream := load("%s/%s.ogg" % [DIR, clip]) as AudioStreamOggVorbis
	if stream == null:
		return PackedFloat32Array()
	stream.loop = true
	var playback := stream.instantiate_playback()
	playback.start(0.0)
	# Godot converts to its own output rate on the way; asking for the same factor back cancels that.
	# Its converter also starts two samples late.
	var need := BAR * BARS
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
## in the order they are heard. The last three may be left out.
static func compose(pieces: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p: Array in pieces:
		var data := samples(String(p[0]))
		var at := int(p[1]) if p.size() > 1 else 0
		var bars := int(p[2]) if p.size() > 2 else BARS
		var from := int(p[3]) if p.size() > 3 else 0
		if out.size() < at * BAR:
			var gap := PackedFloat32Array()
			gap.resize(at * BAR - out.size())
			out.append_array(gap)
		out.append_array(data.slice(from * BAR, (from + bars) * BAR))
	return out


## Lessons share a few clips; nothing else needs them in memory.
static func forget() -> void:
	_cache.clear()
