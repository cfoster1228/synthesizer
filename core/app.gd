extends Node
## The hub of the instrument. It is loaded automatically at start-up and is
## reachable from any script as `App`.
##
## It holds the current project (`song`), owns the audio engine, turns key
## presses into notes, and tells the interface and the lessons what happened
## through signals.

const Cfg = preload("res://core/config.gd")
const NativeEngine = preload("res://core/audio/native_engine.gd")
const ScriptEngine = preload("res://core/audio/engine.gd")
const Synth = preload("res://core/audio/synth.gd")
const Drums = preload("res://core/audio/drums.gd")
const Fx = preload("res://core/audio/fx.gd")
const Song = preload("res://core/song.gd")
const Fam = preload("res://core/fam.gd")
const FamSounds = preload("res://core/amo/sounds.gd")
const Dice = preload("res://core/amo/dice.gd")
const Makers = preload("res://core/amo/makers.gd")
const Rack = preload("res://core/rack.gd")
const Phone = preload("res://core/phone.gd")
const Notation = preload("res://core/music/notation.gd")
const Theory = preload("res://core/music/theory.gd")
const Files = preload("res://core/files.gd")
const Zip = preload("res://core/zip.gd")
const Mods = preload("res://core/mods.gd")
const Songs = preload("res://core/songs.gd")
const Patterns = preload("res://core/patterns.gd")
const Moves = preload("res://core/moves.gd")
const Plugs = preload("res://core/patch_cables.gd")
const Chain = preload("res://core/chain.gd")
const Sounds = preload("res://core/sounds.gd")
const Library = preload("res://core/library.gd")
const Midi = preload("res://core/midi.gd")
const Box = preload("res://core/box.gd")
const Wall = preload("res://core/wall.gd")
const WallBoard = preload("res://core/wall_board.gd")

signal note_played(note: int, vel: float)
signal note_released(note: int)
signal drum_played(index: int)
signal step_reached(step: int)
## Something changed; `what` says which part so displays can refresh:
## mode, page, knobs, slot, pattern, steps, scale, transport, tape, mix,
## song, theme, mods, select, sample, fam, fx, layout, map, chain, kit
signal changed(what: String)
signal knob_moved(index: int, value: float)
## Things the engine reports: take_done, drums_printed, seq_printed, fam_printed, tape_end, song_end, section
signal notice(kind: String)
signal toast(text: String)
## Ask the screen to show the visual (true) or the working screen (false).
@warning_ignore("unused_signal")
signal request_view(on: bool)

## FAM plays David Amo's synth voice and kicks; FX holds his effects.
signal kick_played(vel: float)
signal voice_played(note: int)
signal dice_rolled(what: String)

const MODES: PackedStringArray = ["synth", "drum", "fam", "wall", "seq", "song", "tape", "fx", "mix"]
const MODE_TITLES := {"synth": "SYNTH", "drum": "DRUM", "fam": "FAM", "wall": "WALL", "seq": "SEQ", "song": "SONG", "tape": "TAPE", "fx": "FX", "mix": "MIX"}

## Computer keys laid out like a piano: the home row is the white keys.
const PIANO_KEYS: Array[Key] = [
	KEY_A, KEY_W, KEY_S, KEY_E, KEY_D, KEY_F, KEY_T, KEY_G, KEY_Y, KEY_H, KEY_U, KEY_J,
	KEY_K, KEY_O, KEY_L, KEY_P, KEY_SEMICOLON, KEY_APOSTROPHE,
]
const PIANO_KEY_LABELS: PackedStringArray = [
	"A", "W", "S", "E", "D", "F", "T", "G", "Y", "H", "U", "J", "K", "O", "L", "P", ";", "'",
]
## With scale lock on, each row simply walks up the scale.
const SCALE_ROW_LOW: Array[Key] = [KEY_A, KEY_S, KEY_D, KEY_F, KEY_G, KEY_H, KEY_J, KEY_K, KEY_L, KEY_SEMICOLON, KEY_APOSTROPHE]
const SCALE_ROW_HIGH: Array[Key] = [KEY_Q, KEY_W, KEY_E, KEY_R, KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_P]
const DRUM_KEYS: Array[Key] = [KEY_A, KEY_S, KEY_D, KEY_F, KEY_G, KEY_H, KEY_J, KEY_K]
const FX_KEYS: Array[Key] = [KEY_Q, KEY_W, KEY_E, KEY_R, KEY_T, KEY_Y, KEY_A, KEY_S, KEY_D, KEY_F, KEY_G, KEY_H]

## Sprocket's sound engine: core/audio/native_engine.gd, or core/audio/engine.gd
## on a computer where the plug-in cannot be loaded. Both understand the same words.
var engine
var song: Dictionary = {}
var mods: Mods
var mode := "synth"
var page := 0
var sel_drum := 0
## The step of the current note track that keys write to (-1 for none), counted
## from the start of the pattern.
var sel_step := -1
## The drum hit touched last: its knobs are on the STEP page.
var sel_hit := -1
## Which bar of the pattern the sixteen steps show.
var bar := 0
## Is the big grid open?
var big := false
## CATCH: what is played while the pattern runs goes into the pattern.
var catching := false
## SONG: the section being edited. MIX: the fader touched last (see Chain.PARTS).
var sel_section := 0
var sel_part := 0
## Which dozen pads FX shows.
var fx_bank := 0
var sel_knob := 0
## FAM: which part the knobs and steps belong to ("voice" or "kick"), which
## lane the steps show, and what is under your fingers ("steps", "keys",
## "cables" or "dice").
var part := "voice"
var lane := "note"
var surface := "steps"
## Everywhere else: the slide rule under your fingers instead of the keys.
var ruler := false
var _shake := 0.0
var _runs: Dictionary = {}              # how many keys each finger has passed without lifting
var _pings: Dictionary = {}             # how often each note has been tried out
var _clock_pos := 0                     # see _since_jump()
var _clock_at := 0
var _clock_jump := 0
var sel_jack := 3
## The socket of the sound's patch cables that is chosen, see core/patch_cables.gd.
var sel_socket := "k2"
## Steps held down right now: turning a knob locks its value to them.
var held_steps: Dictionary = {}
var _locked_while_held := false
var sel_fx := 9
var fx_latch := false
var _fx_held: Dictionary = {}
var _fx_latched := 0
var settings := {
	"threaded": true, "buffer": 1280, "latency_trim_ms": 0.0,
	"theme": "dusk", "visual": "", "lessons_done": {}, "key_labels": true,
	"keys_wide": 0, "buzz": true, "fast_audio": true, "ruler": false, "practice": {},
}
var colors: Dictionary = {}
var _inks: Dictionary = {}
## Set by lessons: {"keys": [midi notes], "controls": [names]} to light up.
var hint: Dictionary = {}
## Set by lessons: the map of a song, shown where the keys are ({} for none).
## What is in it: core/songs.gd.
var song_map: Dictionary = {}
## Set by lessons: a sheet of music or a picture in place of the screen and the
## knobs, see ui/score.gd ({} for none).
var score: Dictionary = {}
## Non-empty while a long job (export, save) is running; shown as an overlay.
var busy := ""
var progress := 0.0
var project_name := "untitled"
var last_export := ""
var exports_done := 0              # so that a lesson notices one more, whatever its name
## Recordings of the sounds that have one of their own: slot -> samples.
var samples: Dictionary = {}
var _samples_dirty := true
var library: Library
var midi: Midi
var box: Box
## The wall of cables of this project, and everything that can be done to it.
var wall: WallBoard

var _player: AudioStreamPlayer
var _held: Dictionary = {}
var _held_fam: Dictionary = {}
var _count: Dictionary = {}
var _secret: Dictionary = {}            # notes that are only to be heard, not seen on the keys
var _last_step := -1
var _step_open := false
var _mic_player: AudioStreamPlayer
var _mic_capture: AudioEffectCapture
var _mic_data := PackedFloat32Array()
var mic_recording := false
const MIC_PERMISSION := "android.permission.RECORD_AUDIO"
var headless := false
var testing := false             # a test is running, not a person playing
## True while a note is being played by a lesson demo rather than a person.
var auto_note := false
## While note_played is being sent: 0 for the key that was pressed, 1 and up
## for the extra notes chord mode added on top of it.
var emit_index := 0
## What the key pressed last made sound: one note, or a whole chord.
var last_notes := PackedInt32Array()
## True while the screen is showing a visual instead of the working screen.
var view_visual := false
var _skips_seen := 0
var _skips_stale := true
var _quitting := false
var _asleep := false
## True while the phone's low-delay sound path is in use.
var fast_output := false
var _tape_saved: Array = [0, 0, 0, 0]
var _tape_check_at := 20000
var _skip_check_at := 3000


func _ready() -> void:
	headless = DisplayServer.get_name() == "headless"
	get_tree().auto_accept_quit = false
	DirAccess.make_dir_recursive_absolute("user://projects")
	DirAccess.make_dir_recursive_absolute("user://mods/screens")
	DirAccess.make_dir_recursive_absolute("user://mods/themes")
	DirAccess.make_dir_recursive_absolute("user://mods/lessons")
	var saved = Files.read_json("user://settings.json")
	if saved is Dictionary:
		for key in saved:
			settings[key] = saved[key]
	engine = _make_engine()
	engine.target_fill = int(settings["buffer"])
	mods = Mods.new(self)
	mods.scan()
	library = Library.new(self)
	midi = Midi.new(self)
	box = Box.new(self)
	wall = WallBoard.new(self)
	set_theme(String(settings["theme"]))
	song = Song.new_song()
	var auto = Files.read_json("user://autosave.json")
	if auto is Dictionary and auto.has("slots"):
		song = Song.repair(auto)
		project_name = String(song.get("name", "untitled"))
	_read_samples("user://autosave_")
	var blank := true
	for t in Cfg.TRACKS:
		var path := "user://autosave_track%d.wav" % (t + 1)
		if FileAccess.file_exists(path):
			engine.set_tape_samples(t, Files.read_float_mono(path))
			blank = false
		_tape_saved[t] = engine.tape_version(t)
	if blank:                                   # a lesson's names without the lesson's clips
		song.erase("track_names")
	apply_song()
	_start_audio()
	midi.start()
	box.start()


## The fast engine is a plug-in. Should it fail to load, the original engine
## still plays everything except FAM and the FX rack.
func _make_engine():
	const PLUGIN := "res://addons/sprocket_engine/sprocket_engine.gdextension"
	if OS.get_cmdline_user_args().has("--old-engine"):
		return ScriptEngine.new()
	if not ClassDB.class_exists("SprocketCore") and FileAccess.file_exists(PLUGIN):
		GDExtensionManager.load_extension(PLUGIN)
	if ClassDB.class_exists("SprocketCore"):
		return NativeEngine.new()
	push_warning("The fast sound engine could not be loaded, using the original one.")
	return ScriptEngine.new()


func _start_audio() -> void:
	_player = AudioStreamPlayer.new()
	add_child(_player)
	if engine.FULL:
		fast_output = bool(settings["fast_audio"]) and engine.open_fast_output()
		if not fast_output:
			_player.stream = load("res://core/audio/output_stream.gd").new()
			_player.play()
	else:
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = Cfg.SR
		gen.buffer_length = 0.2
		_player.stream = gen
		_player.play()
		engine.start(_player.get_stream_playback() as AudioStreamGeneratorPlayback, bool(settings["threaded"]))
	update_latency()


## How long it takes from pressing a key to hearing it, in seconds.
func sound_delay() -> float:
	var touch := 0.012
	if not engine.FULL:
		return float(engine.target_fill) / Cfg.SR + AudioServer.get_output_latency() + touch
	if fast_output:
		return engine.fast_output_info(1) / 1000.0 + touch
	return AudioServer.get_output_latency() + AudioServer.get_time_to_next_mix() + touch


## Work out how far to shift hand-played recordings so they line up.
func update_latency() -> void:
	var seconds := sound_delay() + float(settings["latency_trim_ms"]) / 1000.0
	engine.comp = int(round(maxf(seconds, 0.0) * Cfg.SR / Cfg.BLOCK)) * Cfg.BLOCK


func _exit_tree() -> void:
	_silence()


func _silence() -> void:
	if engine == null:
		return
	if engine.FULL:
		engine.close_fast_output()
		fast_output = false
	else:
		engine.stop()
		engine.release_output()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			shutdown()
		NOTIFICATION_APPLICATION_PAUSED:
			_to_background()
		NOTIFICATION_APPLICATION_RESUMED:
			_to_foreground()


## Another app came to the front: finish the take, save everything, and let go
## of the phone's sound so nothing plays (or drains the battery) unseen.
func _to_background() -> void:
	if engine == null or _quitting:
		return
	_asleep = true
	release_all()
	if engine.playing or engine.recording or engine.count_in_left > 0:
		stop()
	autosave()
	if fast_output:
		engine.close_fast_output()
	else:
		_player.stream_paused = true


func _to_foreground() -> void:
	if engine == null or not _asleep:
		return
	_asleep = false
	_player.stream_paused = false
	if fast_output and not engine.open_fast_output():
		# someone else holds the fast path: it is tried again while we run
		toast.emit("Waiting for the phone's sound...")
	_skips_stale = true


## Save what should be remembered, stop the audio cleanly, then quit.
func shutdown(exit_code: int = 0) -> void:
	if _quitting:
		return
	_quitting = true
	autosave()
	_silence()
	_player.stop()
	# give the sound card thread a moment to let go before the program ends
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(exit_code)


func _process(_dt: float) -> void:
	if engine == null or _quitting or _asleep:
		return
	engine.refresh()
	_since_jump()
	if not engine.FULL and not engine.is_threaded():
		engine.pump(maxi(engine.target_fill, 2400))
	for kind in engine.take_notices():
		_on_notice(kind)
	var step: int = engine.cur_step
	if step != _last_step:
		_last_step = step
		if step >= 0:
			step_reached.emit(step)
			_tell_fam_step()
	if mic_recording:
		_mic_poll()
	_follow_hands()
	box.poll()
	wall.poll()
	var now := Time.get_ticks_msec()
	if engine.FULL:
		if now > _skip_check_at:
			_skip_check_at = now + 2000
			if busy == "" and not engine.recording:
				update_latency()
	else:
		_watch_dropouts()
	# keep the tape safe on disk while nothing is happening, in case of a crash
	if now > _tape_check_at:
		_tape_check_at = now + 20000
		if not engine.playing and not engine.recording and busy == "":
			autosave_tape()


## If the sound card keeps running dry (crackles), keep a little more audio
## queued. Costs a few milliseconds of delay, cures the crackle.
func _watch_dropouts() -> void:
	var now := Time.get_ticks_msec()
	if busy != "":
		# exporting pauses live sound on purpose; do not count that as crackle
		_skips_stale = true
		return
	if now < _skip_check_at or headless:
		return
	_skip_check_at = now + 1000
	var pb := _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var skips := pb.get_skips()
	if _skips_stale:
		_skips_stale = false
		_skips_seen = skips
		_skip_check_at = now + 2000
		return
	if skips > _skips_seen + 2 and int(engine.target_fill) < 4096 and float(engine.cpu_load) < 0.7:
		engine.target_fill += 256
		settings["buffer"] = engine.target_fill
		update_latency()
	_skips_seen = skips


func _on_notice(kind: String) -> void:
	match kind:
		"take_done":
			changed.emit("tape")
			changed.emit("transport")
		"drums_printed":
			song["drum_on"] = false
			toast.emit("Drums are on tape now. The live drum pattern is muted.")
			changed.emit("pattern")
		"seq_printed":
			song["seq_on"] = false
			toast.emit("The note pattern is on tape now. The live pattern is muted.")
			changed.emit("pattern")
		"fam_printed":
			song["fam_on"] = false
			song["kick_on"] = false
			toast.emit("FAM is on tape now. Its live pattern is muted.")
			changed.emit("pattern")
		"tape_end":
			toast.emit("End of tape.")
			changed.emit("transport")
		"pattern_changed":
			song["pattern"] = engine.pattern
			_in_range()
			changed.emit("pattern")
			changed.emit("steps")
		"song_end":
			changed.emit("transport")
			changed.emit("chain")
		"section":
			changed.emit("chain")
	notice.emit(kind)


# ================================================================ theme

const DEFAULT_COLORS := {
	"body": "#222b33", "panel": "#2c3742", "panel_lo": "#19212a", "edge": "#3d4b59",
	"label": "#e8e4d8", "label_dim": "#8c98a4",
	"button": "#3a4754", "button_on": "#f2e9d0", "button_text": "#e8e4d8", "button_text_on": "#1b232b",
	"key_white": "#f4efe2", "key_white_down": "#d9cfb4", "key_black": "#232a31", "key_black_down": "#4a5560",
	"key_text": "#9a9484", "in_scale": "#4fd1a5", "out_scale": "#b9b3a4", "hint": "#ffc857",
	"rec": "#ff5a4f", "play": "#4fd1a5",
	"screen_bg": "#0d1218", "screen_ink": "#f2e9d0", "screen_dim": "#56636f",
	"screen_a": "#ff6b5a", "screen_b": "#4fd1a5", "screen_c": "#ffc857", "screen_d": "#58b7ff",
}


func set_theme(id: String) -> void:
	colors = {}
	for key in DEFAULT_COLORS:
		colors[key] = Color.html(DEFAULT_COLORS[key])
	var data: Dictionary = mods.themes.get(id, {})
	for key in data.get("colors", {}):
		var value := String(data["colors"][key])
		if Color.html_is_valid(value):
			colors[key] = Color.html(value)
	settings["theme"] = id
	changed.emit("theme")


## A light tap you can feel, on phones that can.
func buzz(strength: float = 0.35) -> void:
	if bool(settings.get("buzz", true)):
		Phone.buzz(strength)


func color(key: String) -> Color:
	return colors.get(key, Color.MAGENTA)


## For words on a colored ground: the color asked for, where it can be read, and otherwise as
## much darker or lighter as it takes. Pale themes need that, and themes people make.
func ink(wanted: Color, ground: Color) -> Color:
	var key := wanted.to_rgba32() << 32 | ground.to_rgba32()
	if not _inks.has(key):
		var g := ground.srgb_to_linear().get_luminance() + 0.05
		var c := wanted
		for i in range(1, 20):
			var l := c.srgb_to_linear().get_luminance() + 0.05
			if maxf(l / g, g / l) >= 3.8:
				break
			c = wanted.darkened(i * 0.05) if g > 0.23 else wanted.lightened(i * 0.05)
		_inks[key] = c
	return _inks[key]


# ============================================================ applying state

func slot() -> Dictionary:
	return song["slots"][int(song["slot"])]


func engine_id() -> String:
	return String(slot()["engine"])


func engine_info() -> Dictionary:
	return Song.ENGINES[Song.engine_index(engine_id())]


