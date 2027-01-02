extends RefCounted
## Sprocket's sound engine, the fast version: a thin wrapper around the C code
## in native/. It has the same functions as core/audio/engine.gd (the original,
## written in GDScript), so the rest of the app does not care which one is
## running. If the plug-in cannot be loaded, the app uses the original.

const Cfg = preload("res://core/config.gd")

## Numbers that mean the same thing here and in native/src/sprocket.h.
enum {
	OP_NOTE_ON = 1, OP_NOTE_OFF, OP_DRUM_HIT, OP_PANIC, OP_ALL_OFF, OP_TEMPO, OP_LOOP, OP_SWING,
	OP_PLAY, OP_STOP, OP_SEEK, OP_RECORD, OP_MIX, OP_UNDO, OP_ERASE, OP_CLEAR_TAPE, OP_TAPE_VERSION, OP_TAPE_HAS,
	OP_TAPE_END, OP_EXPORT_BEGIN, OP_EXPORT_END, OP_FAM_ON, OP_FAM_OFF, OP_FAM_KICK, OP_FX_HELD, OP_FX_FINAL,
	OP_AUDIO_OPEN, OP_AUDIO_CLOSE, OP_AUDIO_INFO, OP_HOUSE, OP_SET, OP_GET, OP_CLEAR_FX, OP_CAN_UNDO,
	OP_PART, OP_PUMP, OP_SONG_ON, OP_GRAB, OP_TRICK,
	OP_WALL_ON, OP_WALL_NOTE, OP_WALL_KNOB, OP_WALL_DATA, OP_WALL_PULL, OP_WALL_SCALE, OP_WALL_VALUE,
}
## What can be done to a stretch of tape afterwards, in the engine's order.
const TRICKS: PackedStringArray = ["back", "half", "double", "turn", "fade_in", "fade_out", "again", "bounce"]
enum {
	F_METRONOME = 1, F_COUNT_IN, F_REC_TRACK, F_PATTERN, F_QUEUED, F_DRUM_ON, F_SEQ_ON, F_FAM_ON, F_KICK_ON,
	F_MASTER, F_SPACE, F_ROOM, F_COMP, F_PLAYING, F_RECORDING, F_POS, F_LOOP_A, F_LOOP_B, F_COUNT_LEFT, F_STEP,
	F_FAM_STEP, F_KICK_STEP, F_PEAK, F_LOAD, F_FX_NOW, F_FX_USED, F_FX_VERSION, F_CLOCK, F_LOOP_ON, F_SOLO, F_SECTION,
	F_SONG_BARS, F_SWEEP, F_PUMP_NOW, F_PSTEP, F_SONG_ON, F_WALL_ON,
}
enum {
	PUT_PATCH = 1, PUT_DRUM, PUT_LANE, PUT_DRUMS, PUT_SHAPE, PUT_SONG, PUT_TRACK, PUT_FAM_STEPS, PUT_FAM_SOUND,
	PUT_RACK, PUT_RACK2, PUT_FX_LANE, PUT_WAVE, PUT_SLOT_SAMPLE, PUT_SLOT_BEAT, PUT_MOVES, PUT_WALL,
}
enum {
	GET_SCOPE = 1, GET_SLOT_SAMPLE, GET_TRACK, GET_OVERVIEW, GET_TABLE, GET_PIPES, GET_NOTICES, GET_FLASH, GET_PEAKS,
	GET_FX_LANE, GET_FX_VIEW, GET_FAM_WAVE, GET_KICK_WAVE, GET_RACK_DEFAULTS, GET_KICK_RANGES, GET_DRUM_HIT, GET_LOUDNESS,
	GET_STEPS, GET_PART_PEAKS, GET_PATCH_LOUDNESS, GET_DRUM_KIND, GET_MOVING, GET_SOURCES, GET_WALL_LIGHTS, GET_WALL_SCOPE,
}
## What OP_PART can set.
enum { PF_LEVEL, PF_PAN, PF_WIDTH, PF_SEND, PF_PUMP, PF_MUTE }
const NOTICE_NAMES: PackedStringArray = ["", "take_done", "drums_printed", "seq_printed", "fam_printed", "tape_end", "pattern_changed", "song_end", "section"]

