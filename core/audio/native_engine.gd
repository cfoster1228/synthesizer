extends RefCounted
## Sprocket's sound engine, the fast version: a thin wrapper around the C code
## in native/. It has the same functions as core/audio/engine.gd (the original,
## written in GDScript), so the rest of the app does not care which one is
## running. If the plug-in cannot be loaded, the app uses the original.

const Cfg = preload("res://core/config.gd")

## Numbers that mean the same thing here and in native/src/sprocket.h.
enum {
	OP_NOTE_ON = 1, OP_NOTE_OFF, OP_DRUM_HIT, OP_PANIC, OP_ALL_OFF, OP_ENGINE, OP_TEMPO, OP_LOOP, OP_SWING,
	OP_PLAY, OP_STOP, OP_SEEK, OP_RECORD, OP_MIX, OP_UNDO, OP_ERASE, OP_CLEAR_TAPE, OP_TAPE_VERSION, OP_TAPE_HAS,
	OP_TAPE_END, OP_EXPORT_BEGIN, OP_EXPORT_END, OP_FAM_ON, OP_FAM_OFF, OP_FAM_KICK, OP_FX_HELD, OP_FX_FINAL,
	OP_SYNTH_FX, OP_AUDIO_OPEN, OP_AUDIO_CLOSE, OP_AUDIO_INFO, OP_HOUSE, OP_SET, OP_GET, OP_CLEAR_FX, OP_CAN_UNDO,
}
enum {
	F_METRONOME = 1, F_COUNT_IN, F_REC_TRACK, F_PATTERN, F_QUEUED, F_DRUM_ON, F_SEQ_ON, F_FAM_ON, F_KICK_ON,
	F_MASTER, F_SPACE, F_ROOM, F_COMP, F_PLAYING, F_RECORDING, F_POS, F_LOOP_A, F_LOOP_B, F_COUNT_LEFT, F_STEP,
	F_FAM_STEP, F_KICK_STEP, F_PEAK, F_LOAD, F_FX_NOW, F_FX_USED, F_FX_VERSION, F_CLOCK, F_LOOP_ON,
}
enum {
	PUT_SOUND = 1, PUT_ENV, PUT_MOTION, PUT_SFX, PUT_DRUM, PUT_SAMPLE, PUT_DRUM_ROWS, PUT_NOTES, PUT_TRACK,
	PUT_FAM_STEPS, PUT_FAM_SOUND, PUT_RACK, PUT_FX_LANE,
}
enum {
	GET_SCOPE = 1, GET_SAMPLE, GET_TRACK, GET_OVERVIEW, GET_TABLE, GET_PIPES, GET_NOTICES, GET_FLASH, GET_PEAKS,
	GET_FX_LANE, GET_FX_VIEW, GET_FAM_WAVE, GET_KICK_WAVE, GET_RACK_DEFAULTS, GET_KICK_RANGES, GET_DRUM_HIT, GET_LOUDNESS,
}
const NOTICE_NAMES: PackedStringArray = ["", "take_done", "drums_printed", "seq_printed", "fam_printed", "tape_end", "pattern_changed"]
const MAX_CHORD := 12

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
## Set to 1 when a drum is hit; whoever draws it sets it back to 0.
var drum_flash := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
## Samples waiting between the engine and the sound card (Godot output only).
var target_fill := 0
var sample_len := 0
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

func set_patch(engine: int, k: PackedFloat32Array, env: PackedFloat32Array, mot: PackedFloat32Array, fx: int, fxp: PackedFloat32Array) -> void:
	core.cmd(OP_ENGINE, engine, 0, 0, 0)
	core.cmd(OP_SYNTH_FX, fx, 0, 0, 0)
	set_patch_knobs(k, env, mot, fxp)


func set_patch_knobs(k: PackedFloat32Array, env: PackedFloat32Array, mot: PackedFloat32Array, fxp: PackedFloat32Array) -> void:
	core.put(PUT_SOUND, 0, k)
	core.put(PUT_ENV, 0, env)
	core.put(PUT_MOTION, 0, mot)
	core.put(PUT_SFX, 0, fxp)


func set_drum(d: int, p: PackedFloat32Array) -> void:
	core.put(PUT_DRUM, d, p)


func set_sample(data: PackedFloat32Array) -> void:
	sample_len = data.size()
	core.put(PUT_SAMPLE, 0, data)


func get_sample() -> PackedFloat32Array:
	return core.fetch(GET_SAMPLE, 0, 0, 0, 0)


func set_mix(track: int, level: float, pan: float, mute: bool) -> void:
	core.cmd(OP_MIX, track, level, pan, float(mute))


## Hand over all patterns. Each is {"drums": 8 rows of 16, "notes": 16 of
## null or {"n": [midi notes], "len": steps, "vel": 0..1}}.
func set_patterns(list: Array) -> void:
	for i in mini(list.size(), Cfg.PATTERNS):
		var pat: Dictionary = list[i]
		var rows := PackedFloat32Array()
		for row in pat["drums"]:
			for v in row:
				rows.append(float(v))
		core.put(PUT_DRUM_ROWS, i, rows)
		var notes := PackedFloat32Array()
		for st in pat["notes"]:
			var ns: Array = [] if st == null else Array(st["n"])
			var n := mini(ns.size(), MAX_CHORD)
			notes.append(n)
			notes.append(0.0 if st == null else float(st["vel"]))
			notes.append(0.0 if st == null else float(st["len"]))
			for q in MAX_CHORD:
				notes.append(float(ns[q]) if q < n else 0.0)
		core.put(PUT_NOTES, i, notes)


## The steps and the sound of FAM in one pattern, packed by core/fam.gd.
func set_fam_steps(i: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_FAM_STEPS, i, numbers)


func set_fam_sound(i: int, numbers: PackedFloat32Array) -> void:
	core.put(PUT_FAM_SOUND, i, numbers)


func set_rack(knobs: PackedFloat32Array) -> void:
	core.put(PUT_RACK, 0, knobs)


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

func export_begin(from: int, use_loop: bool) -> void:
	offline = true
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