func cur_pattern() -> Dictionary:
	return song["patterns"][int(song["pattern"])]


func fam() -> Dictionary:
	return cur_pattern()["fam"]


## The steps of the note track being worked on. `make` gives an empty one its steps.
func cur_notes(make: bool = false) -> Array:
	return Patterns.notes(cur_pattern(), int(song["lane"]), make)


## Push the whole project into the audio engine.
func apply_song() -> void:
	Theory.use_key(int(song["key"]), String(song["scale"]))
	engine.song_on = false
	for i in Cfg.SLOTS:
		_push_sample(i)
	engine.set_patch(0, Song.pack_sound(slot(), int(song["slot"])))
	for t in Patterns.LANES:
		apply_track(t)
	for d in Cfg.DRUMS:
		apply_drum(d)
	for i in Cfg.PATTERNS:
		apply_pattern(i)
	_apply_runs()
	engine.queued_pattern = -1
	engine.pattern = int(song["pattern"])
	for i in Cfg.PATTERNS:
		apply_fam(i)
	apply_mix()
	apply_parts()
	apply_rack()
	wall.apply()
	apply_chain()
	engine.set_fx_lane(_floats(song["fx_lane"]))
	engine.set_tempo(float(song["bpm"]))
	_apply_loop()
	engine.swing = float(song["swing"])
	engine.metronome = bool(song["metronome"])
	engine.count_in_beats = 4 if bool(song["count_in"]) else 0
	engine.rec_track = int(song["track"])
	bar = 0
	sel_hit = -1
	sel_section = 0
	changed.emit("song")