## True: FAM, the FX rack and the phone's fast sound path are available.
const FULL := true

var core: Object
var bpm := 100.0
var swing := 0.0:
	set(v):
		swing = v
		core.cmd(OP_SWING, v, 0, 0, 0)
var loop_bars := 4
var loop_start_bar := 0
## Loudest recent sample on each track, for meters. Whoever draws them fades them.
var tape_peak := PackedFloat32Array([0, 0, 0, 0])
## The same for the nine parts of the mixer (drums, tracks A to D, FAM, its kick, the wall, the keys).
var part_peak := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0])
## The same, but only since the picture before this one; nobody has to clear it.
var part_now := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0, 0])
## Set to 1 when a drum is hit; whoever draws it sets it back to 0.
var drum_flash := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
## Samples waiting between the engine and the sound card (Godot output only).
var target_fill := 0
var offline := false

# ---- things that live inside the engine
var playing: bool:
	get: return _f(F_PLAYING) != 0.0
var recording: bool:
	get: return _f(F_RECORDING) != 0.0
var pos: int:
	get: return int(_f(F_POS))
var loop_a: int:
	get: return int(_f(F_LOOP_A))
var loop_b: int:
	get: return int(_f(F_LOOP_B))
var loop_on: bool:
	get: return _f(F_LOOP_ON) != 0.0
var count_in_left: int:
	get: return int(_f(F_COUNT_LEFT))
var cur_step: int:
	get: return int(_f(F_STEP))
var fam_step: int:
	get: return int(_f(F_FAM_STEP))
var kick_step: int:
	get: return int(_f(F_KICK_STEP))
## Step within the pattern (0 to 63), and what each note track is at.
var pat_step: int:
	get: return int(_f(F_PSTEP))
var song_on: bool:
	get: return _f(F_SONG_ON) != 0.0
	set(v): core.cmd(OP_SONG_ON, float(v), 0, 0, 0)
## The section of the song that is playing, -1 for none.
var section: int:
	get: return int(_f(F_SECTION))
var song_bars: int:
	get: return int(_f(F_SONG_BARS))
## How open the section's sweep is, and how far the pump lets the music through.
var sweep_now: float:
	get: return _f(F_SWEEP)
var pump_now: float:
	get: return _f(F_PUMP_NOW)
var out_peak: float:
	get: return _f(F_PEAK)
var cpu_load: float:
	get: return _f(F_LOAD)
var pattern: int:
	get: return int(_f(F_PATTERN))
	set(v): _s(F_PATTERN, v)
var queued_pattern: int:
	get: return int(_f(F_QUEUED))
	set(v): _s(F_QUEUED, v)
var metronome: bool:
	get: return _f(F_METRONOME) != 0.0
	set(v): _s(F_METRONOME, float(v))
var count_in_beats: int:
	get: return int(_f(F_COUNT_IN))
	set(v): _s(F_COUNT_IN, v)
var rec_track: int:
	get: return int(_f(F_REC_TRACK))
	set(v): _s(F_REC_TRACK, v)
var drum_on: bool:
	get: return _f(F_DRUM_ON) != 0.0
	set(v): _s(F_DRUM_ON, float(v))
var seq_on: bool:
	get: return _f(F_SEQ_ON) != 0.0
	set(v): _s(F_SEQ_ON, float(v))
var fam_on: bool:
	get: return _f(F_FAM_ON) != 0.0
	set(v): _s(F_FAM_ON, float(v))
var kick_on: bool:
	get: return _f(F_KICK_ON) != 0.0
	set(v): _s(F_KICK_ON, float(v))