static func _floats(a: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for x in a:
		out.append(float(x))
	return out


## The chosen sound goes to the keys and to every note track that plays it.
func apply_patch() -> void:
	var i := int(song["slot"])
	var p := Song.pack_sound(slot(), i)
	engine.set_patch(0, _live_patch())
	for t in Patterns.LANES:
		if int(song["tracks"][t]) == i:
			engine.set_patch(t + 1, p)


func apply_track(t: int) -> void:
	var i := int(song["tracks"][t])
	engine.set_patch(t + 1, Song.pack_sound(song["slots"][i], i))


func apply_drum(d: int) -> void:
	engine.set_drum(d, _floats(song["kit"][d]))


## Hand the drums and notes of pattern `i` (or the current one) to the engine.
func apply_pattern(i: int = -1) -> void:
	if i < 0:
		i = int(song["pattern"])
	var pat: Dictionary = song["patterns"][i]
	engine.set_pattern_shape(i, Patterns.pack_shape(pat))
	engine.set_pattern_drums(i, Patterns.pack_drums(pat))
	for t in Patterns.LANES:
		engine.set_pattern_notes(i, t, Patterns.pack_lane(pat, t))
	if engine.FULL:
		for t in Patterns.LANES:
			engine.set_pattern_moves(i, t, Moves.pack(pat, t))


## Which of the live patterns run.
func _apply_runs() -> void:
	engine.drum_on = bool(song["drum_on"])
	engine.seq_on = bool(song["seq_on"])
	engine.fam_on = bool(song["fam_on"])
	engine.kick_on = bool(song["kick_on"])


## Hand FAM's steps and sound in pattern `i` (or the current one) to the engine.
func apply_fam(i: int = -1) -> void:
	if i < 0:
		i = int(song["pattern"])
	var f: Dictionary = song["patterns"][i]["fam"]
	engine.set_fam_steps(i, Fam.pack_steps(f, int(song["key"]), String(song["scale"])))
	engine.set_fam_sound(i, Fam.pack_sound(f))


func apply_rack() -> void:
	engine.set_rack(Rack.pack(song["rack"]))
	engine.set_rack2(Rack.pack2(song["rack2"]))
	engine.set_finishers(Rack.finisher_bits(song["rack"]))


func apply_mix() -> void:
	for t in Cfg.TRACKS:
		engine.set_mix(t, float(song["levels"][t]), float(song["pans"][t]), int(song["mutes"][t]) != 0)
	engine.master = float(song["master"])
	engine.space = float(song["space"])
	engine.room = float(song["room"])


## The faders of the live parts, and the pump.
func apply_parts() -> void:
	for i in Chain.PARTS.size():
		var p: Dictionary = song["parts"][Chain.PARTS[i]]
		engine.set_part(i, 0, float(p["level"]))
		engine.set_part(i, 1, float(p["pan"]))
		engine.set_part(i, 2, float(p["width"]))
		engine.set_part(i, 3, float(p["send"]))
		engine.set_part(i, 4, float(p["pump"]))
		engine.set_part(i, 5, float(p["mute"]))
	var pump: Dictionary = song["pump"]
	engine.set_pump(float(pump["amount"]), float(pump["time"]), int(pump["source"]) == 1)


## The song goes to the engine bar by bar.
func apply_chain() -> void:
	engine.set_song(Chain.pack(song["chain"]))


## Where the tape turns back: while a song plays, that is its own business.
func _apply_loop() -> void:
	if engine.song_on:
		var chain: Array = song["chain"]
		var i := clampi(sel_section, 0, chain.size() - 1)
		engine.set_loop(bool(song.get("song_loop", false)), Chain.start_of(chain, i), int(chain[i]["bars"]))
	else:
		engine.set_loop(bool(song["loop_on"]), int(song["loop_start"]), int(song["loop_bars"]))


# ================================================================== notes

## The notes a key should sound, after scale lock and chord mode.
func notes_for(note: int) -> PackedInt32Array:
	var n := snapped_note(note)
	var chord := int(song["chord"])
	if chord > 0:
		return Theory.diatonic_chord(n, int(song["key"]), String(song["scale"]), 3 if chord == 1 else 4)
	return PackedInt32Array([n])


## Where scale lock moves a note to.
func snapped_note(note: int) -> int:
	var scale := String(song["scale"])
	var chord := int(song["chord"])
	if bool(song["lock"]) or chord > 0:
		return Theory.snap(note, int(song["key"]), Theory.chord_scale(scale) if chord > 0 else scale)
	return note


## Start the note(s) for one key or finger. `source` is any unique name for
## it, used again to release. Returns the notes that actually sound.
func press(source: String, note: int, vel: float = 0.8) -> PackedInt32Array:
	if _held.has(source):
		release(source)
	if mode == "fam":
		return _press_fam(source, note, vel)
	var ns := notes_for(clampi(note, 0, 127))
	_held[source] = ns
	var fresh := _count.is_empty()
	for n in ns:
		_secret.erase(n)
		_count[n] = int(_count.get(n, 0)) + 1
		_sound_on(n, vel)
	last_notes = ns
	for i in ns.size():
		emit_index = i
		note_played.emit(ns[i], vel)
	emit_index = 0
	if mode == "seq" and sel_step >= 0:
		_write_step(ns, fresh, vel)
	elif catching and mode != "wall":
		_catch_notes(source, ns, fresh, vel)
	return ns


## In WALL the keys play the wall, everywhere else the chosen sound.
func _sound_on(n: int, vel: float) -> void:
	if mode == "wall":
		if engine.FULL:
			engine.wall_note(n, maxf(vel, 0.01))
	else:
		engine.note_on(n, vel)


## A finger that is down already moves on to another key. Where the sound is
## tied the tone goes on; elsewhere it is one key after the other.
func slide_to(source: String, note: int, vel: float = 0.8) -> PackedInt32Array:
	_runs[source] = int(_runs.get(source, 0)) + 1
	if not _held.has(source) or _held_fam.has(source) or not ties() or (mode == "seq" and sel_step >= 0):
		return press(source, note, vel)
	var ns := notes_for(clampi(note, 0, 127))
	var was: PackedInt32Array = _held[source]
	if ns == was:
		return ns
	_catch_end(source)
	_held[source] = ns
	for n in ns:
		_count[n] = int(_count.get(n, 0)) + 1
		_sound_on(n, vel)
	for n in was:
		_let_go(n)
	last_notes = ns
	for i in ns.size():
		emit_index = i
		note_played.emit(ns[i], vel)
	emit_index = 0
	if catching and mode != "wall":
		_catch_notes(source, ns, true, vel)
	return ns


## The most keys one finger has run over in one go.
func longest_run() -> int:
	return _runs.values().max() if not _runs.is_empty() else 0


func forget_runs() -> void:
	_runs.clear()


## Does a new key change the pitch of the tone that is sounding?
func ties() -> bool:
	return mode == "wall" or (mode != "fam" and (int(slot()["mono"]) == 2 or engine_id() == "acid"))


func _let_go(n: int) -> void:
	var c := int(_count.get(n, 1)) - 1
	if c <= 0:
		_count.erase(n)
		_secret.erase(n)
		if mode == "wall" and engine.FULL:
			engine.wall_note(n, 0.0)
		else:
			engine.note_off(n)
		note_released.emit(n)
	else:
		_count[n] = c


## Vibrato that belongs to the finger on the slide rule and not to the sound: 0 to 1.
func set_shake(v: float) -> void:
	v = snappedf(clampf(v, 0.0, 1.0), 0.05)
	if v == _shake:
		return
	_shake = v
	engine.set_patch(0, _live_patch())


func shake() -> float:
	return _shake


## The sound under your fingers, shaking or not.
func _live_patch() -> PackedFloat32Array:
	var p := Song.pack_sound(slot(), int(song["slot"]))
	if _shake > 0.0:
		if p[16] < 0.02 and p[17] < 0.02:
			p[15] = 0.83                    # about six times a second, unless the sound has a speed of its own
		p[16] = maxf(p[16], 0.7 * _shake)
	return p


func set_ruler(on: bool, keep: bool = true) -> void:
	if keep and bool(settings.get("ruler", false)) != on:
		settings["ruler"] = on
		save_settings()
	if ruler == on:
		return
	release_all()
	set_shake(0.0)
	ruler = on
	changed.emit("ruler")


func release(source: String) -> void:
	if not _held.has(source):
		return
	var ns: PackedInt32Array = _held[source]
	_held.erase(source)
	_catch_end(source)
	if _held_fam.has(source):
		_held_fam.erase(source)
		for n in ns:
			engine.fam_note_off(n)
			note_released.emit(n)
		return
	for n in ns:
		_let_go(n)
	if _count.is_empty() and _step_open:
		_step_open = false
		sel_step = (sel_step + 1) % Patterns.steps(cur_pattern())
		@warning_ignore("integer_division")
		bar = sel_step / Cfg.STEPS
		changed.emit("select")


func release_all() -> void:
	for source in _held.keys():
		release(source)
	if not _fx_held.is_empty() or _fx_latched != 0:
		_fx_held.clear()
		_fx_latched = 0
		_push_fx()


func sounding_notes() -> Array:
	var out := _count.keys()
	if not _secret.is_empty():
		out = out.filter(func(n) -> bool: return not _secret.has(n))
	for source in _held_fam:
		if part == "voice" and _held.has(source):
			out.append(_held[source][0])
	out.sort()
	return out


func hit_drum(d: int, vel: float = 0.9) -> void:
	engine.drum_hit(d, vel)
	drum_played.emit(d)
	if catching:
		_catch_drum(d, vel)


## Play a note for a moment without anyone holding a key (used by lessons).
func ping(note: int, seconds: float = 0.4, vel: float = 0.8, shown: bool = true) -> void:
	var source := "ping%d" % note
	if _held.has(source):
		release(source)
	_pings[source] = int(_pings.get(source, 0)) + 1
	var mine: int = _pings[source]
	_held[source] = PackedInt32Array([note])
	if shown:
		_secret.erase(note)
	elif not _count.has(note):
		_secret[note] = true
	_count[note] = int(_count.get(note, 0)) + 1
	_sound_on(note, vel)
	auto_note = true
	note_played.emit(note, vel)
	auto_note = false
	await get_tree().create_timer(seconds).timeout
	if int(_pings[source]) == mine:         # not if the same note has been tried again since
		release(source)


func scope_snapshot() -> PackedFloat32Array:
	return engine.scope_snapshot()


# ========================================================= computer keys

func _input(event: InputEvent) -> void:
	if event is InputEventMIDI:
		midi.event(event)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or k.echo:
		return
	if k.ctrl_pressed or k.meta_pressed or k.alt_pressed:
		if k.pressed and not k.alt_pressed:
			_shortcut(k)
		return
	var code := k.physical_keycode
	var source := "key%d" % code
	if not k.pressed:
		release(source)
		fx_release(source)
		return
	match code:
		KEY_SPACE:
			toggle_play()
			return
		KEY_ENTER, KEY_KP_ENTER:
			toggle_record()
			return
		KEY_BACKSPACE:
			stop()
			return
		KEY_Z:
			set_octave(int(song["octave"]) - 1)
			return
		KEY_X:
			set_octave(int(song["octave"]) + 1)
			return
		KEY_TAB:
			set_page((page + 1) % pages().size())
			return
		KEY_LEFT:
			sel_knob = posmod(sel_knob - 1, 4)
			changed.emit("knobs")
			return
		KEY_RIGHT:
			sel_knob = posmod(sel_knob + 1, 4)
			changed.emit("knobs")
			return
		KEY_UP, KEY_DOWN:
			var info: Dictionary = knob_info()[sel_knob]
			var steps := int(info.get("steps", 0))
			if info.get("off", false):
				return
			var d := (1.0 / (steps - 1)) if steps > 1 else 0.02
			set_knob(sel_knob, float(info["value"]) + (d if code == KEY_UP else -d))
			return
		KEY_ESCAPE:
			engine.panic()
			release_all()
			return
		KEY_DELETE:
			if mode == "wall" and wall.sel != "":
				wall.remove(wall.sel)
			elif mode == "wall" and not wall.sel_plug.is_empty():
				wall.unplug(wall.sel_plug[0], wall.sel_plug[1])
			return
	if code >= KEY_1 and code <= KEY_8:
		select_number(code - KEY_1 + (8 if k.shift_pressed and mode in ["seq", "fam", "drum"] else 0))
		return
	if mode == "fx":
		if code == KEY_B:
			set_fx_bank(fx_bank + 1)
		var pad := FX_KEYS.find(code)
		if pad >= 0:
			fx_pad(source, pad)
		return
	var note := key_to_note(code)
	if note >= 0:
		press(source, note, 0.8)
	elif mode == "drum":
		var d := DRUM_KEYS.find(code)
		if d >= 0:
			select_drum(d)
			hit_drum(d)


## Ctrl (or Cmd) with a letter: the usual ones, by what is printed on the key.
func _shortcut(k: InputEventKey) -> void:
	match k.keycode:
		KEY_Z:
			if mode in ["tape", "mix", "fx"]:
				undo_take()
			elif mode == "fam":
				undo_dice()
			elif mode == "wall":
				if k.shift_pressed:
					wall.redo()
				else:
					wall.undo()
			elif k.shift_pressed:
				redo_pattern()
			else:
				undo_pattern()
		KEY_Y:
			if mode == "wall":
				wall.redo()
			else:
				redo_pattern()
		KEY_C:
			copy_pattern()
		KEY_V:
			paste_pattern()


## Which note a computer key plays right now (-1 for none).
func key_to_note(code: Key) -> int:
	if mode == "drum":
		return -1
	var octave := int(song["octave"])
	if bool(song["lock"]) or int(song["chord"]) > 0:
		var key := int(song["key"])
		var scale := String(song["scale"])
		if int(song["chord"]) > 0:
			scale = Theory.chord_scale(scale)
		var size := Theory.scale_intervals(scale).size()
		var i := SCALE_ROW_LOW.find(code)
		if i >= 0:
			return Theory.degree_note(i, key, scale, octave)
		i = SCALE_ROW_HIGH.find(code)
		if i >= 0:
			return Theory.degree_note(i + size, key, scale, octave)
		return -1
	var p := PIANO_KEYS.find(code)
	if p >= 0:
		return (octave + 1) * 12 + p
	return -1


## The number keys 1-8 (and the numbered buttons) pick whatever the current
## mode has eight or four of.
func select_number(i: int) -> void:
	match mode:
		"synth":
			set_slot(i)
		"drum":
			if i >= Cfg.DRUMS:
				set_pattern(i)
				return
			select_drum(i)
			hit_drum(i)
		"seq", "fam":
			set_pattern(i)
		"song":
			if i < (song["chain"] as Array).size():
				select_section(i)
		"fx":
			if i < Rack.NAMES.size() - Rack.LIVE:
				toggle_finisher(i)
		"tape", "mix":
			if i < Cfg.TRACKS:
				set_track(i)


# ============================================================ mode & pages

func set_mode(m: String) -> void:
	if not MODES.has(m) or m == mode:
		return
	release_all()
	# a wall nobody has touched need not stand there and use up the battery
	if mode == "wall" and wall.untouched and String(wall.now()["name"]) == String(Wall.FIRST["name"]):
		wall.power(false, true)
	mode = m
	if m == "wall" and not wall.is_on():
		wall.power(true, true)
	page = 0
	sel_step = -1
	big = false
	tricks_open = false
	held_steps.clear()
	_step_open = false
	if m == "song":
		if (song["chain"] as Array).is_empty():
			song["chain"].append(Chain.section(int(song["pattern"]), 4, "Intro"))
			apply_chain()
		sel_section = clampi(sel_section, 0, song["chain"].size() - 1)
	elif not engine.playing:
		_song_run(false)
	changed.emit("mode")
	changed.emit("knobs")
	if m in ["fam", "fx", "song", "wall"] and not engine.FULL:
		toast.emit("%s needs the fast sound engine, which could not be loaded on this computer." % MODE_TITLES[m])


func pages() -> PackedStringArray:
	match mode:
		"synth":
			var out: PackedStringArray = ["SOUND"]
			if (engine_info()["knobs"] as Array).size() > 4:
				out.append("MORE")
			out.append_array(PackedStringArray(["ENVELOPE", "MOTION"]))
			if engine.FULL:
				out.append("CABLES")
			out.append("EFFECT")
			if engine.FULL:
				out.append_array(PackedStringArray(["EFFECT 2", "ARP"]))
			return out
		"drum":
			return PackedStringArray(["DRUM", "GROOVE", "MAKER", "STEP"])
		"fam":
			var out: PackedStringArray = []
			for pg in Fam.pages(fam(), part):
				out.append(pg[0])
			if part == "voice":
				out.append_array(PackedStringArray(["CABLE", "EFFECT"]))
			out.append_array(PackedStringArray(["GROOVE", "MAKER"]))
			return out
		"wall":
			return PackedStringArray(["WALL"])
		"fx":
			return PackedStringArray([fx_name(sel_fx).to_upper(), "MASTER"])
		"seq":
			return PackedStringArray(["STEP", "GROOVE", "FEEL", "TRACK"])
		"song":
			return PackedStringArray(["SECTION", "GROOVE", "PUMP"])
		"tape":
			return PackedStringArray(["TRACK", "LOOP"])
		_:
			return PackedStringArray(["LEVELS", "PAN", "MASTER", "PART", "PUMP"])


func page_name() -> String:
	var p := pages()
	return p[clampi(page, 0, p.size() - 1)]


func set_page(i: int) -> void:
	page = clampi(i, 0, pages().size() - 1)
	changed.emit("page")
	changed.emit("knobs")


# ================================================================== knobs

static func _knob(label: String, value: float, text: String, steps: int = 0) -> Dictionary:
	return {"label": label, "value": clampf(value, 0.0, 1.0), "text": text, "steps": steps}


static func _blank() -> Dictionary:
	return {"label": "", "value": 0.0, "text": "", "steps": 0, "off": true}


## In WALL the knobs are on the modules. But a box with four knobs, a MIDI keyboard and the
## arrow keys turn those of the chosen one.
func _wall_knobs() -> Array:
	var m := Wall.find(wall.now(), wall.sel)
	var out: Array = []
	for i in 4:
		if m.is_empty() or i >= (m["k"] as Array).size():
			out.append(_blank())
		else:
			out.append(_knob(Wall.KINDS[m["kind"]]["knobs"][i][1], float(m["k"][i]), Wall.knob_text(m, i), maxi(Wall.knob_steps(m, i), 0)))
	return out


## What the four knobs control right now.
func knob_info() -> Array:
	var out: Array = []
	var pg := page_name()
	if mode == "wall":                          # those of the module whose name was tapped
		return _wall_knobs()
	if mode == "fam" and page < Fam.pages(fam(), part).size():
		return _fam_knobs()
	if mode == "fam" and pg == "EFFECT":
		return _fam_effect_knobs()
	if mode == "fx" and page == 0:
		return _fx_knobs()
	if mode in ["seq", "drum", "song"] and pg in ["STEP", "FEEL", "TRACK", "SECTION"]:
		return _step_knobs(pg)
	match pg:
		"MAKER":
			return _maker_knobs()
		"PART":
			return _part_knobs()
		"PUMP":
			var pump: Dictionary = song["pump"]
			out.append(_knob("Pump", float(pump["amount"]), "off" if float(pump["amount"]) < 0.01 else Song.pct(float(pump["amount"]))))
			out.append(_knob("Length", (float(pump["time"]) - 0.25) / 0.75, "%.2f beat" % float(pump["time"])))
			out.append(_knob("Set off by", float(pump["source"]), ["the kick", "every beat"][int(pump["source"])], 2))
			if mode == "mix":
				var obeys := int(song["parts"][Chain.PARTS[sel_part]]["pump"])
				out.append(_knob(Chain.PART_NAMES[sel_part] + " obeys", obeys, ["no", "yes"][obeys], 2))
			else:
				out.append(_blank())
		"CABLE":
			var c: Array = fam()["cables"]["c"][sel_jack]
			out.append(_knob("Into", sel_jack / 7.0, Fam.JACKS[sel_jack], 8))
			out.append(_knob("From", int(c[0]) / 7.0, "nothing" if int(c[0]) == 0 else Fam.SOURCES[int(c[0])], 8))
			if int(c[0]) == 0:
				out.append(_blank())
			else:
				out.append(_knob("Amount", int(c[1]) / 127.0, "%+d" % int(round((int(c[1]) - 64) / 0.63))))
			out.append(_blank())
		"SOUND", "MORE":
			var s := slot()
			var names: Array = engine_info()["knobs"]
			var base := 4 if pg == "MORE" else 0
			for i in 4:
				var idx := base + i
				if idx < names.size():
					var v := float(s["k"][idx])
					var steps := Song.knob_steps(engine_id(), idx)
					out.append(_knob(names[idx], v, Song.sound_text(engine_id(), idx, v), steps))
				else:
					out.append(_blank())
		"ENVELOPE":
			for i in 4:
				var v := float(slot()["env"][i])
				out.append(_knob(Song.ENV_KNOBS[i], v, Song.env_text(i, v)))
		"MOTION":
			for i in 4:
				var v := float(slot()["mot"][i])
				out.append(_knob(Song.MOTION_KNOBS[i], v, Song.motion_text(i, v)))
		"CABLES":                            # the patch bay covers the first two
			out.append_array([_blank(), _blank()])
			out.append(_knob("Speed", float(slot()["mot"][0]), Song.motion_text(0, float(slot()["mot"][0]))))
			var c: Dictionary = slot()["cables"]
			if c.has(sel_socket):
				var far := float(c[sel_socket][1])
				out.append(_knob("Amount", far * 0.5 + 0.5, "%+d" % roundi(far * 100.0)))
			else:
				out.append(_blank())
		"EFFECT", "EFFECT 2":
			var second := "2" if pg == "EFFECT 2" else ""
			var type := int(slot()["fx" + second])
			for i in 4:
				var v := float(slot()["fxp" + second][i])
				if type == Fx.OFF:
					out.append(_blank())
				else:
					out.append(_knob(Fx.KNOBS[type][i], v, Song.fx_text(type, i, v), Song.fx_steps(type, i)))
		"ARP":
			var a: Array = slot()["arp"]
			out.append(_knob(Song.ARP_KNOBS[0], int(a[0]) / 6.0, Song.ARP_MODES[int(a[0])], 7))
			if int(a[0]) == 0:
				# with the arpeggiator off: may notes sound together, or only one at a time?
				if engine_id() == "acid":
					out.append(_knob("Keys", 1.0, "One"))
				else:
					out.append(_knob("Keys", int(slot()["mono"]) / 2.0, Song.KEY_MODES[int(slot()["mono"])], 3))
				for i in 2:
					out.append(_blank())
			else:
				out.append(_knob(Song.ARP_KNOBS[1], int(a[1]) / 5.0, Song.ARP_RATES[int(a[1])], 6))
				out.append(_knob(Song.ARP_KNOBS[2], (int(a[2]) - 1) / 3.0, str(int(a[2])), 4) if int(a[0]) != 6 else _blank())
				out.append(_knob(Song.ARP_KNOBS[3], float(a[3]), Song.pct(float(a[3]))))
		"DRUM":
			for i in 4:
				var v := float(song["kit"][sel_drum][1 + i])
				out.append(_knob(Drums.KNOBS[i], v, Song.pct(v)))
		"GROOVE":
			var sw := float(song["swing"])
			out.append(_knob("Swing", sw / 0.66, Song.pct(sw / 0.66)))
			var b := float(song["bpm"])
			out.append(_knob("Tempo", (b - 40.0) / 200.0, "%d bpm" % int(b)))
			if mode == "fam":
				var ln := int(fam_lanes()["len"])
				out.append(_knob("Steps", (ln - 1) / 15.0, str(ln), 16))
				if part == "voice":
					var o := int(fam()["octave"])
					out.append(_knob("Octave", o / 5.0, "%+d" % (o - 2) if o != 2 else "0", 6))
				else:
					out.append(_blank())
			else:
				out.append(_blank())
				out.append(_blank())
		"TRACK":
			var t := int(song["track"])
			var lv := float(song["levels"][t])
			out.append(_knob("Level %d" % (t + 1), lv, Song.pct(lv)))
			var pn := float(song["pans"][t])
			out.append(_knob("Pan %d" % (t + 1), pn * 0.5 + 0.5, _pan_text(pn)))
			out.append(_blank())
			out.append(_blank())
		"LOOP":
			var ls := int(song["loop_start"])
			var lb := int(song["loop_bars"])
			out.append(_knob("Start", ls / 31.0, "bar %d" % (ls + 1), 32))
			out.append(_knob("Length", minf((lb - 1) / 15.0, 1.0), "%d bar%s" % [lb, "" if lb == 1 else "s"], 16))
			out.append(_blank())
			out.append(_blank())
		"LEVELS":
			for t in 4:
				var v := float(song["levels"][t])
				out.append(_knob("Track %d" % (t + 1), v, Song.pct(v)))
		"PAN":
			for t in 4:
				var v := float(song["pans"][t])
				out.append(_knob("Pan %d" % (t + 1), v * 0.5 + 0.5, _pan_text(v)))
		"MASTER":
			var m := float(song["master"])
			out.append(_knob("Volume", m, Song.pct(m)))
			var sp := float(song["space"])
			out.append(_knob("Space", sp, Song.pct(sp)))
			var rm := float(song["room"])
			out.append(_knob("Room", rm, Song.pct(rm)))
			var b := float(song["bpm"])
			out.append(_knob("Tempo", (b - 40.0) / 200.0, "%d bpm" % int(b)))
	return out


static func _pan_text(p: float) -> String:
	if absf(p) < 0.04:
		return "center"
	return ("L %d" if p < 0.0 else "R %d") % int(absf(p) * 100.0)


func set_knob(i: int, value: float) -> void:
	var info: Dictionary = knob_info()[i]
	if info.get("off", false):
		return
	if mode == "wall":
		sel_knob = i
		wall.set_knob(wall.sel, i, value)
		return
	_brush_knob(i)
	var v := clampf(value, 0.0, 1.0)
	var steps := int(info.get("steps", 0))
	if steps > 1:
		v = roundf(v * (steps - 1)) / (steps - 1)
	sel_knob = i
	var pg := page_name()
	if mode == "fam" and page < Fam.pages(fam(), part).size():
		_set_fam_knob(info, v)
		knob_moved.emit(i, v)
		changed.emit("knobs")
		return
	if mode == "fam" and pg == "EFFECT":
		_set_fam_effect(i, v)
		knob_moved.emit(i, v)
		changed.emit("knobs")
		return
	if mode in ["seq", "drum", "song"] and pg in ["STEP", "FEEL", "TRACK", "SECTION"]:
		_set_step_knob(pg, i, v)
		knob_moved.emit(i, v)
		changed.emit("knobs")
		return
	if mode == "fx" and page == 0:
		var n := Rack.choices(sel_fx, i) if sel_fx < Rack.NAMES.size() else Rack.choices2(sel_fx - Rack.NAMES.size(), i)
		_fx_values()[i] = int((roundf(v * (n - 1)) + 0.5) * 128.0 / n) if n > 0 else int(roundf(v * 127.0))
		apply_rack()
		knob_moved.emit(i, v)
		changed.emit("knobs")
		return
	match pg:
		"MAKER":
			_set_maker_knob(i, v)
		"PART":
			_set_part_knob(i, v)
		"PUMP":
			match i:
				0: song["pump"]["amount"] = v
				1: song["pump"]["time"] = 0.25 + 0.75 * v
				2: song["pump"]["source"] = int(roundf(v))
				3: song["parts"][Chain.PARTS[sel_part]]["pump"] = int(roundf(v))
			apply_parts()
		"CABLE":
			var c: Array = fam()["cables"]["c"][sel_jack]
			match i:
				0:
					sel_jack = int(roundf(v * 7.0))
				1:
					set_cable(sel_jack, int(roundf(v * 7.0)), int(c[1]) if int(c[1]) != 64 else 100)
				2:
					set_cable(sel_jack, int(c[0]), int(roundf(v * 127.0)))
			changed.emit("fam")
		"SOUND", "MORE":
			var idx := i + (4 if pg == "MORE" else 0)
			if steps > 1:
				# keep stepped knobs in the middle of their step
				v = (roundf(v * (steps - 1)) + 0.5) / steps
			slot()["k"][idx] = v
			_push_sound()
		"ENVELOPE":
			slot()["env"][i] = v
			_push_sound()
		"MOTION":
			slot()["mot"][i] = v
			_push_sound()
		"CABLES":
			if i == 2:
				slot()["mot"][0] = v
			elif i == 3:
				var far := v * 2.0 - 1.0
				slot()["cables"][sel_socket][1] = 0.0 if absf(far) < 0.02 else far
			_push_sound()
		"EFFECT", "EFFECT 2":
			if steps > 1:
				v = (roundf(v * (steps - 1)) + 0.5) / steps
			slot()["fxp2" if pg == "EFFECT 2" else "fxp"][i] = v
			_push_sound()
		"ARP":
			var a: Array = slot()["arp"]
			match i:
				0: a[0] = int(roundf(v * 6.0))
				1:
					if int(a[0]) == 0:
						if engine_id() != "acid":           # that one always plays one note at a time
							slot()["mono"] = int(roundf(v * 2.0))
					else:
						a[1] = int(roundf(v * 5.0))
				2: a[2] = 1 + int(roundf(v * 3.0))
				3: a[3] = maxf(v, 0.05)
			_push_sound()
		"DRUM":
			song["kit"][sel_drum][1 + i] = v
			apply_drum(sel_drum)
		"GROOVE":
			if i == 0:
				song["swing"] = v * 0.66
				engine.swing = v * 0.66
			elif i == 1:
				set_tempo(40.0 + roundf(v * 200.0))
			elif i == 2:
				fam_lanes()["len"] = 1 + int(roundf(v * 15.0))
				_fam_changed()
			elif i == 3:
				fam()["octave"] = int(roundf(v * 5.0))
				_fam_changed()
		"TRACK":
			var t := int(song["track"])
			if i == 0:
				song["levels"][t] = v
			elif i == 1:
				song["pans"][t] = _snap_pan(v)
			apply_mix()
		"LOOP":
			if i == 0:
				song["loop_start"] = int(roundf(v * 31.0))
			elif i == 1:
				song["loop_bars"] = 1 + int(roundf(v * 15.0))
			_apply_loop()
			changed.emit("tape")
		"LEVELS":
			song["levels"][i] = v
			apply_mix()
		"PAN":
			song["pans"][i] = _snap_pan(v)
			apply_mix()
		"MASTER":
			match i:
				0:
					song["master"] = v
				1:
					song["space"] = v
				2:
					song["room"] = v
				3:
					set_tempo(40.0 + roundf(v * 200.0))
			apply_mix()
	knob_moved.emit(i, v)
	changed.emit("knobs")


static func _snap_pan(v: float) -> float:
	var p := v * 2.0 - 1.0
	return 0.0 if absf(p) < 0.06 else p


func _push_sound() -> void:
	apply_patch()


# ============================================================ sound choices

## Another sound can have other pages (MORE is only there for eight knobs). Stay on the
## page that was open, or go to the first one if it is not there any more. In the patch bay,
## choose a socket that has a cable.
func _stay_on(open: String) -> void:
	var at := pages().find(open)
	var moved: bool = open != page_name() or at < 0
	page = maxi(at, 0)
	var c: Dictionary = slot()["cables"]
	if not c.has(sel_socket) and not c.is_empty():
		sel_socket = String(c.keys()[0])
	elif not Plugs.sockets(engine_info()["knobs"]).has(sel_socket):
		sel_socket = "level"
	if moved:
		changed.emit("page")

## Choose one of the project's eight sounds. The note track being worked on
## plays it from now on.
func set_slot(i: int) -> void:
	var open := page_name()
	i = clampi(i, 0, Cfg.SLOTS - 1)
	song["slot"] = i
	song["tracks"][int(song["lane"])] = i
	_stay_on(open)
	apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


## Choose the note track to work on, A (0) to D (3). The keys play its sound.
func set_note_track(t: int) -> void:
	var open := page_name()
	t = clampi(t, 0, Patterns.LANES - 1)
	song["lane"] = t
	song["slot"] = int(song["tracks"][t])
	sel_part = 1 + t
	sel_step = -1
	_step_open = false
	_stay_on(open)
	apply_patch()
	changed.emit("slot")
	changed.emit("steps")
	changed.emit("knobs")


func set_engine(id: String) -> void:
	var s := slot()
	if String(s["engine"]) == id:
		return
	var open := page_name()
	s["engine"] = id
	var k := Song.default_engine_knobs(id)
	while k.size() < 8:
		k.append(0.0)
	s["k"] = k
	s["cables"] = {}
	s["trim"] = 1.0
	s["name"] = String(Song.ENGINES[Song.engine_index(id)]["name"])
	_stay_on(open)
	_push_sample(int(song["slot"]))
	apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


# ---- patch cables, see core/patch_cables.gd

## Plug a source ("wobble") into a socket of the chosen sound ("k2"), or pull out
## what is there (""). Without an amount it pulls as strongly as is usual there.
func set_plug(socket: String, source: String, amount: float = 9.0) -> void:
	var c: Dictionary = slot()["cables"]
	if source == "":
		c.erase(socket)
	else:
		c[socket] = [source, clampf(amount, -1.0, 1.0) if amount < 2.0 else Plugs.usual(source, socket)]
	sel_socket = socket
	_push_sound()
	changed.emit("plugs")
	changed.emit("knobs")


## Play a note to show what has changed, unless there is something to hear already.
func hear_plugs() -> void:
	if not engine.playing and sounding_notes().is_empty() and not in_lesson_project():
		ping((int(song["octave"]) + 1) * 12 + int(song["key"]), 1.4, 0.8)


## What each source gives right now, from index 1 on: to the keys that are held, or else
## to the track of the pattern that plays this sound.
func plug_sources() -> PackedFloat32Array:
	if not engine.FULL:
		return PackedFloat32Array()
	return engine.plug_sources(1 + int(song["lane"]) if engine.playing and bool(song["seq_on"]) and sounding_notes().is_empty() else 0)


## Put a ready-made sound (see core/sounds.gd) into the chosen slot.
func load_sound(sound: Dictionary) -> void:
	var open := page_name()
	var i := int(song["slot"])
	song["slots"][i] = Song.repair_sound(sound.duplicate(true))
	samples.erase(i)
	_samples_dirty = true
	_stay_on(open)
	_push_sample(i)
	apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


## Put a sound slot back to its factory preset.
func reset_slot(i: int) -> void:
	var open := page_name()
	i = clampi(i, 0, Cfg.SLOTS - 1)
	song["slots"][i] = Song.repair_sound((Song.PRESETS[i] as Dictionary).duplicate(true))
	samples.erase(i)
	_samples_dirty = true
	_push_sample(i)
	_stay_on(open)
	for t in Patterns.LANES:
		if int(song["tracks"][t]) == i:
			apply_track(t)
	if i == int(song["slot"]):
		apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


func step_engine(dir: int) -> void:
	var many := Song.ENGINES.size() if engine.FULL else Song.NEW_ENGINES
	set_engine(String(Song.ENGINES[posmod(Song.engine_index(engine_id()) + dir, many)]["id"]))


## The sound's effect; `second` is the one behind it.
func set_fx(type: int, second: bool = false) -> void:
	var s := slot()
	var which := "fx2" if second else "fx"
	type = posmod(type, Fx.NAMES.size() if engine.FULL else Fx.PHASER)
	if int(s[which]) == type:
		return
	s[which] = type
	s["fxp2" if second else "fxp"] = (Fx.DEFAULTS[type] as Array).duplicate()
	apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


func set_octave(o: int) -> void:
	song["octave"] = clampi(o, 1, 7)
	release_all()
	changed.emit("scale")


func set_key(k: int) -> void:
	song["key"] = posmod(k, 12)
	Theory.use_key(k, String(song["scale"]))
	release_all()
	for i in Cfg.PATTERNS:
		apply_fam(i)
	wall.send_scale()
	changed.emit("scale")


func set_scale(scale_name: String) -> void:
	if Theory.SCALES.has(scale_name):
		var before := String(song["scale"])
		song["scale"] = scale_name
		Theory.use_key(int(song["key"]), scale_name)
		release_all()
		for i in Cfg.PATTERNS:
			if before != scale_name:
				Fam.change_scale(song["patterns"][i]["fam"], before, scale_name)
			apply_fam(i)
		wall.send_scale()
		changed.emit("scale")


func step_scale(dir: int) -> void:
	var i := Theory.SCALE_ORDER.find(String(song["scale"]))
	set_scale(Theory.SCALE_ORDER[posmod(i + dir, Theory.SCALE_ORDER.size())])


func set_lock(on: bool) -> void:
	song["lock"] = on
	release_all()
	changed.emit("scale")


## 0 = single notes, 1 = three-note chords, 2 = four-note chords.
func set_chord(c: int) -> void:
	song["chord"] = posmod(c, 3)
	release_all()
	changed.emit("scale")


func set_tempo(bpm: float) -> void:
	song["bpm"] = clampf(bpm, 40.0, 240.0)
	engine.set_tempo(float(song["bpm"]))
	changed.emit("transport")
	changed.emit("knobs")


# ===================================================================== FAM

## The lanes of the part being edited: rows of 16 numbers.
func fam_lanes() -> Dictionary:
	return fam()["v" if part == "voice" else "k"]


func fam_lane_names() -> PackedStringArray:
	return Fam.VOICE_LANES if part == "voice" else Fam.KICK_LANES


## Steps changed: tell the engine and the screen.
func _fam_changed(pattern: int = -1) -> void:
	apply_fam(pattern)
	changed.emit("fam")


func set_part(p: String) -> void:
	if p == part or not Fam.PARTS.has(p):
		return
	release_all()
	part = p
	held_steps.clear()
	if not fam_lane_names().has(lane):
		lane = fam_lane_names()[0]
	page = 0
	changed.emit("fam")
	changed.emit("page")
	changed.emit("knobs")


func set_lane(l: String) -> void:
	if fam_lane_names().has(l):
		lane = l
		surface = "steps"
		held_steps.clear()
		changed.emit("fam")
		changed.emit("layout")


func set_surface(which: String) -> void:
	release_all()
	surface = which
	held_steps.clear()
	changed.emit("fam")
	changed.emit("layout")


## How many different values a lane has (0 means smooth).
func lane_levels(l: String) -> int:
	match l:
		"note": return Fam.top_degree(String(song["scale"])) + 1
		"pitch": return 25
		"length": return GATES.size()
		"repeat": return 4
		"chance": return Fam.CHANCES.size()
		"slide": return 3
	return 0


const GATES: Array[float] = [0.1, 0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0, 0.0]


## A lane's value at a step as 0..1, for drawing.
func lane_value(l: String, step: int) -> float:
	var f := fam_lanes()
	match l:
		"note": return float(f["deg"][step]) / Fam.top_degree(String(song["scale"]))
		"pitch": return (int(f["st"][step]) + 12) / 24.0
		"loud": return float(f["vel"][step])
		"length":
			var g := float(f["gate"][step])
			var best := GATES.size() - 1
			if g > 0.0:
				for i in GATES.size() - 1:
					if absf(GATES[i] - g) < absf(GATES[best] - g) or best == GATES.size() - 1:
						best = i
			return best / float(GATES.size() - 1)
		"repeat": return int(f["rat"][step]) / 3.0
		"chance": return int(f["cond"][step]) / float(Fam.CHANCES.size() - 1)
		"slide": return int(f["slide"][step]) / 2.0
	return 0.0


## The same value in words.
func lane_text(l: String, step: int) -> String:
	var f := fam_lanes()
	match l:
		"note": return Theory.note_name(Fam.degree_to_note(fam(), int(f["deg"][step]), int(song["key"]), String(song["scale"])))
		"pitch": return "%+d" % int(f["st"][step]) if int(f["st"][step]) != 0 else "0"
		"loud": return str(int(round(float(f["vel"][step]) * 100.0)))
		"length": return Fam.gate_text(float(f["gate"][step]))
		"repeat": return "x%d" % (int(f["rat"][step]) + 1)
		"chance": return Fam.CHANCES[int(f["cond"][step])]
		"slide": return ["hit", "slide", "reverse"][int(f["slide"][step])]
	return ""


## Draw a value into a lane. Notes also switch the step on.
func set_lane_value(l: String, step: int, v: float) -> void:
	var f := fam_lanes()
	v = clampf(v, 0.0, 1.0)
	match l:
		"note":
			f["deg"][step] = int(roundf(v * Fam.top_degree(String(song["scale"]))))
			f["on"][step] = maxi(int(f["on"][step]), 1)
		"pitch":
			f["st"][step] = int(roundf(v * 24.0)) - 12
			f["on"][step] = maxi(int(f["on"][step]), 1)
		"loud": f["vel"][step] = maxf(v, 0.05)
		"length": f["gate"][step] = GATES[int(roundf(v * (GATES.size() - 1)))]
		"repeat": f["rat"][step] = int(roundf(v * 3.0))
		"chance": f["cond"][step] = int(roundf(v * (Fam.CHANCES.size() - 1)))
		"slide": f["slide"][step] = int(roundf(v * 2.0))
	_fam_changed()


## Tap a step: off -> on -> accent -> off.
func toggle_fam_step(step: int) -> void:
	var on: Array = fam_lanes()["on"]
	set_fam_step(step, (int(on[step]) + 1) % 3)


func set_fam_step(step: int, value: int, which: String = "") -> void:
	var f: Dictionary = fam_lanes() if which == "" else fam()["v" if which == "voice" else "k"]
	f["on"][step] = clampi(value, 0, 2)
	if value == 0:
		f["locks"][step] = {}
	fam()["makers"][part if which == "" else which][0] = 0
	_fam_changed()


## A finger (or a right click) holds a step: until it lets go, knobs and keys
## change that step only.
func hold_fam_step(step: int, down: bool) -> void:
	if down:
		if held_steps.is_empty():
			_locked_while_held = false
		held_steps[step] = true
	else:
		held_steps.erase(step)
	changed.emit("knobs")


## Did a knob or key change the held steps since they were picked up?
func held_step_used() -> bool:
	return _locked_while_held


func clear_locks(step: int) -> void:
	fam_lanes()["locks"][step] = {}
	_fam_changed()
	changed.emit("knobs")


func _press_fam(source: String, note: int, vel: float) -> PackedInt32Array:
	var n := clampi(note, 0, 127)
	var key := int(song["key"])
	var scale := String(song["scale"])
	if bool(song["lock"]):
		n = Theory.snap(n, key, scale)
	var ns := PackedInt32Array([n])
	_held[source] = ns
	if part == "kick":
		engine.fam_kick(vel, n - 60)
		kick_played.emit(vel)
	else:
		_held_fam[source] = true
		engine.fam_note_on(n, vel, n - Fam.degree_to_note(fam(), Theory.scale_intervals(scale).size(), key, scale))
		voice_played.emit(n)
	if not held_steps.is_empty():
		for st in held_steps:
			if part == "voice":
				fam_lanes()["deg"][st] = Fam.note_to_degree(fam(), n, key, scale)
			else:
				fam_lanes()["st"][st] = clampi(n - 60, -12, 12)
			fam_lanes()["on"][st] = maxi(int(fam_lanes()["on"][st]), 1)
		_locked_while_held = true
		_fam_changed()
	if part == "voice":
		note_played.emit(n, vel)
	return ns


## Let displays know when FAM's pattern plays something.
func _tell_fam_step() -> void:
	if not engine.FULL:
		return
	var f := fam()
	var i: int = engine.fam_step
	if bool(song["fam_on"]) and i >= 0 and int(f["v"]["on"][i]) > 0:
		voice_played.emit(Fam.degree_to_note(f, int(f["v"]["deg"][i]), int(song["key"]), String(song["scale"])))
	i = engine.kick_step
	if bool(song["kick_on"]) and i >= 0 and int(f["k"]["on"][i]) > 0:
		kick_played.emit(float(f["k"]["vel"][i]))


# ---- sounds

func _fam_knobs() -> Array:
	var out: Array = []
	var f := fam()
	var held := -1
	for st in held_steps:
		held = st
	for spec in Fam.pages(f, part)[page][1]:
		var id := int(spec[0])
		if id == -2:
			out.append(_blank())
			continue
		var kind := int(f["kick"]["kind"])
		if part == "kick" and (id == -1 or (id == 0 and kind != Fam.KIND_FAM)):
			var chooser := _knob("Kind", kind / 7.0, Fam.KINDS[kind], 8)
			chooser["id"] = -1
			out.append(chooser)
			continue
		var values: Array = f["voice"]["p"] if part == "voice" else f["kick"]["d" if kind == Fam.KIND_FAM else "k"]
		var v := float(values[id])
		var locked := false
		if held >= 0:
			var locks: Dictionary = fam_lanes()["locks"][held]
			if locks.has(str(id)):
				v = float(locks[str(id)])
				locked = true
		var r := Fam.knob_range(f, part, id)
		var info := _knob(Fam.knob_name(f, part, id, String(spec[1])), (v - r[0]) / float(r[1] - r[0]), Fam.knob_text(f, part, id, v), int(r[2]))
		info["id"] = id
		info["locked"] = locked
		info["holding"] = held >= 0
		if int(r[2]) > 1 and int(r[1]) == 127:
			info["value"] = clampi(int(v * int(r[2]) / 128.0), 0, int(r[2]) - 1) / float(int(r[2]) - 1)
		out.append(info)
	return out


func _set_fam_knob(info: Dictionary, v: float) -> void:
	var f := fam()
	var id := int(info["id"])
	if id == -1:
		f["kick"]["kind"] = int(roundf(v * 7.0))
		page = mini(page, pages().size() - 1)
		_even_out("kick")
		changed.emit("page")
		return
	var r := Fam.knob_range(f, part, id)
	var n := int(r[2])
	var raw := int(roundf(r[0] + v * (r[1] - r[0])))
	if n > 1 and int(r[1]) == 127:
		raw = int((roundf(v * (n - 1)) + 0.5) * 128.0 / n)
	if not held_steps.is_empty():
		for st in held_steps:
			var locks: Dictionary = fam_lanes()["locks"][st]
			if locks.size() < Fam.MAX_LOCKS or locks.has(str(id)):
				locks[str(id)] = raw
			fam_lanes()["on"][st] = maxi(int(fam_lanes()["on"][st]), 1)
		_locked_while_held = true
		_fam_changed()
		return
	var values: Array = f["voice"]["p"] if part == "voice" else f["kick"]["d" if int(f["kick"]["kind"]) == Fam.KIND_FAM else "k"]
	values[id] = raw
	_push_fam_sound()


func _push_fam_sound() -> void:
	engine.set_fam_sound(int(song["pattern"]), Fam.pack_sound(fam()))


func _fam_effect_knobs() -> Array:
	var f := fam()
	var type := int(f["fx"])
	var top := Fx.NAMES.size() - 1
	var out: Array = [_knob("Effect", type / float(top), Fx.NAMES[type], top + 1)]
	for i in 3:
		var k: int = [0, 1, 3][i]
		if type == Fx.OFF:
			out.append(_blank())
		else:
			var v := float(f["fxp"][k])
			out.append(_knob(Fx.KNOBS[type][k], v, Song.fx_text(type, k, v), Song.fx_steps(type, k)))
	return out


func _set_fam_effect(i: int, v: float) -> void:
	var f := fam()
	if i == 0:
		var type := int(roundf(v * (Fx.NAMES.size() - 1)))
		if type != int(f["fx"]):
			f["fx"] = type
			f["fxp"] = (Fx.DEFAULTS[type] as Array).duplicate()
	else:
		var k: int = [0, 1, 3][i - 1]
		var n := Song.fx_steps(int(f["fx"]), k)
		if n > 0:
			v = (roundf(v * (n - 1)) + 0.5) / n
		f["fxp"][k] = v
	_push_fam_sound()


## All ready-made sounds for a part, as names.
func fam_sound_names(which: String) -> PackedStringArray:
	var out: PackedStringArray = []
	if which == "voice":
		for x in FamSounds.VOICES:
			out.append(x["name"])
	else:
		for x in FamSounds.KICKS:
			out.append(x["name"])
		for x in FamSounds.DRUMS:
			out.append("FAM " + String(x["name"]) if not String(x["name"]).begins_with("FM") else String(x["name"]))
	return out


func fam_sound_name() -> String:
	return String(fam()[part]["name"])


func set_fam_sound(i: int) -> void:
	var names := fam_sound_names(part)
	i = posmod(i, names.size())
	var f := fam()
	if part == "voice":
		f["voice"] = {"name": names[i], "p": (FamSounds.VOICES[i]["p"] as Array).duplicate(), "trim": 1.0}
	elif i < FamSounds.KICKS.size():
		f["kick"]["k"] = (FamSounds.KICKS[i]["k"] as Array).duplicate()
		f["kick"]["kind"] = int(FamSounds.KICKS[i]["k"][0])
		f["kick"]["name"] = names[i]
	else:
		f["kick"]["d"] = (FamSounds.DRUMS[i - FamSounds.KICKS.size()]["d"] as Array).duplicate()
		f["kick"]["kind"] = Fam.KIND_FAM
		f["kick"]["name"] = names[i]
	page = mini(page, pages().size() - 1)
	_even_out(part)
	changed.emit("fam")
	changed.emit("page")
	changed.emit("knobs")


## How loud FAM's two parts should be, in decibels.
const LOUDNESS := {"voice": -19.0, "kick": -14.0}


## Sounds differ enormously in loudness, by thirty decibels and more. Listen
## to the new one and set its level so that neither part buries the other.
func _even_out(which: String) -> void:
	_push_fam_sound()
	var m: PackedFloat32Array = engine.loudness(int(song["pattern"]), which == "kick")
	var now := (linear_to_db(maxf(m[1], 0.00001)) + linear_to_db(maxf(m[2], 0.00001))) * 0.5
	var gain := db_to_linear(clampf((float(LOUDNESS[which]) - now) * 0.8, -12.0, 9.0))
	fam()[which]["trim"] = snappedf(minf(gain, (0.85 if which == "kick" else 0.7) / maxf(m[0], 0.01)), 0.001)
	_push_fam_sound()


func step_fam_sound(dir: int) -> void:
	var at := fam_sound_names(part).find(fam_sound_name())
	set_fam_sound(at + dir if at >= 0 else (0 if dir > 0 else -1))
	taste_fam(part)


var _tastes := 0

## A short taste of FAM's new sound. Not needed while the pattern plays it.
func taste_fam(which: String) -> void:
	if engine.playing:
		return
	if which == "kick":
		engine.fam_kick(0.9, 0.0)
		kick_played.emit(0.9)
		return
	var scale := String(song["scale"])
	var home := Fam.degree_to_note(fam(), Theory.scale_intervals(scale).size(), int(song["key"]), scale)
	_tastes += 1
	var mine := _tastes
	engine.fam_note_on(home, 0.85, 0.0)
	voice_played.emit(home)
	await get_tree().create_timer(0.35).timeout
	if mine == _tastes:
		engine.fam_note_off(home)


# ---- cables

## Plug `source` (see Fam.SOURCES, 0 unplugs) into a jack.
func set_cable(jack: int, source: int, amount: int = 100) -> void:
	sel_jack = clampi(jack, 0, 7)
	var c: Array = fam()["cables"]["c"][sel_jack]
	c[0] = clampi(source, 0, 7)
	c[1] = clampi(amount, 0, 127) if source > 0 else 64
	fam()["cables"]["name"] = "Mine"
	_push_fam_sound()
	changed.emit("fam")
	changed.emit("knobs")


# ---- dice and makers

var _fam_undo: Array = []
var dice := Dice.new()


func _remember_fam() -> void:
	_fam_undo.append([int(song["pattern"]), fam().duplicate(true)])
	if _fam_undo.size() > 20:
		_fam_undo.pop_front()


func can_undo_dice() -> bool:
	return not _fam_undo.is_empty()


## Take back the last roll of the dice.
func undo_dice() -> void:
	if _fam_undo.is_empty():
		toast.emit("Nothing to take back.")
		return
	var last: Array = _fam_undo.pop_back()
	song["patterns"][last[0]]["fam"] = last[1]
	page = mini(page, pages().size() - 1)
	_fam_changed(last[0])
	changed.emit("page")
	changed.emit("knobs")


## Roll the dice. What changes: "groove" everything, "spread", "answer" and
## "melody" the steps, "drums" a drummy voice, "voice", "kick" and "cables"
## only that sound.
func roll(what: String) -> void:
	_remember_fam()
	var f := fam()
	var scale := String(song["scale"])
	var to_step := func(semis: int) -> int: return Fam.semis_to_degree(semis, scale)
	match what:
		"groove":
			dice.groove(f["v"], f["k"], to_step)
			_new_voice(dice.voice())
			_new_kick()
		"spread":
			dice.spread(f["v"], f["k"], to_step)
		"answer":
			dice.answer(f["v"], f["k"], to_step)
		"melody":
			var size := Theory.scale_intervals(scale).size()
			dice.melody(f["v"], f["k"], size, size)
			_new_voice(dice.tune_voice())
			f["cables"]["c"] = (FamSounds.CABLES[0]["c"] as Array).duplicate(true)
		"drums":
			dice.groove(f["v"], f["k"], to_step)
			_new_voice(dice.drum_voice())
		"voice":
			_new_voice(dice.voice())
		"kick":
			_new_kick()
		"cables":
			f["cables"] = {"name": "Rolled", "c": dice.cables()}
	f["makers"]["voice"][0] = 0
	f["makers"]["kick"][0] = 0
	held_steps.clear()
	page = mini(page, pages().size() - 1)
	_fam_changed()
	changed.emit("page")
	changed.emit("knobs")
	dice_rolled.emit(what)
	if what in ["voice", "drums", "cables"]:
		taste_fam("voice")
	elif what == "kick":
		taste_fam("kick")
	elif not engine.playing:
		toast.emit("Press PLAY to hear it.")


func _new_voice(p: Array) -> void:
	fam()["voice"] = {"name": "Rolled", "p": p, "trim": 1.0}
	_even_out("voice")


func _new_kick() -> void:
	var k: Dictionary = fam()["kick"]
	k["name"] = "Rolled"
	if dice.one_in(5):
		k["d"] = dice.drum()
		k["kind"] = Fam.KIND_FAM
	else:
		k["k"] = dice.kick()
		k["kind"] = int(k["k"][0])
	# a kick that drones on would bury everything: shorten it until it ends
	var fam_drum: bool = k["kind"] == Fam.KIND_FAM
	var values: Array = k["d" if fam_drum else "k"]
	for i in 8:
		_push_fam_sound()
		var m: PackedFloat32Array = engine.loudness(int(song["pattern"]), true)
		if m[3] < m[1] * 0.2:
			break
		for id: int in ([3] if fam_drum else [2, 12, 17, 26, 30]):
			values[id] = int(float(values[id]) * 0.75)
	_even_out("kick")


## The maker (and its knobs) of whatever steps are being edited.
func maker() -> Array:
	return cur_pattern()["makers"][sel_drum] if mode == "drum" else fam()["makers"][part]


func _maker_length() -> int:
	return Cfg.STEPS if mode == "drum" else int(fam_lanes()["len"])


func _maker_knobs() -> Array:
	var m := maker()
	var which := int(m[0])
	var out: Array = [_knob("Maker", which / 9.0, Makers.NAMES[which], 10)]
	for i in 3:
		if which == Makers.HAND:
			out.append(_blank())
		else:
			out.append(_knob(Makers.KNOBS[which][i], int(m[1 + i]) / 127.0, Makers.text(which, i, int(m[1 + i]), _maker_length())))
	return out


func _set_maker_knob(i: int, v: float) -> void:
	var m := maker()
	if i == 0:
		var which := int(roundf(v * 9.0))
		if which == int(m[0]):
			return
		if mode == "fam" and int(m[0]) == 0:
			_remember_fam()
		m[0] = which
		for q in 3:
			m[1 + q] = Makers.DEFAULTS[which][q]
	else:
		m[i] = int(roundf(v * 127.0))
	if int(m[0]) == Makers.HAND:
		return
	var made := Makers.make(int(m[0]), [m[1], m[2], m[3]], _maker_length())
	if mode == "drum":
		var row: Array = cur_pattern()["drums"][sel_drum]
		for q in row.size():
			row[q] = int(made["on"][q % Cfg.STEPS])
		apply_pattern()
		changed.emit("steps")
	else:
		var f := fam_lanes()
		for q in _maker_length():
			f["on"][q] = int(made["on"][q])
			f["rat"][q] = int(made["rat"][q])
		_fam_changed()


# ================================================================== FX pads

## Effects are numbered: 0-11 the first dozen pads, 12-16 the finishing effects, 17-28 the second dozen.
func fx_name(i: int) -> String:
	return Rack.NAMES[i] if i < Rack.NAMES.size() else Rack.NAMES2[i - Rack.NAMES.size()]


func fx_about(i: int) -> String:
	return Rack.ABOUT[i] if i < Rack.NAMES.size() else Rack.ABOUT2[i - Rack.NAMES.size()]


func _fx_values() -> Array:
	return song["rack"]["k"][sel_fx] if sel_fx < Rack.NAMES.size() else song["rack2"][sel_fx - Rack.NAMES.size()]


func _fx_knobs() -> Array:
	var out: Array = []
	var second := sel_fx - Rack.NAMES.size()
	for i in 4:
		var label: String = Rack.KNOBS[sel_fx][i] if second < 0 else Rack.KNOBS2[second][i]
		if label == "":
			out.append(_blank())
			continue
		var v := float(_fx_values()[i])
		var n := Rack.choices(sel_fx, i) if second < 0 else Rack.choices2(second, i)
		var shown := clampi(int(v * n / 128.0), 0, n - 1) / float(n - 1) if n > 0 else v / 127.0
		out.append(_knob(label, shown, Rack.text(sel_fx, i, v) if second < 0 else Rack.text2(second, i, v), n))
	return out


## A finger goes down on FX pad `i`, 0-11 (`source` is any unique name for it).
func fx_pad(source: String, i: int) -> void:
	i = clampi(i, 0, Rack.LIVE - 1)
	sel_fx = i if fx_bank == 0 else Rack.NAMES.size() + i
	var bit := i + fx_bank * Rack.LIVE
	if fx_latch:
		_fx_latched ^= 1 << bit
	else:
		_fx_held[source] = bit
	_push_fx()
	changed.emit("page")
	changed.emit("knobs")


## Show the first or the second dozen pads.
func set_fx_bank(b: int) -> void:
	fx_bank = posmod(b, 2) if engine.FULL else 0
	changed.emit("fx")


func fx_release(source: String) -> void:
	if _fx_held.has(source):
		_fx_held.erase(source)
		_push_fx()


func _push_fx() -> void:
	engine.fx_hold(held_fx_bits())
	changed.emit("fx")


## The FX pads held or latched right now, as bits.
func held_fx_bits() -> int:
	var bits := _fx_latched
	for source in _fx_held:
		bits |= 1 << int(_fx_held[source])
	return bits


func set_fx_latch(on: bool) -> void:
	fx_latch = on
	if not on:
		_fx_latched = 0
	_push_fx()


func select_fx(i: int) -> void:
	sel_fx = clampi(i, 0, Rack.NAMES.size() + Rack.NAMES2.size() - 1)
	page = 0
	changed.emit("page")
	changed.emit("knobs")
	changed.emit("fx")


func toggle_finisher(i: int) -> void:
	var on: Array = song["rack"]["on"]
	on[i] = 0 if int(on[i]) != 0 else 1
	apply_rack()
	select_fx(Rack.LIVE + i)


# ================================================================ patterns

func set_pattern(i: int) -> void:
	i = clampi(i, 0, Cfg.PATTERNS - 1)
	song["pattern"] = i
	held_steps.clear()
	_in_range()
	if engine.playing and not engine.song_on:
		engine.queued_pattern = i
	else:
		engine.queued_pattern = -1              # one that was still waiting for its turn
		engine.pattern = i
	changed.emit("pattern")
	changed.emit("steps")


## After a change of pattern: the bar and the step shown must exist.
func _in_range() -> void:
	var bars := Patterns.bars(cur_pattern())
	bar = clampi(bar, 0, bars - 1)
	if sel_step >= bars * Cfg.STEPS:
		sel_step = -1
		_step_open = false


func set_bar(b: int) -> void:
	bar = posmod(b, Patterns.bars(cur_pattern()))
	changed.emit("steps")


## Make the pattern 1, 2 or 4 bars long. What is there repeats in the new bars.
func set_pattern_bars(n: int) -> void:
	remember_pattern()
	Patterns.set_bars(cur_pattern(), n)
	_in_range()
	# a loop shorter than the pattern would never reach its end
	if not engine.song_on and int(song["loop_bars"]) < Patterns.bars(cur_pattern()):
		song["loop_bars"] = Patterns.bars(cur_pattern())
		_apply_loop()
	_pattern_changed()


## Something in the current pattern changed: tell the engine and the screens.
func _pattern_changed() -> void:
	apply_pattern()
	changed.emit("steps")
	changed.emit("knobs")


# ---- taking things back

var _pat_undo: Array = []
var _pat_redo: Array = []
var _remembered := 0

## Keep a copy of the current pattern so that undo can bring it back. Quick
## changes one after the other count as one.
func remember_pattern(quick: bool = false) -> void:
	var now := Time.get_ticks_msec()
	if quick and now - _remembered < 1200 and not _pat_undo.is_empty() and _pat_undo.back()[0] == int(song["pattern"]):
		_remembered = now
		return
	_remembered = now
	_pat_undo.append([int(song["pattern"]), cur_pattern().duplicate(true)])
	_pat_redo.clear()
	if _pat_undo.size() > 40:
		_pat_undo.pop_front()


func can_undo_pattern() -> bool:
	return not _pat_undo.is_empty()


func undo_pattern() -> void:
	if _pat_undo.is_empty():
		toast.emit("Nothing to take back.")
		return
	_swap_pattern(_pat_undo, _pat_redo)


func redo_pattern() -> void:
	if not _pat_redo.is_empty():
		_swap_pattern(_pat_redo, _pat_undo)


func _swap_pattern(from: Array, to: Array) -> void:
	var last: Array = from.pop_back()
	to.append([last[0], (song["patterns"][last[0]] as Dictionary).duplicate(true)])
	song["patterns"][last[0]] = last[1]
	_remembered = 0
	held_steps.clear()
	apply_pattern(last[0])
	apply_fam(last[0])
	if int(song["pattern"]) != int(last[0]):
		set_pattern(int(last[0]))
	_in_range()
	changed.emit("steps")
	changed.emit("fam")
	changed.emit("knobs")


# ---- whole patterns

var _pat_copy: Dictionary = {}

func copy_pattern() -> void:
	_pat_copy = cur_pattern().duplicate(true)
	toast.emit("Pattern %d copied." % (int(song["pattern"]) + 1))


func can_paste_pattern() -> bool:
	return not _pat_copy.is_empty()


func paste_pattern() -> void:
	if _pat_copy.is_empty():
		toast.emit("Copy a pattern first.")
		return
	remember_pattern()
	song["patterns"][int(song["pattern"])] = _pat_copy.duplicate(true)
	_in_range()
	apply_fam()
	changed.emit("fam")
	_pattern_changed()


## A small surprise: the same beat with a few changes. Accents move, a hit
## doubles, a quiet one appears. The notes stay as they are.
func vary_pattern() -> void:
	remember_pattern()
	var pat := cur_pattern()
	var rows: Array = pat["drums"]
	var before := JSON.stringify(rows)
	for go in 8:                        # the dice can say "nothing": then roll again
		_vary_drums(pat, rows)
		if JSON.stringify(rows) != before:
			break
	_pattern_changed()


func _vary_drums(pat: Dictionary, rows: Array) -> void:
	var n := Patterns.steps(pat)
	for d in Cfg.DRUMS:
		var row: Array = rows[d]
		var used: Array = []
		for s in n:
			if int(row[s]) > 0:
				used.append(s)
		if used.is_empty():
			continue
		for q in maxi(1, used.size() / 4):
			var s: int = used[randi() % used.size()]
			match randi() % 4:
				0:
					if d in [Drums.HAT, Drums.SNARE, Drums.TICK]:
						Patterns.set_extra(pat, d, s, 0, randi() % 3)
				1:
					var to := posmod(s + (1 if randf() < 0.5 else -1), n)
					if int(row[to]) == 0 and d != Drums.KICK:
						row[to] = 1
						Patterns.set_extra(pat, d, to, 2, 0.35)
				2:
					if s % 4 != 0:
						row[s] = 0
				3:
					row[s] = 3 - int(row[s])


func select_drum(d: int) -> void:
	sel_drum = clampi(d, 0, Cfg.DRUMS - 1)
	sel_hit = -1
	changed.emit("select")
	changed.emit("knobs")


## Tap a drum step: off -> hit -> accent -> off. Steps count from the start of the pattern.
func toggle_drum_step(step: int, d: int = -1) -> void:
	if d < 0:
		d = sel_drum
	set_drum_step(d, step, (int(cur_pattern()["drums"][d][step]) + 1) % 3)


func set_drum_step(d: int, step: int, value: int) -> void:
	remember_pattern(true)
	var pat := cur_pattern()
	pat["drums"][d][step] = clampi(value, 0, 2)
	pat["makers"][d][0] = 0
	if value == 0:
		pat["dx"].erase("%d,%d" % [d, step])
	if d == sel_drum:
		sel_hit = step
	apply_pattern()
	changed.emit("steps")
	if mode == "drum" and page_name() == "STEP":
		changed.emit("knobs")


func select_step(step: int) -> void:
	sel_step = -1 if step == sel_step else step
	_step_open = false
	changed.emit("select")
	changed.emit("knobs")
	if sel_step >= 0 and not engine.playing:
		var st = Patterns.note_at(cur_pattern(), int(song["lane"]), sel_step)
		if st != null:
			for n in st["n"]:
				ping(int(n), 0.25, float(st.get("vel", 0.8)))


func _write_step(ns: PackedInt32Array, fresh: bool, vel: float) -> void:
	remember_pattern(true)
	var notes := cur_notes(true)
	var st = notes[sel_step]
	if st == null or fresh or not _step_open:
		var was: Dictionary = st if st != null else {"len": 1}
		st = was.duplicate(true)
		st["n"] = []
		st["vel"] = vel
		notes[sel_step] = st
	for n in ns:
		if not (st["n"] as Array).has(n):
			(st["n"] as Array).append(n)
	_step_open = true
	_pattern_changed()


## Write notes into a step of the current track ([] clears it).
func set_step(step: int, notes: Array, length: float = 1, vel: float = 0.8) -> void:
	remember_pattern(true)
	cur_notes(true)[step] = null if notes.is_empty() else {"n": notes.duplicate(), "len": length, "vel": vel}
	apply_pattern()
	changed.emit("steps")


func clear_step(step: int) -> void:
	if step < 0 or cur_notes().is_empty():
		return
	remember_pattern(true)
	cur_notes()[step] = null
	_pattern_changed()


## Put a note into a step or take it out again, leaving the other notes there.
func toggle_note(step: int, note: int, length: float = 1.0) -> bool:
	remember_pattern(true)
	var notes := cur_notes(true)
	var st = notes[step]
	var added := true
	if st == null:
		notes[step] = {"n": [note], "len": length, "vel": 0.8}
	elif (st["n"] as Array).has(note):
		added = false
		(st["n"] as Array).erase(note)
		if (st["n"] as Array).is_empty():
			notes[step] = null
	else:
		(st["n"] as Array).append(note)
	_pattern_changed()
	return added


func set_note_length(step: int, length: float) -> void:
	var st = Patterns.note_at(cur_pattern(), int(song["lane"]), step)
	if st != null and float(st["len"]) != length:
		st["len"] = length
		_pattern_changed()


## "accent" or "slide" of a step, on or off.
func toggle_mark(step: int, what: String) -> void:
	var st = Patterns.note_at(cur_pattern(), int(song["lane"]), step)
	if st == null:
		toast.emit("There is no note in this step yet.")
		return
	remember_pattern(true)
	if int(st.get(what, 0)) != 0:
		st.erase(what)
	else:
		st[what] = 1
	_pattern_changed()


func clear_pattern(what: String = "all") -> void:
	remember_pattern()
	var pat := cur_pattern()
	var e := Patterns.empty(Patterns.bars(pat))
	if what == "all" or what == "drums":
		pat["drums"] = e["drums"]
		pat["dx"] = {}
		pat["makers"] = e["makers"]
	if what == "all":
		pat["notes"] = e["notes"]
		pat["more"] = e["more"]
		pat["lens"] = e["lens"]
		pat["moves"] = e["moves"]
	elif what == "moves":                            # only what the knobs of this track do
		Moves.lane(pat, int(song["lane"])).clear()
		toast.emit("No knob of track %s moves any more. UNDO brings it back." % Patterns.TRACK_NAMES[int(song["lane"])])
	elif what == "notes":
		Moves.lane(pat, int(song["lane"])).clear()
		if int(song["lane"]) == 0:
			pat["notes"] = e["notes"]
		else:
			pat["more"][int(song["lane"]) - 1] = []
	if what == "all" or what == "fam":
		_remember_fam()
		pat["fam"]["v"] = e["fam"]["v"]
		pat["fam"]["k"] = e["fam"]["k"]
		pat["fam"]["makers"] = e["fam"]["makers"]
		held_steps.clear()
		apply_fam()
		changed.emit("fam")
	_pattern_changed()


func set_pattern_run(what: String, on: bool) -> void:
	song[what] = on
	_apply_runs()
	changed.emit("pattern")


# ---- the knobs of a step, a note track and a section

func _step_knobs(pg: String) -> Array:
	var out: Array = []
	var pat := cur_pattern()
	var lane_i := int(song["lane"])
	if pg == "SECTION":
		var chain: Array = song["chain"]
		if chain.is_empty():
			return [_blank(), _blank(), _blank(), _blank()]
		var s: Dictionary = chain[clampi(sel_section, 0, chain.size() - 1)]
		out.append(_knob("Pattern", int(s["pat"]) / float(Cfg.PATTERNS - 1), str(int(s["pat"]) + 1), Cfg.PATTERNS))
		var at := 0
		for i in Chain.LENGTHS.size():
			if absi(Chain.LENGTHS[i] - int(s["bars"])) < absi(Chain.LENGTHS[at] - int(s["bars"])):
				at = i
		out.append(_knob("Bars", at / float(Chain.LENGTHS.size() - 1), str(int(s["bars"])), Chain.LENGTHS.size()))
		out.append(_knob("Filter", int(s["sweep"]) / 2.0, Chain.SWEEPS[int(s["sweep"])], 3))
		out.append(_knob("Ending", int(s["end"]) / float(Chain.ENDINGS.size() - 1), Chain.ENDINGS[int(s["end"])][0], Chain.ENDINGS.size()))
		return out
	if pg == "TRACK":
		var part: Dictionary = song["parts"][Chain.PARTS[1 + lane_i]]
		var len_now := int(pat["lens"][lane_i])
		var all := Patterns.steps(pat)
		out.append(_knob("Sound", int(song["slot"]) / float(Cfg.SLOTS - 1), String(slot()["name"]), Cfg.SLOTS))
		out.append(_knob("Level", float(part["level"]), Song.pct(float(part["level"]))))
		out.append(_knob("Width", float(part["width"]), Song.pct(float(part["width"]))))
		out.append(_knob("Steps", ((len_now if len_now > 0 else all) - 1) / float(all - 1), str(len_now) if len_now > 0 else "all", all))
		return out
	if mode == "drum":
		var hit := int(pat["drums"][sel_drum][sel_hit]) if sel_hit >= 0 and sel_hit < Patterns.steps(pat) else 0
		if hit == 0:
			return [_blank(), _blank(), _blank(), _blank()]
		var x := Patterns.extras(pat, sel_drum, sel_hit)
		out.append(_knob("Loudness", float(x[2]) if float(x[2]) > 0.0 else 0.72, Song.pct(float(x[2])) if float(x[2]) > 0.0 else "usual"))
		out.append(_knob("Repeat", int(x[0]) / 3.0, "x%d" % (int(x[0]) + 1), 4))
		out.append(_knob("Chance", int(x[1]) / float(Patterns.CHANCES.size() - 1), Patterns.CHANCES[int(x[1])], Patterns.CHANCES.size()))
		out.append(_blank())
		return out
	var st = Patterns.note_at(pat, lane_i, sel_step)
	if st == null:
		return [_blank(), _blank(), _blank(), _blank()]
	if pg == "STEP":
		var ln := float(st["len"])
		out.append(_knob("Length", (ln - 1.0) / 15.0, "%d step%s" % [int(ln), "" if int(ln) == 1 else "s"], 16))
		out.append(_knob("Loudness", float(st["vel"]), Song.pct(float(st["vel"]))))
		if engine.FULL:
			out.append(_knob("Repeat", int(st.get("rat", 0)) / 3.0, "x%d" % (int(st.get("rat", 0)) + 1), 4))
			var c := int(st.get("cond", 0))
			out.append(_knob("Chance", c / float(Patterns.CHANCES.size() - 1), Patterns.CHANCES[c], Patterns.CHANCES.size()))
		else:
			out.append(_blank())
			out.append(_blank())
		return out
	# FEEL
	out.append(_knob("Accent", int(st.get("accent", 0)), "on" if int(st.get("accent", 0)) else "off", 2))
	out.append(_knob("Slide", int(st.get("slide", 0)), "into the next" if int(st.get("slide", 0)) else "off", 2))
	var cut := Song.cutoff_knob(engine_id())
	if cut >= 0:
		var locks: Dictionary = st.get("locks", {})
		var has := locks.has(str(cut))
		var v := float(locks[str(cut)]) if has else float(slot()["k"][cut])
		var k := _knob("Cutoff here", v, Song.sound_text(engine_id(), cut, v) if has else "as set")
		k["locked"] = has
		out.append(k)
	else:
		out.append(_blank())
	out.append(_blank())
	return out


func _set_step_knob(pg: String, i: int, v: float) -> void:
	var pat := cur_pattern()
	var lane_i := int(song["lane"])
	if pg == "SECTION":
		var s: Dictionary = song["chain"][sel_section]
		match i:
			0: s["pat"] = int(roundf(v * (Cfg.PATTERNS - 1)))
			1: s["bars"] = Chain.LENGTHS[int(roundf(v * (Chain.LENGTHS.size() - 1)))]
			2: s["sweep"] = int(roundf(v * 2.0))
			3: s["end"] = int(roundf(v * (Chain.ENDINGS.size() - 1)))
		_chain_changed()
		return
	if pg == "TRACK":
		match i:
			0: set_slot(int(roundf(v * (Cfg.SLOTS - 1))))
			1, 2:
				song["parts"][Chain.PARTS[1 + lane_i]]["level" if i == 1 else "width"] = v
				apply_parts()
				changed.emit("mix")
			3:
				var all := Patterns.steps(pat)
				var n := 1 + int(roundf(v * (all - 1)))
				pat["lens"][lane_i] = 0 if n >= all else n
				_pattern_changed()
		return
	remember_pattern(true)
	if mode == "drum":
		match i:
			0: Patterns.set_extra(pat, sel_drum, sel_hit, 2, maxf(v, 0.05))
			1: Patterns.set_extra(pat, sel_drum, sel_hit, 0, roundf(v * 3.0))
			2: Patterns.set_extra(pat, sel_drum, sel_hit, 1, roundf(v * (Patterns.CHANCES.size() - 1)))
		apply_pattern()
		changed.emit("steps")
		return
	var st: Dictionary = Patterns.note_at(pat, lane_i, sel_step)
	if pg == "STEP":
		match i:
			0: st["len"] = 1 + int(roundf(v * 15.0))
			1: st["vel"] = maxf(v, 0.05)
			2: st["rat"] = int(roundf(v * 3.0))
			3: st["cond"] = int(roundf(v * (Patterns.CHANCES.size() - 1)))
	else:
		match i:
			0: st["accent"] = int(roundf(v))
			1: st["slide"] = int(roundf(v))
			2:
				if not (st.get("locks") is Dictionary):
					st["locks"] = {}
				st["locks"][str(Song.cutoff_knob(engine_id()))] = v
	apply_pattern()
	changed.emit("steps")


## Every step of the current track plays the sound as it is set again.
func clear_note_locks() -> void:
	remember_pattern()
	for st in cur_notes():
		if st != null:
			(st as Dictionary).erase("locks")
	_pattern_changed()


# ---- knobs that move by themselves, see core/moves.gd

## For every knob of the track in view where the pattern has moved it, or -1.
## Empty while nothing moves.
var moving := PackedFloat32Array()
var _hands: Dictionary = {}          # [track, knob] -> what a finger is doing to it
var _at_knob: Dictionary = {}        # knob on the screen -> the one of these it took hold of

## The note track the knobs on the screen belong to, or -1.
func knob_track() -> int:
	if not engine.FULL:
		return -1
	match mode:
		"synth", "seq":
			return int(song["lane"])
		"mix":
			return sel_part - 1 if sel_part >= 1 and sel_part <= Patterns.LANES and page_name() == "PART" else -1
	return -1


## Which line of Moves.KEYS the knob i on the screen would be, or -1 if it
## cannot move by itself.
func knob_move(i: int) -> int:
	if knob_track() < 0:
		return -1
	if mode == "seq":
		return [-1, Moves.PART, Moves.PART + 2, -1][i] if page_name() == "TRACK" else -1
	if mode == "mix":
		return Moves.PART + i
	if page_name() == "CABLES":
		return 12 if i == 2 else -1              # Speed, as on MOTION
	var at: int = ["SOUND", "MORE", "ENVELOPE", "MOTION", "EFFECT", "EFFECT 2"].find(page_name())
	return at * 4 + i if at >= 0 else -1


## Where a knob of a track is set, 0 to 1, whatever the pattern does to it.
func knob_home(track: int, id: int) -> float:
	var s: Dictionary = song["slots"][int(song["tracks"][track])]
	var p: Dictionary = song["parts"][Chain.PARTS[1 + track]]
	match id - Moves.PART:
		0: return float(p["level"])
		1: return float(p["pan"]) * 0.5 + 0.5
		2: return float(p["width"])
		3: return float(p["send"]) * 0.5
	@warning_ignore("integer_division")
	var row: Array = s[["k", "k", "env", "mot", "fxp", "fxp2"][id / 4]]
	return float(row[id % 4 + (4 if id >= 4 and id < 8 else 0)])


func set_knob_home(track: int, id: int, v: float) -> void:
	var i := int(song["tracks"][track])
	var s: Dictionary = song["slots"][i]
	var p: Dictionary = song["parts"][Chain.PARTS[1 + track]]
	match id - Moves.PART:
		0: p["level"] = v
		1: p["pan"] = v * 2.0 - 1.0
		2: p["width"] = v
		3: p["send"] = v * 2.0
	if id >= Moves.PART:
		apply_parts()
		return
	@warning_ignore("integer_division")
	var row: Array = s[["k", "k", "env", "mot", "fxp", "fxp2"][id / 4]]
	row[id % 4 + (4 if id >= 4 and id < 8 else 0)] = v
	apply_patch()


## A finger takes hold of a knob. With CATCH on and music running, whatever it
## does from now on belongs to the pattern. Otherwise a movement that is there
## waits until the finger is gone.
func grab_move(track: int, id: int) -> void:
	if track < 0 or id < 0 or _hands.has([track, id]):
		return
	var catch_it: bool = catching and engine.playing and not engine.offline and bool(song["seq_on"])
	var pat := cur_pattern()
	var there := Moves.has(pat, track, id)
	if not catch_it and not (there and engine.playing):
		return
	var home := knob_home(track, id)
	if catch_it:
		remember_pattern()
		if Moves.points(pat, track, id, true).is_empty():
			toast.emit("Eight knobs of a track can move by themselves. This would be the ninth.")
			return
	var h := {"track": track, "id": id, "catch": catch_it, "pattern": int(song["pattern"]), "home": home, "until": -1, "at": -1.0}
	var seen: PackedFloat32Array = engine.moving(track)
	if seen[id] >= 0.0:                      # it starts from where it is seen
		set_knob_home(track, id, seen[id])
	h["v"] = knob_home(track, id)
	h["first"] = h["v"]
	if catch_it:
		h["at"] = _place_now(track)
	engine.grab_knob(track, id, true)
	_hands[[track, id]] = h
	changed.emit("knobs")


func release_move(track: int, id: int) -> void:
	var key := [track, id]
	if not _hands.has(key):
		return
	var h: Dictionary = _hands[key]
	if h["catch"]:
		_follow_hand(h)
	_hands.erase(key)
	# caught: the movement is the pattern's, and the sound stays as it was. Only
	# touched: nothing has happened. Turned: that is where the knob is from now on,
	# wherever nothing moves it.
	if h["catch"] or is_equal_approx(knob_home(track, id), h["first"]):
		set_knob_home(track, id, h["home"])
	engine.grab_knob(track, id, false)
	if h["catch"]:
		engine.set_pattern_moves(int(h["pattern"]), track, Moves.pack(song["patterns"][int(h["pattern"])], track))
		changed.emit("moves")
	changed.emit("knobs")


## Is a finger on this knob, while the pattern would move it or CATCH is on?
func hand_on(track: int, id: int) -> bool:
	return _hands.has([track, id])


## A moving knob is being turned the other way by hand (and nothing is caught).
func overruled() -> bool:
	for h: Dictionary in _hands.values():
		if not h["catch"] and absf(knob_home(h["track"], h["id"]) - float(h["first"])) > 0.1:
			return true
	return false


## A knob on the screen, by its number.
func grab_knob(i: int) -> void:
	var key := [knob_track(), knob_move(i)]
	if key[1] < 0 or bool(knob_info()[i].get("off", false)):
		return
	grab_move(key[0], key[1])
	if _hands.has(key):
		_at_knob[i] = key


func release_knob(i: int) -> void:
	if _at_knob.has(i):                      # the page may have changed since
		release_move(_at_knob[i][0], _at_knob[i][1])
		_at_knob.erase(i)


## A knob is turned without being held: by a wheel, a key, a MIDI or a home-made
## controller. It counts as let go a moment later.
func _brush_knob(i: int) -> void:
	if not catching and moving.is_empty():
		return
	var key := [knob_track(), knob_move(i)]
	if not _hands.has(key):
		grab_move(key[0], key[1])
		if _hands.has(key):
			_hands[key]["until"] = 0
	if _hands.has(key) and int(_hands[key]["until"]) >= 0:
		_hands[key]["until"] = Time.get_ticks_msec() + 400


## Where the engine is in this track's own round, in steps. What is heard now
## was made a moment ago, with the knob as it was then: so no delay is taken off.
func _place_now(track: int) -> float:
	var sps: float = engine.samples_per_step()
	var at := int(engine.steps_now()[1 + track])
	var began := floorf((engine.pos - 1) / sps) - at
	return fposmod(engine.pos / sps - began, track_steps(track))


func track_steps(track: int) -> int:
	var own := int(cur_pattern()["lens"][track])
	return own if own > 0 else Patterns.steps(cur_pattern())


func _follow_hand(h: Dictionary) -> void:
	if int(song["pattern"]) != int(h["pattern"]):
		return
	var n := track_steps(h["track"])
	var v := knob_home(h["track"], h["id"])
	var from := float(h["at"])
	var to := _place_now(h["track"])
	if to < from - 0.001:
		to += n
	if to - from < n * 0.5 or n < 4:         # anything else was a jump
		if to - from < 1.0 / Moves.RES and v == float(h["v"]):
			return
		Moves.write(Moves.points(cur_pattern(), h["track"], h["id"], true), from, to, h["v"], v, n)
	h["at"] = fposmod(to, n)
	h["v"] = v


func _follow_hands() -> void:
	if engine.FULL and engine.playing and knob_track() >= 0 and Moves.any(cur_pattern()):
		moving = engine.moving(knob_track())
	elif not moving.is_empty():
		moving = PackedFloat32Array()
		changed.emit("knobs")
	for key: Array in _hands.keys():
		var h: Dictionary = _hands[key]
		if not engine.playing or int(song["pattern"]) != int(h["pattern"]) or (int(h["until"]) >= 0 and Time.get_ticks_msec() > int(h["until"])):
			release_move(key[0], key[1])
		elif h["catch"]:
			_follow_hand(h)


## The movements of a track go to the engine.
func send_moves(track: int) -> void:
	if engine.FULL:
		engine.set_pattern_moves(int(song["pattern"]), track, Moves.pack(cur_pattern(), track))
	changed.emit("moves")


## Forget a movement of the track being worked on.
func erase_move(id: int) -> void:
	remember_pattern()
	Moves.erase(cur_pattern(), int(song["lane"]), id)
	send_moves(int(song["lane"]))
	changed.emit("knobs")


## Let a knob of the track being worked on have a movement: at first it stays
## where it is, all the way.
func add_move(id: int) -> bool:
	var track := int(song["lane"])
	if Moves.has(cur_pattern(), track, id):
		return true
	remember_pattern()
	var line := Moves.points(cur_pattern(), track, id, true)
	if line.is_empty():
		toast.emit("Eight knobs of a track can move by themselves. This would be the ninth.")
		return false
	line.fill(roundi(knob_home(track, id) * Moves.FULL_SCALE))
	send_moves(track)
	changed.emit("knobs")
	return true


## The knobs of the current track that could move: [[heading, [ids]], ...].
func movable() -> Array:
	var out: Array = []
	for g in [["The sound", 0, 8], ["Its loudness over time", 8, 12], ["Motion", 12, 16], ["Effect", 16, 20], ["Effect 2", 20, 24], ["In the mix", 24, 28]]:
		var ids: Array = []
		for id in range(g[1], g[2]):
			if move_name(int(song["lane"]), id) != "":
				ids.append(id)
		if not ids.is_empty():
			out.append([g[0], ids])
	return out


## The eight knobs of the sound in view as they stand right now: where the
## pattern moves one, that is what counts. For looking at, not for changing.
func knobs_now() -> Array:
	var k: Array = slot()["k"]
	if moving.is_empty() or mode != "synth":
		return k
	k = k.duplicate()
	for i in mini(8, k.size()):
		if moving[i] >= 0.0:
			k[i] = moving[i]
	return k


## The name of a knob of a track's sound: "Cutoff".
func move_name(track: int, id: int) -> String:
	if id >= Moves.PART:
		return ["Level", "Pan", "Width", "Space"][id - Moves.PART]
	var s: Dictionary = song["slots"][int(song["tracks"][track])]
	if id < 8:
		var names: Array = Song.ENGINES[Song.engine_index(String(s["engine"]))]["knobs"]
		return String(names[id]) if id < names.size() else ""
	if id < 12:
		return String(Song.ENV_KNOBS[id - 8])
	if id < 16:
		return String(Song.MOTION_KNOBS[id - 12])
	var type := int(s["fx" if id < 20 else "fx2"])
	return String(Fx.KNOBS[type][id % 4]) if type != Fx.OFF else ""


# ---- CATCH: playing into the pattern while it runs

var _catch_open: Dictionary = {}
var _catch_new: Dictionary = {}

func set_catch(on: bool) -> void:
	catching = on
	_catch_open.clear()
	_catch_new.clear()
	if on:
		remember_pattern()
		sel_step = -1
		if not in_lesson_project():
			var knobs: bool = mode != "drum"         # there they belong to the kit, not to the pattern
			if engine.playing:
				toast.emit("Catching: what you play goes into the pattern%s" % (", and so does every turn of a knob." if knobs else "."))
			else:
				toast.emit("Press PLAY, then play along%s: it goes into the pattern." % (", or turn a knob" if knobs else ""))
	changed.emit("select")
	changed.emit("transport")


## The engine makes sound in portions, so its clock moves in jumps. This is how
## far the ear has come since the last one, in samples.
func _since_jump() -> float:
	var p: int = engine.pos
	var now := Time.get_ticks_usec()
	if p != _clock_pos:
		if p > _clock_pos and p - _clock_pos <= 8192:      # anything else was a seek or the loop
			_clock_jump = p - _clock_pos
		_clock_pos = p
		_clock_at = now
	return minf((now - _clock_at) / 1000000.0 * Cfg.SR, _clock_jump)


## Where the ear is in the pattern, in ticks (twelve to a beat), or -1.
func pattern_tick() -> float:
	if not engine.playing or engine.offline:
		return -1.0
	var sps: float = engine.samples_per_step()
	var began := floorf((engine.pos - 1) / sps) - int(engine.pat_step)
	return fposmod((engine.pos + _since_jump() - int(engine.comp)) / sps - began, Patterns.steps(cur_pattern())) * Notation.STEP


## The step that was sounding when the finger came down, or -1.
func _step_now() -> int:
	if not engine.playing or engine.offline:
		return -1
	var sps: float = engine.samples_per_step()
	var pos: int = engine.pos
	var at: int = engine.pat_step
	if engine.pos != pos:                      # the engine took a step just now: look again
		pos = engine.pos
		at = engine.pat_step
	var heard := (pos + _since_jump() - int(engine.comp)) / sps         # where the ear is
	var began := floorf((pos - 1) / sps) - at           # where the pattern began
	return posmod(int(roundf(heard - began)), Patterns.steps(cur_pattern()))


func _catch_notes(source: String, ns: PackedInt32Array, fresh: bool, vel: float) -> void:
	var step := _step_now()
	if step < 0 or not mode in ["seq", "synth"]:
		return
	var notes := cur_notes(true)
	var st = notes[step]
	var now := Time.get_ticks_msec()
	if st == null or (fresh and now - int(_catch_new.get(step, 0)) > 400):
		st = {"n": [], "len": 1, "vel": vel}
		notes[step] = st
	elif int(slot()["mono"]) > 0:
		st["n"] = []                        # one note at a time: the newest is the one that counts
	_catch_new[step] = now
	for n in ns:
		if not (st["n"] as Array).has(n):
			(st["n"] as Array).append(n)
	_catch_open[source] = [step, now]
	_pattern_changed()


func _catch_end(source: String) -> void:
	if not _catch_open.has(source):
		return
	var from: Array = _catch_open[source]
	_catch_open.erase(source)
	var steps := (Time.get_ticks_msec() - int(from[1])) / 1000.0 * Cfg.SR / float(engine.samples_per_step())
	var st = Patterns.note_at(cur_pattern(), int(song["lane"]), int(from[0]))
	if st != null:
		st["len"] = clampi(int(roundf(steps)), 1, Patterns.steps(cur_pattern()))
		_pattern_changed()


func _catch_drum(d: int, vel: float) -> void:
	var step := _step_now()
	if step < 0:
		return
	cur_pattern()["drums"][d][step] = 2 if vel > 0.95 else 1
	apply_pattern()
	changed.emit("steps")


# ==================================================================== song

func select_section(i: int) -> void:
	var chain: Array = song["chain"]
	if chain.is_empty():
		return
	sel_section = clampi(i, 0, chain.size() - 1)
	if engine.song_on and bool(song.get("song_loop", false)):
		_apply_loop()
	elif not engine.playing:
		engine.seek(roundi(Chain.start_of(chain, sel_section) * Cfg.STEPS * engine.samples_per_step()))
	changed.emit("chain")
	changed.emit("knobs")


func cur_section() -> Dictionary:
	var chain: Array = song["chain"]
	return chain[clampi(sel_section, 0, chain.size() - 1)] if not chain.is_empty() else {}


func _chain_changed() -> void:
	apply_chain()
	if engine.song_on:
		_apply_loop()
	changed.emit("chain")
	changed.emit("knobs")


## A new section after the chosen one: a copy of it, or the next pattern.
func add_section(copy: bool = false) -> void:
	var chain: Array = song["chain"]
	if Chain.total(chain) >= Chain.MAX_BARS:
		toast.emit("The song is as long as it can get.")
		return
	var s: Dictionary
	if copy and not chain.is_empty():
		s = cur_section().duplicate(true)
	else:
		var pat := int(song["pattern"]) if chain.is_empty() else int(cur_section()["pat"])
		s = Chain.section(pat, 4, Chain.NAMES[mini(chain.size(), Chain.NAMES.size() - 1)])
	sel_section = clampi(sel_section + 1, 0, chain.size())
	chain.insert(sel_section, s)
	_chain_changed()


func remove_section() -> void:
	var chain: Array = song["chain"]
	if chain.size() <= 1:
		toast.emit("A song needs at least one section.")
		return
	chain.remove_at(sel_section)
	sel_section = clampi(sel_section, 0, chain.size() - 1)
	_chain_changed()


func move_section(by: int) -> void:
	var chain: Array = song["chain"]
	var to := clampi(sel_section + by, 0, chain.size() - 1)
	if to == sel_section:
		return
	var s: Dictionary = chain[sel_section]
	chain.remove_at(sel_section)
	chain.insert(to, s)
	sel_section = to
	_chain_changed()


## Let a part of the chosen section rest, or play again.
func toggle_section_part(part: String) -> void:
	var off: Array = cur_section().get("off", [])
	if off.has(part):
		off.erase(part)
	else:
		off.append(part)
	_chain_changed()


func rename_section(text: String) -> void:
	cur_section()["name"] = text.strip_edges().left(16)
	changed.emit("chain")


## Repeat the chosen section over and over (true) or play the song through.
func set_song_loop(on: bool) -> void:
	song["song_loop"] = on
	_apply_loop()
	changed.emit("transport")


## From here on PLAY means the song (true) or the pattern (false).
func _song_run(on: bool) -> void:
	on = on and engine.FULL and not (song["chain"] as Array).is_empty()
	if bool(engine.song_on) == on:
		return
	engine.song_on = on
	_apply_loop()
	if not on:
		engine.pattern = int(song["pattern"])


## How long the song is, in samples.
func song_samples() -> int:
	return int(Chain.total(song["chain"]) * Cfg.STEPS * engine.samples_per_step())


# =================================================================== parts

## Choose a fader: a part (0 to 8, see Chain.PARTS).
func select_part(i: int) -> void:
	sel_part = clampi(i, 0, Chain.PARTS.size() - 1)
	changed.emit("mix")
	changed.emit("knobs")


func set_part_level(i: int, v: float) -> void:
	song["parts"][Chain.PARTS[i]]["level"] = clampf(v, 0.0, 1.0)
	engine.set_part(i, 0, clampf(v, 0.0, 1.0))
	changed.emit("mix")


func toggle_part_mute(i: int) -> void:
	var p: Dictionary = song["parts"][Chain.PARTS[i]]
	p["mute"] = 0 if int(p["mute"]) != 0 else 1
	engine.set_part(i, 5, float(p["mute"]))
	changed.emit("mix")


func _part_knobs() -> Array:
	var p: Dictionary = song["parts"][Chain.PARTS[sel_part]]
	var name := Chain.PART_NAMES[sel_part]
	var lv := float(p["level"])
	return [
		_knob(name + " level", lv, Song.pct(lv)),
		_knob("Pan", float(p["pan"]) * 0.5 + 0.5, _pan_text(float(p["pan"]))),
		_knob("Width", float(p["width"]), Song.pct(float(p["width"]))),
		_knob("Space", float(p["send"]) * 0.5, Song.pct(float(p["send"]))),
	]


func _set_part_knob(i: int, v: float) -> void:
	var p: Dictionary = song["parts"][Chain.PARTS[sel_part]]
	match i:
		0: p["level"] = v
		1: p["pan"] = _snap_pan(v)
		2: p["width"] = v
		3: p["send"] = v * 2.0
	apply_parts()
	changed.emit("mix")


# ==================================================================== kits

func set_kit(kit: Array, kit_name: String) -> void:
	song["kit"] = kit.duplicate(true)
	song["kit_name"] = kit_name
	for d in Cfg.DRUMS:
		apply_drum(d)
	changed.emit("kit")
	changed.emit("select")
	changed.emit("knobs")


## Put another kind of drum on a pad. It starts with its knobs in the middle.
func set_drum_kind(d: int, kind: int) -> void:
	var was: Array = song["kit"][d]
	song["kit"][d] = [clampi(kind, 0, Sounds.KINDS.size() - 1), 0.5, 0.5, 0.5, float(was[4])]
	song["kit_name"] = "Mine"
	apply_drum(d)
	changed.emit("kit")
	changed.emit("select")
	changed.emit("knobs")


func drum_name(d: int) -> String:
	return Sounds.KINDS[int(song["kit"][d][0])] if engine.FULL else Drums.NAMES[d]


# =============================================================== transport

func toggle_play() -> void:
	if engine.playing or engine.count_in_left > 0:
		engine.stop_transport()
		if mode != "song":
			_song_run(false)
	else:
		_song_run(mode == "song")
		engine.play()
	changed.emit("transport")


## Stop the music. A wall may sound without anybody playing it: when nothing else runs,
## STOP means the wall, unless it is a lesson that says so.
func stop(only_music: bool = false) -> void:
	if engine.FULL and not only_music and not engine.playing and engine.count_in_left <= 0 and wall.is_on() and wall.sounds():
		wall.power(false)
		toast.emit("The wall is off. POWER in WALL turns it on again.")
	engine.stop_transport()
	_song_run(mode == "song")
	changed.emit("transport")


## Show the map of a song, or put it away ({}).
func show_map(m: Dictionary) -> void:
	song_map = m
	changed.emit("map")


## Put a sheet of music up, or away ({}).
func show_score(s: Dictionary) -> void:
	score = s
	changed.emit("score")


## Where the ear is on the sheet, in ticks (see core/music/notation.gd); -1 when
## nothing runs. The sheet goes round with the loop.
func score_tick(ahead: bool = false) -> float:
	if not engine.playing or engine.offline:
		return -1.0
	var heard: float = (engine.pos + _since_jump() - (0 if ahead else int(engine.comp))) / float(engine.samples_per_step())
	return fposmod(heard * Notation.STEP, maxf(score_length(), 1.0))


## Whole bars, in ticks.
func score_length() -> float:
	var bar := int(score.get("beats", 4)) * Notation.QUARTER
	return ceilf(Notation.length(score.get("events", [])) / float(bar)) * bar


## Where the music is on the map, in bars from its start.
func map_bar() -> float:
	if song_map.is_empty() or song_map["kind"] == "chart":
		return -1.0
	var bar := Songs.bar_samples(song_map)
	return (engine.pos - float(song_map.get("lead_in", 0.0)) * Cfg.SR) / bar


## Move the music to a bar of the map.
func map_go(bar: float) -> void:
	engine.seek(roundi(bar * Songs.bar_samples(song_map) + float(song_map.get("lead_in", 0.0)) * Cfg.SR))


func toggle_record() -> void:
	_trick_before = {}
	engine.rec_track = int(song["track"])
	if not engine.playing:
		_song_run(mode == "song")
	engine.toggle_record()
	changed.emit("transport")


func set_track(t: int) -> void:
	song["track"] = clampi(t, 0, Cfg.TRACKS - 1)
	if not engine.recording:
		engine.rec_track = int(song["track"])
	changed.emit("tape")
	changed.emit("knobs")


func set_loop_on(on: bool) -> void:
	song["loop_on"] = on
	_apply_loop()
	changed.emit("tape")


func set_metronome(on: bool) -> void:
	song["metronome"] = on
	engine.metronome = on
	changed.emit("transport")


func set_count_in(on: bool) -> void:
	song["count_in"] = on
	engine.count_in_beats = 4 if on else 0
	changed.emit("transport")


func toggle_mute(t: int) -> void:
	song["mutes"][t] = 0 if int(song["mutes"][t]) != 0 else 1
	apply_mix()
	changed.emit("mix")


func undo_take() -> void:
	var ok: bool = engine.tape_undo()
	var trick: bool = ok and not _trick_before.is_empty()
	if trick:                                # the mixer and the loop go back as well
		for key: String in _trick_before:
			song[key] = _trick_before[key]
		apply_mix()
		_apply_loop()
		changed.emit("mix")
		changed.emit("knobs")
	_trick_before = {}
	toast.emit("The trick is taken back." if trick else "Last take removed." if ok else "Nothing to undo.")
	changed.emit("tape")


# ---- tricks: what can be done to the tape afterwards

signal trick_done(what: String)
## Their tiles are there instead of the keys.
var tricks_open := false
var _trick_before: Dictionary = {}       # what the last trick changed in the project besides the tape

func set_tricks(on: bool) -> void:
	tricks_open = on
	changed.emit("layout")


## "back", "half", "double", "earlier", "later", "fade_in", "fade_out": the chosen track
## in the bars of the loop. "again": a copy of the loop behind it, on all tracks.
## "bounce": all that is heard onto the chosen track. "undo".
func tape_trick(what: String) -> void:
	if not engine.FULL:
		toast.emit("Tape tricks need the fast sound engine, which could not be loaded on this computer.")
		return
	var t := int(song["track"])
	if what == "undo":
		undo_take()
		trick_done.emit(what)
		return
	if engine.recording or engine.count_in_left > 0:
		toast.emit("Not while the tape is recording.")
		return
	var first := int(song["loop_start"]) + 1
	var bars := int(song["loop_bars"])
	var where := "bar %d" % first if bars == 1 else "bars %d to %d" % [first, first + bars - 1]
	# the bars of the loop, whether it is on or not
	var bar: float = engine.samples_per_step() * Cfg.STEPS
	var a := floori((first - 1) * bar / Cfg.BLOCK) * Cfg.BLOCK
	var b := floori((first - 1 + bars) * bar / Cfg.BLOCK) * Cfg.BLOCK
	var step := roundi(engine.samples_per_step())
	var ok: bool = engine.tape_trick("turn" if what in ["earlier", "later"] else what, t, a, b, -step if what == "earlier" else step)
	if not ok:
		if what == "again" and [0, 1, 2, 3].any(func(k: int) -> bool: return engine.tape_has(k)):
			toast.emit("There is nothing in %s, or no room behind them." % where)
		elif what == "bounce" or not engine.tape_has(t):
			toast.emit("There is nothing on the tape yet. Press REC first." if what == "bounce" or what == "again" else "There is nothing on track %d yet. Tricks are for what has been recorded." % (t + 1))
		else:
			toast.emit("Track %d is empty in %s, where the loop is." % [t + 1, where])
		return
	_trick_before = {}
	if what == "again":
		_trick_before = {"loop_bars": bars}
		song["loop_bars"] = mini(bars * 2, 64)
		_apply_loop()
	elif what == "bounce":
		for key: String in ["levels", "pans", "mutes"]:
			_trick_before[key] = (song[key] as Array).duplicate()
		song["levels"][t] = 0.8
		song["pans"][t] = 0.0
		song["mutes"][t] = 0
		apply_mix()
		changed.emit("mix")
	toast.emit({
		"back": "Track %d now runs backwards in %s." % [t + 1, where],
		"half": "Half speed: the first half of %s takes as long as all of it did." % where,
		"double": "Double speed: %s go by twice." % where if bars > 1 else "Double speed: %s goes by twice." % where,
		"earlier": "Track %d comes one step earlier." % (t + 1), "later": "Track %d comes one step later." % (t + 1),
		"fade_in": "Track %d fades in during %s." % [t + 1, where], "fade_out": "Track %d fades out during %s." % [t + 1, where],
		"again": "All tracks: the same once more. The loop now has %d bars." % int(song["loop_bars"]),
		"bounce": "All of it is on track %d now, and the other tracks are free." % (t + 1),
	}[what])
	changed.emit("tape")
	changed.emit("knobs")
	trick_done.emit(what)


func erase_track(t: int) -> void:
	_trick_before = {}
	engine.tape_erase(t)
	toast.emit("Track %d erased. Undo brings it back." % (t + 1))
	changed.emit("tape")


func tape_overview(t: int, from: int, to: int, cols: int) -> PackedFloat32Array:
	return engine.tape_overview(t, from, to, cols)


## Take the recorded FX pads off the tape. Undo brings them back.
func clear_fx_lane() -> void:
	_trick_before = {}
	engine.clear_fx()
	toast.emit("The pads on the tape are cleared. Undo brings them back.")
	changed.emit("tape")
	changed.emit("fx")


# ================================================================= sampler

## A stand-in sample so the Sampler makes a sound before you record one:
## a sung "aah" built from three resonances, at middle C.
static func make_default_sample() -> PackedFloat32Array:
	var sr := float(Cfg.SR)
	var n := int(sr * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	var f0 := 261.63
	var period := sr / f0
	var formants := [[730.0, 1.0, 90.0], [1090.0, 0.5, 110.0], [2440.0, 0.25, 160.0]]
	for i in n:
		var t_in := fmod(float(i), period) / sr
		var s := 0.0
		for f in formants:
			s += float(f[1]) * exp(-PI * float(f[2]) * t_in) * sin(TAU * float(f[0]) * t_in)
		var t := float(i) / n
		var env := minf(1.0, t * 12.0) * minf(1.0, (1.0 - t) * 6.0)
		out[i] = s * env * 0.5
	# remove the slow offset the resonances leave behind
	var hp := 0.0
	var prev := 0.0
	for i in n:
		var x := out[i]
		hp = 0.995 * (hp + x - prev)
		prev = x
		out[i] = hp
	return out


## Give the chosen sound a recording of its own.
func set_sample(data: PackedFloat32Array) -> void:
	if data.size() < 64:
		return
	# bring quiet recordings up to a useful level
	var peak := 0.001
	for i in data.size():
		peak = maxf(peak, absf(data[i]))
	var g := minf(0.8 / peak, 20.0)
	var copy := data.duplicate()
	for i in copy.size():
		copy[i] *= g
	samples[int(song["slot"])] = copy
	_samples_dirty = true
	_push_sample(int(song["slot"]))
	changed.emit("sample")


## The recording the chosen sound plays.
func sample_snapshot() -> PackedFloat32Array:
	return engine.slot_sample(int(song["slot"]))


static var _aah := PackedFloat32Array()

## Hand slot `i` what it plays: its own recording, or something to start with:
## a sung note for the Sampler, a drum break for the Chopper. Draw gets its wave.
func _push_sample(i: int) -> void:
	var s: Dictionary = song["slots"][i]
	var id := String(s["engine"])
	engine.set_wave(i, _floats(s["wave"]) if id == "draw" else PackedFloat32Array())
	if samples.has(i):
		engine.set_slot_sample(i, samples[i])
	elif id == "chopper":
		engine.set_slot_beat(i, Library.break_beat(int(s.get("break", 0))))
	elif id == "sampler":
		if _aah.is_empty():
			_aah = make_default_sample()
		engine.set_slot_sample(i, _aah)
	else:
		engine.set_slot_sample(i, PackedFloat32Array())


## The wave drawn by hand for the Draw engine: 64 heights from -1 to 1.
func set_drawing(points: Array) -> void:
	slot()["wave"] = points
	engine.set_wave(int(song["slot"]), _floats(points))
	changed.emit("sample")


## Play the drum pattern into the chosen sound's sample, to be cut up by the
## Chopper: what jungle producers did with other people's records.
func drums_to_sample() -> bool:
	if Patterns.drums_empty(cur_pattern()):
		toast.emit("There is no beat in this pattern yet.")
		return false
	var sps: float = engine.samples_per_step()
	var n := Patterns.steps(cur_pattern())
	var out := PackedFloat32Array([n * sps])
	for d in Cfg.DRUMS:
		var p: Array = song["kit"][d]
		var row: Array = cur_pattern()["drums"][d]
		for s in n:
			if int(row[s]) > 0:
				var late := float(song["swing"]) * sps * 0.5 if s % 2 == 1 else 0.0
				var loud := float(p[4]) * float(p[4]) * (1.0 if int(row[s]) == 2 else 0.72)
				out.append_array(PackedFloat32Array([int(p[0]), float(p[1]), float(p[2]), float(p[3]), loud, s * sps + late]))
	var i := int(song["slot"])
	engine.set_slot_beat(i, out)
	samples[i] = engine.slot_sample(i)
	_samples_dirty = true
	changed.emit("sample")
	return true


## Read the recordings that belong to a project. `from` is a folder or the
## beginning of a file name.
func _read_samples(from: String) -> void:
	samples = {}
	for i in Cfg.SLOTS:
		var path := "%ssample%d.wav" % [from, i + 1]
		if FileAccess.file_exists(path):
			var data := Files.read_float_mono(path)
			if data.size() > 64:
				samples[i] = data
	# before version 3 there was one recording for the whole project
	if samples.is_empty() and FileAccess.file_exists(from + "sample.wav"):
		var data := Files.read_float_mono(from + "sample.wav")
		if data.size() > 64:
			for i in Cfg.SLOTS:
				if String(song["slots"][i]["engine"]) == "sampler":
					samples[i] = data
	_samples_dirty = false


func _write_samples(to: String) -> void:
	for i in Cfg.SLOTS:
		var path := "%ssample%d.wav" % [to, i + 1]
		if samples.has(i):
			Files.write_float_mono(path, samples[i])
		elif FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if FileAccess.file_exists(to + "sample.wav"):
		DirAccess.remove_absolute(to + "sample.wav")


func load_sample_file(path: String) -> bool:
	var data := Files.load_wav_mono(path)
	if data.size() < 64:
		toast.emit("Could not read that file. Use a WAV file.")
		return false
	set_sample(data)
	toast.emit("Sample loaded: %.1f seconds." % (data.size() / float(Cfg.SR)))
	return true


func mic_start() -> bool:
	if mic_recording:
		return true
	if Phone.hands_off:
		return false
	if OS.get_name() == "Android" and not OS.get_granted_permissions().has(MIC_PERMISSION):
		# the phone asks first; recording starts as soon as the answer is yes
		var tree := get_tree()
		if not tree.on_request_permissions_result.is_connected(_on_permission):
			tree.on_request_permissions_result.connect(_on_permission)
		OS.request_permission(MIC_PERMISSION)
		return false
	var bus := AudioServer.get_bus_index("Mic")
	if bus < 0:
		AudioServer.add_bus()
		bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, "Mic")
		AudioServer.set_bus_mute(bus, true)
		_mic_capture = AudioEffectCapture.new()
		_mic_capture.buffer_length = 0.5
		AudioServer.add_bus_effect(bus, _mic_capture)
	if _mic_player == null:
		_mic_player = AudioStreamPlayer.new()
		_mic_player.stream = AudioStreamMicrophone.new()
		_mic_player.bus = "Mic"
		add_child(_mic_player)
	_mic_capture.clear_buffer()
	_mic_data = PackedFloat32Array()
	_mic_player.play()
	mic_recording = true
	changed.emit("sample")
	return true


func _on_permission(permission: String, granted: bool) -> void:
	if permission != MIC_PERMISSION:
		return
	if granted:
		mic_start()
	else:
		toast.emit("Without the microphone the Sampler can still load WAV files.")


func _mic_poll() -> void:
	var frames := _mic_capture.get_frames_available()
	if frames > 0:
		var buf := _mic_capture.get_buffer(frames)
		for v in buf:
			_mic_data.append((v.x + v.y) * 0.5)
	if _mic_data.size() > int(AudioServer.get_mix_rate() * 10.0):
		mic_stop()


func mic_stop() -> void:
	if not mic_recording:
		return
	mic_recording = false
	_mic_player.stop()
	var rate := AudioServer.get_mix_rate()
	var data := _mic_data
	if data.size() < int(rate * 0.1):
		toast.emit("Nothing was heard. Check that a microphone is allowed for this app.")
		changed.emit("sample")
		return
	# trim leading silence, then convert to the instrument's sample rate
	var first := 0
	while first < data.size() - 1 and absf(data[first]) < 0.01:
		first += 1
	data = data.slice(maxi(first - 200, 0))
	var ratio := rate / float(Cfg.SR)
	var n := int(data.size() / ratio) - 1
	var out := PackedFloat32Array()
	out.resize(maxi(n, 0))
	for i in out.size():
		var p := i * ratio
		var i0 := int(p)
		out[i] = data[i0] + (data[i0 + 1] - data[i0]) * (p - i0)
	set_sample(out)
	toast.emit("Recorded %.1f seconds. Play it on the keys." % (out.size() / float(Cfg.SR)))


# ============================================================ save & export

func save_settings() -> void:
	Files.write_json("user://settings.json", settings)


## Remember the whole working state between sessions, tape included.
func autosave() -> void:
	if song.is_empty():
		return
	song["name"] = project_name
	song["fx_lane"] = Array(engine.fx_lane())
	Files.write_json("user://autosave.json", song)
	if _samples_dirty:
		_samples_dirty = false
		_write_samples("user://autosave_")
	autosave_tape()
	save_settings()


## Write any tape track that has changed since it was last written. The songs
## that come with a map are long, and any lesson can put them back: they would
## only fill the disk.
func autosave_tape() -> void:
	for t in Cfg.TRACKS:
		var version: int = engine.tape_version(t)
		if version == int(_tape_saved[t]):
			continue
		var data: PackedFloat32Array = engine.tape_samples(t) if song_map.is_empty() else PackedFloat32Array()
		_tape_saved[t] = version
		var path := "user://autosave_track%d.wav" % (t + 1)
		if data.is_empty():
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		else:
			Files.write_float_mono(path, data)


func project_dir(project: String) -> String:
	return "user://projects/" + Files.safe_name(project)


func list_projects() -> PackedStringArray:
	var out: PackedStringArray = []
	var d := DirAccess.open("user://projects")
	if d != null:
		for folder in d.get_directories():
			if FileAccess.file_exists("user://projects/%s/song.json" % folder):
				out.append(folder)
	out.sort()
	return out


func save_project(project: String) -> bool:
	project_name = Files.safe_name(project)
	song.erase("lesson")                      # worth a name: from now on it is a project like any other
	var dir := project_dir(project_name)
	DirAccess.make_dir_recursive_absolute(dir)
	busy = "Saving"
	progress = 0.0
	await get_tree().process_frame
	song["name"] = project_name
	song["fx_lane"] = Array(engine.fx_lane())
	var ok := Files.write_json(dir + "/song.json", song) == OK
	_write_samples(dir + "/")
	for t in Cfg.TRACKS:
		var data: PackedFloat32Array = engine.tape_samples(t)
		var path := "%s/track%d.wav" % [dir, t + 1]
		if data.is_empty():
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		else:
			ok = Files.write_float_mono(path, data) == OK and ok
		progress = (t + 1) / float(Cfg.TRACKS)
		await get_tree().process_frame
	busy = ""
	autosave()
	toast.emit("Saved as \"%s\"." % project_name if ok else "Saving failed.")
	changed.emit("song")
	return ok


## A copy of what a lesson has led to, as a project to go on with later. The
## lesson itself carries on as if nothing had happened.
func keep_copy(wanted: String) -> void:
	var title := Files.safe_name(wanted)
	var n := 2
	while DirAccess.dir_exists_absolute(project_dir(title)):
		title = "%s-%d" % [Files.safe_name(wanted), n]
		n += 1
	var dir := project_dir(title)
	DirAccess.make_dir_recursive_absolute(dir)
	var copy: Dictionary = song.duplicate(true)
	copy.erase("lesson")
	copy["name"] = title
	copy["fx_lane"] = Array(engine.fx_lane())
	var ok := Files.write_json(dir + "/song.json", copy) == OK
	_write_samples(dir + "/")
	for t in Cfg.TRACKS:
		var data: PackedFloat32Array = engine.tape_samples(t)
		if not data.is_empty():
			ok = Files.write_float_mono("%s/track%d.wav" % [dir, t + 1], data) == OK and ok
	toast.emit("Saved as \"%s\". It waits under MENU, Project." % title if ok else "Saving failed.")


func load_project(project: String) -> bool:
	var dir := project_dir(project)
	var data = Files.read_json(dir + "/song.json")
	if not (data is Dictionary):
		toast.emit("Could not open that project.")
		return false
	busy = "Loading"
	progress = 0.0
	engine.stop_transport()
	release_all()
	await get_tree().process_frame
	song = Song.repair(data)
	project_name = Files.safe_name(project)
	_read_samples(dir + "/")
	_samples_dirty = true
	_forget_patterns()
	for t in Cfg.TRACKS:
		var samples := Files.read_float_mono("%s/track%d.wav" % [dir, t + 1])
		engine.set_tape_samples(t, samples)
		progress = (t + 1) / float(Cfg.TRACKS)
		await get_tree().process_frame
	mode = "synth"
	page = 0
	sel_step = -1
	apply_song()
	engine.rewind()
	busy = ""
	toast.emit("Opened \"%s\"." % project_name)
	changed.emit("mode")
	changed.emit("knobs")
	changed.emit("tape")
	return true


## Lessons play in a project of their own, so they never touch real work.
func in_lesson_project() -> bool:
	return bool(song.get("lesson", false))


## Save whatever is being worked on, then start a fresh project for lessons.
func set_aside() -> void:
	if _has_work():
		var keep := project_name
		if keep == "untitled":
			keep = "my-song"
			var n := 2
			while DirAccess.dir_exists_absolute(project_dir(keep)):
				keep = "my-song-%d" % n
				n += 1
		await save_project(keep)
		new_project(true)
		toast.emit("Your own project is safe: it was saved as \"%s\"." % keep)
	song["lesson"] = true


## Open a style as a project to play with. Work in progress is saved first.
func open_style(id: String) -> void:
	var style: Dictionary = library.find_style(id)
	if style.is_empty():
		return
	if not in_lesson_project():
		await set_aside()
		song.erase("lesson")
	library.apply_style(style)
	project_name = "untitled"
	song.erase("lesson")
	set_mode("song")
	page = 0
	select_section(0)
	toast.emit("%s. Press PLAY, then look around." % String(style["name"]))


## The wall's place among the parts of the mixer.
var WALL_PART := Chain.PARTS.find("wall")


## Has anything been made that would be a pity to lose?
func _has_work() -> bool:
	if project_name != "untitled":
		return true
	if song.has("style") and _pat_undo.is_empty():       # a style nobody has touched
		return false
	for t in Cfg.TRACKS:
		if engine.tape_has(t):
			return true
	return _unlike_new(["patterns", "slots", "kit"]) or not Wall.same(Wall.starter(), song["wall"])


## Is there music here that another tempo or key would spoil? The beat that every new
## project starts with does not count, and neither does the wall.
func holds_music() -> bool:
	for t in Cfg.TRACKS:
		if engine.tape_has(t):
			return true
	return not (song["chain"] as Array).is_empty() or _unlike_new(["patterns"])


func _unlike_new(keys: Array) -> bool:
	var plain := Song.repair(JSON.parse_string(JSON.stringify(Song.new_song())))
	var now := Song.repair(JSON.parse_string(JSON.stringify(song)))
	return keys.any(func(key: String) -> bool: return JSON.stringify(plain[key]) != JSON.stringify(now[key]))


## A whole project in one file, ready to go to another phone or computer.
## `show` opens the share sheet, or the folder on a computer.
func send_project(show: bool = true) -> String:
	if busy != "":
		return ""
	busy = "Packing"
	progress = 0.0
	song["name"] = project_name
	song["fx_lane"] = Array(engine.fx_lane())
	var parts := {
		"song.json": JSON.stringify(song, "\t").to_utf8_buffer(),
	}
	for i in samples:
		parts["sample%d.wav" % (int(i) + 1)] = Files.wav_from_floats(samples[i])
	for t in Cfg.TRACKS:
		var data: PackedFloat32Array = engine.tape_samples(t)
		if not data.is_empty():
			parts["track%d.wav" % (t + 1)] = Files.wav_from_floats(data)
	await get_tree().process_frame
	var path := export_folder().path_join("%s.sprocket" % project_name)
	var err: int = await Zip.write(path, parts, func(done: float):
		progress = done
		await get_tree().process_frame)
	busy = ""
	if err != OK:
		toast.emit("Could not write the project file.")
		return ""
	if not show:
		return path
	if Phone.can_share():
		Phone.share(path, "application/octet-stream", path.get_file())
	else:
		toast.emit("Written to %s" % path)
		if not Phone.on_phone():
			show_outside(path, true)
	return path


## Open a project somebody sent. It joins the saved projects under its own name.
func open_project_file(path: String) -> bool:
	var names: PackedStringArray = ["song.json", "sample.wav"]
	for i in Cfg.SLOTS:
		names.append("sample%d.wav" % (i + 1))
	for t in Cfg.TRACKS:
		names.append("track%d.wav" % (t + 1))
	var parts := Zip.read(path, names)
	var data = JSON.parse_string((parts.get("song.json", PackedByteArray()) as PackedByteArray).get_string_from_utf8()) if parts.has("song.json") else null
	if not (data is Dictionary) or not data.has("slots"):
		toast.emit("That is not a Sprocket project.")
		return false
	var base := Files.safe_name(String(data.get("name", "received")))
	var project := base
	var n := 2
	while DirAccess.dir_exists_absolute(project_dir(project)):
		project = "%s-%d" % [base, n]
		n += 1
	var dir := project_dir(project)
	DirAccess.make_dir_recursive_absolute(dir)
	for part_name: String in parts:
		var f := FileAccess.open("%s/%s" % [dir, part_name], FileAccess.WRITE)
		if f == null:
			toast.emit("There is no room to store that project.")
			return false
		f.store_buffer(parts[part_name])
		f.close()
	return await load_project(project)


## What could be taken back belonged to another project.
func _forget_patterns() -> void:
	_pat_undo.clear()
	_pat_redo.clear()
	_fam_undo.clear()
	catching = false
	big = false


func delete_project(project: String) -> void:
	var dir := project_dir(project)
	if not DirAccess.dir_exists_absolute(dir):
		return
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)
	DirAccess.remove_absolute(dir)


func new_project(quiet: bool = false) -> void:
	var lesson := quiet and in_lesson_project()      # a lesson that starts afresh is still a lesson
	engine.stop_transport()
	release_all()
	engine.tape_clear()
	samples = {}
	_samples_dirty = true
	_forget_patterns()
	song = Song.new_song()
	if lesson:
		song["lesson"] = true
	project_name = "untitled"
	mode = "synth"
	page = 0
	sel_step = -1
	apply_song()
	engine.rewind()
	changed.emit("mode")
	changed.emit("knobs")
	changed.emit("tape")
	if not quiet:
		toast.emit("New project.")


## A link in the browser, or a file in its folder. The tests open neither.
func show_outside(what: String, in_folder: bool = false) -> void:
	if testing:
		return
	if in_folder:
		OS.shell_show_in_file_manager(what)
	else:
		OS.shell_open(what)


## Where finished songs go. On a phone that is a private folder: from there
## the share sheet or "save a copy" takes them anywhere.
func export_folder() -> String:
	if not Phone.on_phone():
		var base := OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
		if base != "":
			var dir := base.path_join(Cfg.APP_NAME)
			if DirAccess.make_dir_recursive_absolute(dir) == OK:
				return dir
	DirAccess.make_dir_recursive_absolute("user://exports")
	return ProjectSettings.globalize_path("user://exports")