var comp: int:
	get: return int(_f(F_COMP))
	set(v): _s(F_COMP, v)
var master: float:
	get: return _f(F_MASTER)
	set(v): _s(F_MASTER, v)
var space: float:
	get: return _f(F_SPACE)
	set(v): _s(F_SPACE, v)
var room: float:
	get: return _f(F_ROOM)
	set(v): _s(F_ROOM, v)


func _init() -> void:
	core = ClassDB.instantiate("SprocketCore")


func _f(field: int) -> float:
	return core.cmd(OP_GET, field, 0, 0, 0)


func _s(field: int, v: float) -> void:
	core.cmd(OP_SET, field, v, 0, 0)


## Call once a frame: collects meters and lets the engine tidy up after itself.
func refresh() -> void:
	core.cmd(OP_HOUSE, 0, 0, 0, 0)
	var f: PackedFloat32Array = core.fetch(GET_FLASH, 0, 0, 0, 0)
	for i in f.size():
		if f[i] > 0.0:
			drum_flash[i] = f[i]
	f = core.fetch(GET_PEAKS, 0, 0, 0, 0)
	for i in f.size():
		tape_peak[i] = maxf(tape_peak[i], f[i])
	f = core.fetch(GET_PART_PEAKS, 0, 0, 0, 0)
	for i in f.size():
		part_peak[i] = maxf(part_peak[i], f[i])
		part_now[i] = f[i]


func take_notices() -> PackedStringArray:
	var out: PackedStringArray = []
	for n: float in core.fetch(GET_NOTICES, 0, 0, 0, 0):
		if n > 0.0:
			out.append(NOTICE_NAMES[int(n)])
	return out


# -------------------------------------------------------------- transport

func samples_per_step() -> float:
	return Cfg.SR * 15.0 / bpm


func set_tempo(value: float) -> void:
	bpm = clampf(value, 40.0, 240.0)
	core.cmd(OP_TEMPO, bpm, 0, 0, 0)


func set_loop(on: bool, start_bar: int, bars: int) -> void:
	loop_start_bar = start_bar
	loop_bars = bars
	core.cmd(OP_LOOP, float(on), start_bar, bars, 0)


func play() -> void:
	core.cmd(OP_PLAY, 0, 0, 0, 0)


func stop_transport() -> void:
	core.cmd(OP_STOP, 0, 0, 0, 0)


func seek(sample: int) -> void:
	core.cmd(OP_SEEK, sample, 0, 0, 0)


func rewind() -> void:
	seek(loop_a if loop_on else 0)


func toggle_record() -> void:
	core.cmd(OP_RECORD, 0, 0, 0, 0)


## Tape position as [bar, beat, step] counted from 1.
func position_bbs() -> Array:
	var k := int(floor(pos / samples_per_step()))
	@warning_ignore("integer_division")
	return [k / 16 + 1, (k % 16) / 4 + 1, k % 4 + 1]


# ------------------------------------------------------------- live playing

func note_on(note: int, vel: float) -> void:
	core.cmd(OP_NOTE_ON, note, vel, 0, 0)


func note_off(note: int) -> void:
	core.cmd(OP_NOTE_OFF, note, 0, 0, 0)


func drum_hit(d: int, vel: float) -> void:
	core.cmd(OP_DRUM_HIT, d, vel, 0, 0)


## Play FAM's voice by hand. `steps_up` is how far above the key's home note it is.
func fam_note_on(note: int, vel: float, steps_up: float) -> void:
	core.cmd(OP_FAM_ON, note, vel, steps_up, 0)


func fam_note_off(note: int) -> void:
	core.cmd(OP_FAM_OFF, note, 0, 0, 0)


func fam_kick(vel: float, semitones: float, accent: bool = false) -> void:
	core.cmd(OP_FAM_KICK, vel, semitones, float(accent), 0)