## How many samples an export would be: the loop repeated, or the whole tape.
func export_length(laps: int, whole_song: bool = false) -> int:
	if whole_song:
		return song_samples()
	if bool(song["loop_on"]):
		return (engine.loop_b - engine.loop_a) * maxi(laps, 1)
	var end_pos: int = engine.tape_end()
	if end_pos <= 0:
		end_pos = int(engine.samples_per_step() * Cfg.STEPS * 4.0)
	return end_pos


## Is there a song to export, or only a pattern?
func has_song() -> bool:
	return engine.FULL and (song["chain"] as Array).size() > 0 and (mode == "song" or (song["chain"] as Array).size() > 1)


## Render the song to a 16-bit stereo WAV file. Returns the path, or "".
## `whole_song` plays the sections of SONG, otherwise it is the loop or the tape.
func export_wav(path: String = "", laps: int = 4, whole_song: bool = false) -> String:
	if busy != "":
		return ""
	if path == "":
		var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
		path = export_folder().path_join("%s-%s.wav" % [project_name, stamp])
	busy = "Exporting"
	progress = 0.0
	release_all()
	await get_tree().process_frame
	var pcm: PackedByteArray = await _render(laps, whole_song, 0, 0.0, 1.0)
	var err := Files.write_pcm16_stereo(path, pcm)
	busy = ""
	if err != OK:
		toast.emit("Could not write the file.")
		return ""
	last_export = path
	exports_done += 1
	toast.emit("Exported %s" % path.get_file())
	changed.emit("transport")
	return path


## Play everything (or only `parts`, as bits) as fast as the computer can.
func _render(laps: int, whole_song: bool, parts: int, from: float, to: float) -> PackedByteArray:
	var use_loop := bool(song["loop_on"]) and not whole_song
	var body := export_length(laps, whole_song)
	var tail := Cfg.SR * 3
	var n := Cfg.BLOCK
	@warning_ignore("integer_division")
	var blocks := (body + tail) / n
	@warning_ignore("integer_division")
	var body_blocks := body / n
	var pcm := PackedByteArray()
	var was_song: bool = engine.song_on
	engine.song_on = whole_song
	if not whole_song:
		engine.pattern = int(song["pattern"])       # a song may be somewhere else
		engine.set_loop(bool(song["loop_on"]), int(song["loop_start"]), int(song["loop_bars"]))
	engine.export_begin(engine.loop_a if use_loop else 0, use_loop, parts)
	var chunk := 344 if engine.FULL else 8       # about a second at a time
	var done := 0
	var started := Time.get_ticks_msec()
	while done < blocks:
		var count := mini(chunk, blocks - done)
		if done < body_blocks:
			count = mini(count, body_blocks - done)
		elif done == body_blocks:
			# the song is over: stop the transport but let echoes and reverb ring out
			engine.export_song_over()
		pcm.append_array(engine.export_pcm(count))
		done += count
		if Time.get_ticks_msec() - started > 30:
			progress = lerpf(from, to, float(done) / blocks)
			await get_tree().process_frame
			started = Time.get_ticks_msec()
	engine.export_end()
	engine.song_on = was_song
	if not was_song:
		engine.pattern = int(song["pattern"])       # ... and has left its last one behind
	_apply_loop()
	return pcm