## Which FX pads are held (bit 0 is the first pad).
func fx_hold(bits: int) -> void:
	core.cmd(OP_FX_HELD, bits, 0, 0, 0)


func panic() -> void:
	core.cmd(OP_PANIC, 0, 0, 0, 0)


func all_off(origin: int = -1) -> void:
	core.cmd(OP_ALL_OFF, origin, 0, 0, 0)


# ------------------------------------------------------------------- sound

## Hand over a sound, packed by Song.pack_sound. which: 0 the keys, 1 to 4 the note tracks.
func set_patch(which: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_PATCH, which, numbers)


## kind, tune, decay, tone, level
func set_drum(d: int, p: PackedFloat32Array) -> void:
	core.put(PUT_DRUM, d, p)


## The recording a sound slot plays, for Sampler and Chopper.
func set_slot_sample(i: int, data: PackedFloat32Array) -> void:
	core.put(PUT_SLOT_SAMPLE, i, data)


func slot_sample(i: int) -> PackedFloat32Array:
	return core.fetch(GET_SLOT_SAMPLE, i, 0, 0, 0)


## Let the drums play a beat into a slot's sample. First its length in samples, then for each
## hit: kind, tune, decay, tone, loudness, when.
func set_slot_beat(i: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_SLOT_BEAT, i, numbers)


## The wave a slot's Draw engine plays, any number of points between -1 and 1.
func set_wave(i: int, points: PackedFloat32Array) -> void:
	core.put(PUT_WAVE, i, points)


## How loud a sound is: [peak, loudest 100 ms, first half second, lean].
func patch_loudness(which: int, note: int) -> PackedFloat32Array:
	return core.fetch(GET_PATCH_LOUDNESS, which, note, 0, 0)


## How a drum of this kind sounds with these three knobs.
func drum_kind(kind: int, tune: float, decay: float, tone: float) -> PackedFloat32Array:
	return core.fetch(GET_DRUM_KIND, kind, int(tune * 1000.0), int(decay * 1000.0), int(tone * 1000.0))


func set_part(part: int, field: int, v: float) -> void:
	core.cmd(OP_PART, part, field, v, 0)


## The pump: how deep (0 to 1), how long in beats, and whether every beat sets it off or only the kick.
func set_pump(amount: float, beats: float, every_beat: bool) -> void:
	core.cmd(OP_PUMP, amount, beats, float(every_beat), 0)


func set_mix(track: int, level: float, pan: float, mute: bool) -> void:
	core.cmd(OP_MIX, track, level, pan, float(mute))


## Patterns, packed by core/patterns.gd.
func set_pattern_shape(i: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_SHAPE, i, numbers)


func set_pattern_drums(i: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_DRUMS, i, numbers)


func set_pattern_notes(i: int, lane: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_LANE, i * 4 + lane, numbers)


## Knobs that move by themselves, packed by core/moves.gd.
func set_pattern_moves(i: int, lane: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_MOVES, i * 4 + lane, numbers)


## A finger is on a knob of this track: whatever moves it has to wait.
func grab_knob(lane: int, id: int, on: bool) -> void:
	core.cmd(OP_GRAB, lane, id, float(on), 0)


## For every knob of a track (in the order of Moves.KEYS) where it has been moved to, or -1.
func moving(lane: int) -> PackedFloat32Array:
	return core.fetch(GET_MOVING, lane, 0, 0, 0)


## What the sources of the patch cables give the newest note of a sound right now, from
## index 1 on in the order of PatchCables.SOURCES. which: 0 the keys, 1 to 4 the tracks.
func plug_sources(which: int) -> PackedFloat32Array:
	return core.fetch(GET_SOURCES, which, 0, 0, 0)


# --------------------------------------------------------------- the wall

## What hangs there and how it is joined, packed by core/wall.gd. Modules that stay keep sounding.
func set_wall(numbers: PackedFloat32Array) -> void:
	core.put(PUT_WALL, 0, numbers)


func wall_power(on: bool) -> void:
	core.cmd(OP_WALL_ON, float(on), 0, 0, 0)


## A key for the wall; loudness 0 lets it go.
func wall_note(note: int, vel: float) -> void:
	core.cmd(OP_WALL_NOTE, note, vel, 0, 0)


func wall_knob(module: int, knob: int, v: float) -> void:
	core.cmd(OP_WALL_KNOB, module, knob, v, 0)


func wall_data(module: int, i: int, v: float) -> void:
	core.cmd(OP_WALL_DATA, module, i, v, 0)


func wall_pull(module: int, input: int, v: float) -> void:
	core.cmd(OP_WALL_PULL, module, input, v, 0)


## The key, and the notes of its scale and of its chords as bits.
func wall_scale(key: int, notes: int, chords: int) -> void:
	core.cmd(OP_WALL_SCALE, key, notes, chords, 0)


## For every module: how high its outputs went since last asked, and two numbers of its own.
func wall_lights() -> PackedFloat32Array:
	return core.fetch(GET_WALL_LIGHTS, 0, 0, 0, 0)


func wall_scope(module: int) -> PackedFloat32Array:
	return core.fetch(GET_WALL_SCOPE, module, 0, 0, 0)


## What an output gives at this moment.
func wall_value(module: int, output: int) -> float:
	return core.cmd(OP_WALL_VALUE, module, output, 0, 0)


# ------------------------------------------------------------------ the song

## The song, bar by bar, packed by core/chain.gd.
func set_song(numbers: PackedFloat32Array) -> void:
	core.put(PUT_SONG, 0, numbers)


## What is playing: [the pattern's step, tracks A to D, FAM's voice, FAM's kick].
func steps_now() -> PackedFloat32Array:
	return core.fetch(GET_STEPS, 0, 0, 0, 0)


## The steps and the sound of FAM in one pattern, packed by core/fam.gd.
func set_fam_steps(i: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_FAM_STEPS, i, numbers)


func set_fam_sound(i: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_FAM_SOUND, i, numbers)


func set_rack(knobs: PackedFloat32Array) -> void:
	core.put(PUT_RACK, 0, knobs)


func set_rack2(knobs: PackedFloat32Array) -> void:
	core.put(PUT_RACK2, 0, knobs)


func set_finishers(bits: int) -> void:
	core.cmd(OP_FX_FINAL, bits, 0, 0, 0)


func rack_defaults() -> PackedFloat32Array:
	return core.fetch(GET_RACK_DEFAULTS, 0, 0, 0, 0)


# -------------------------------------------------------------------- tape

func tape_version(t: int) -> int:
	return int(core.cmd(OP_TAPE_VERSION, t, 0, 0, 0))


func tape_has(t: int) -> bool:
	return core.cmd(OP_TAPE_HAS, t, 0, 0, 0) != 0.0


func tape_end() -> int:
	return int(core.cmd(OP_TAPE_END, 0, 0, 0, 0))


func tape_samples(t: int) -> PackedFloat32Array:
	return core.fetch(GET_TRACK, t, 0, 0, 0)


func set_tape_samples(t: int, data: PackedFloat32Array) -> void:
	core.put(PUT_TRACK, t, data)


func tape_overview(t: int, from: int, to: int, cols: int) -> PackedFloat32Array:
	return core.fetch(GET_OVERVIEW, t, from, to, cols)


func tape_undo() -> bool:
	return core.cmd(OP_UNDO, 0, 0, 0, 0) != 0.0


## Do one of TRICKS to the samples `from` to `to` of a track; `step` is for "turn".
## False if there is nothing there or no room.
func tape_trick(what: String, t: int, from: int, to: int, step: int = 0) -> bool:
	return core.cmd(OP_TRICK, TRICKS.find(what) + 16 * t, from, to, step) != 0.0


func tape_erase(t: int) -> void:
	core.cmd(OP_ERASE, t, 0, 0, 0)