## Every part in a file of its own, for mixing in another program: drums, the
## four note tracks, FAM, its kick, and the tape tracks. One zip file.
func export_parts(laps: int = 4, whole_song: bool = false) -> String:
	if busy != "" or not engine.FULL:
		return ""
	busy = "Exporting the parts"
	progress = 0.0
	release_all()
	await get_tree().process_frame
	var used := used_parts(whole_song)
	var files := {}
	for i in used.size():
		var bit: int = used[i]
		var live := Chain.PARTS.size()
		var part_name: String = Chain.PART_NAMES[bit].to_lower() if bit < live else "tape-%d" % (bit - live + 1)
		var pcm: PackedByteArray = await _render(laps, whole_song, 1 << bit, float(i) / used.size(), float(i + 1) / used.size())
		files["%s-%s.wav" % [project_name, part_name]] = Files.wav_from_pcm16_stereo(pcm)
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var path := export_folder().path_join("%s-parts-%s.zip" % [project_name, stamp])
	busy = "Packing"
	var err: int = await Zip.write(path, files, func(done: float):
		progress = done
		await get_tree().process_frame)
	busy = ""
	if err != OK:
		toast.emit("Could not write the file.")
		return ""
	last_export = path
	exports_done += 1
	toast.emit("Exported %d parts." % files.size())
	changed.emit("transport")
	return path


## The notes and drums as a MIDI file, for other music programs.
func export_midi(whole_song: bool, bars: int) -> String:
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var path := export_folder().path_join("%s-%s.mid" % [project_name, stamp])
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		toast.emit("Could not write the file.")
		return ""
	f.store_buffer(midi.file(whole_song, bars))
	f.close()
	last_export = path
	exports_done += 1
	toast.emit("Exported %s" % path.get_file())
	return path


## The parts that play anything: 0-8 as in Chain.PARTS, 9-12 the tape tracks.
func used_parts(whole_song: bool) -> Array:
	var used := {}
	var list: Array = []
	if whole_song:
		for s in song["chain"]:
			if not list.has(int(s["pat"])):
				list.append(int(s["pat"]))
	else:
		list = [int(song["pattern"])]
	for i in list:
		var pat: Dictionary = song["patterns"][i]
		if bool(song["drum_on"]) and not Patterns.drums_empty(pat):
			used[0] = true
		for t in Patterns.LANES:
			if bool(song["seq_on"]) and not Patterns.lane_empty(pat, t):
				used[1 + t] = true
		for q in 2:
			if bool(song[["fam_on", "kick_on"][q]]):
				for x in pat["fam"][["v", "k"][q]]["on"]:
					if int(x) != 0:
						used[5 + q] = true
	if wall.plays():
		used[WALL_PART] = true
	for t in Cfg.TRACKS:
		if engine.tape_has(t):
			used[Chain.PARTS.size() + t] = true
	var out := used.keys()
	out.sort()
	return out