func tape_clear() -> void:
	core.cmd(OP_CLEAR_TAPE, 0, 0, 0, 0)
	# a long tape is a few hundred megabytes; hand them back now and not a little each frame,
	# because whatever is put on the tape next needs the room
	for i in 110:
		core.cmd(OP_HOUSE, 0, 0, 0, 0)


# the FX pads recorded on tape
func fx_now() -> int:
	return int(_f(F_FX_NOW))


func fx_used() -> bool:
	return _f(F_FX_USED) != 0.0


func fx_version() -> int:
	return int(_f(F_FX_VERSION))


## For each of `cols` slices of [from, to): which pads were held (as bits).
func fx_view(from: int, to: int, cols: int) -> PackedFloat32Array:
	return core.fetch(GET_FX_VIEW, from, to, cols, 0)


func fx_lane() -> PackedFloat32Array:
	return core.fetch(GET_FX_LANE, 0, 0, 0, 0)


func set_fx_lane(pairs: PackedFloat32Array) -> void:
	core.put(PUT_FX_LANE, 0, pairs)


func clear_fx() -> void:
	core.cmd(OP_CLEAR_FX, 0, 0, 0, 0)


# ------------------------------------------------------------- for pictures

func scope_snapshot() -> PackedFloat32Array:
	return core.fetch(GET_SCOPE, 0, 0, 0, 0)


## One cycle of a wave. which: 0 triangle, 1 saw, 2 square, 3 pulse, 4 sine.
func wave_table(which: int, band: int = 0) -> PackedFloat32Array:
	return core.fetch(GET_TABLE, which, band, 0, 0)


func pipes_table() -> PackedFloat32Array:
	return core.fetch(GET_PIPES, 0, 0, 0, 0)


## One cycle of a FAM oscillator (0..15), `points` long.
func fam_wave(type: int, points: int) -> PackedFloat32Array:
	return core.fetch(GET_FAM_WAVE, type, points, 0, 0)


## What a pattern's kick looks like: one point for every 32 samples.
func kick_picture(i: int, points: int) -> PackedFloat32Array:
	return core.fetch(GET_KICK_WAVE, i, points, 0, 0)


## How loud one hit of a pattern's FAM voice or kick is: [peak, loudest 100 ms,
## first half second, the 100 ms around the half-second mark].
func loudness(i: int, kick: bool, note: int = 48) -> PackedFloat32Array:
	return core.fetch(GET_LOUDNESS, i, 1 if kick else 0, note, 0)


# ------------------------------------------------------------------ output

## Try the phone's low-delay sound path. False everywhere else.
func open_fast_output() -> bool:
	return core.cmd(OP_AUDIO_OPEN, 0, 0, 0, 0) != 0.0


func close_fast_output() -> void:
	core.cmd(OP_AUDIO_CLOSE, 0, 0, 0, 0)


## 0 running, 1 delay in ms, 2 rate, 3 burst, 4 bursts held, 5 dropouts, 6 exclusive, 7 low latency granted
func fast_output_info(what: int) -> float:
	return core.cmd(OP_AUDIO_INFO, what, 0, 0, 0)


# ------------------------------------------------------------------ export

## parts: which of the parts (bits 0 to 8) and tape tracks (bits 9 to 12) to hear, 0 for all.
func export_begin(from: int, use_loop: bool, parts: int = 0) -> void:
	offline = true
	_s(F_SOLO, parts)
	core.cmd(OP_EXPORT_BEGIN, from, float(use_loop), 0, 0)


## The song is over: stop playing but let echoes and reverb ring out.
func export_song_over() -> void:
	_s(F_PLAYING, 0.0)


## Render `blocks` blocks as finished 16-bit stereo sound.
func export_pcm(blocks: int) -> PackedByteArray:
	return core.pcm(blocks)


func export_end() -> void:
	core.cmd(OP_EXPORT_END, 0, 0, 0, 0)
	offline = false
