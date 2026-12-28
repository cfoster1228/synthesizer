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
const Theory = preload("res://core/music/theory.gd")
const Files = preload("res://core/files.gd")
const Zip = preload("res://core/zip.gd")
const Mods = preload("res://core/mods.gd")
const Songs = preload("res://core/songs.gd")

signal note_played(note: int, vel: float)
signal note_released(note: int)
signal drum_played(index: int)
signal step_reached(step: int)
## Something changed; `what` says which part so displays can refresh:
## mode, page, knobs, slot, pattern, steps, scale, transport, tape, mix,
## song, theme, mods, select, sample, fam, fx, layout, map
signal changed(what: String)
signal knob_moved(index: int, value: float)
## Things the engine reports: take_done, drums_printed, seq_printed, fam_printed, tape_end
signal notice(kind: String)
signal toast(text: String)
## Ask the screen to show the visual (true) or the working screen (false).
@warning_ignore("unused_signal")
signal request_view(on: bool)

## FAM plays David Amo's synth voice and kicks; FX holds his effects.
signal kick_played(vel: float)
signal voice_played(note: int)
signal dice_rolled(what: String)

const MODES: PackedStringArray = ["synth", "drum", "fam", "seq", "tape", "fx", "mix"]
const MODE_TITLES := {"synth": "SYNTH", "drum": "DRUM", "fam": "FAM", "seq": "SEQ", "tape": "TAPE", "fx": "FX", "mix": "MIX"}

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
var sel_step := -1
var sel_knob := 0
## FAM: which part the knobs and steps belong to ("voice" or "kick"), which
## lane the steps show, and what is under your fingers ("steps", "keys",
## "cables" or "dice").
var part := "voice"
var lane := "note"
var surface := "steps"
var sel_jack := 3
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
	"keys_wide": 0, "buzz": true, "fast_audio": true,
}
var colors: Dictionary = {}
## Set by lessons: {"keys": [midi notes], "controls": [names]} to light up.
var hint: Dictionary = {}
## Set by lessons: the map of a song, shown where the keys are ({} for none).
## What is in it: core/songs.gd.
var song_map: Dictionary = {}
## Non-empty while a long job (export, save) is running; shown as an overlay.
var busy := ""
var progress := 0.0
var project_name := "untitled"
var last_export := ""

var _player: AudioStreamPlayer
var _held: Dictionary = {}
var _held_fam: Dictionary = {}
var _count: Dictionary = {}
var _last_step := -1
var _step_open := false
var _mic_player: AudioStreamPlayer
var _mic_capture: AudioEffectCapture
var _mic_data := PackedFloat32Array()
var mic_recording := false
const MIC_PERMISSION := "android.permission.RECORD_AUDIO"
var headless := false
## True while a note is being played by a lesson demo rather than a person.
var auto_note := false
## While note_played is being sent: 0 for the key that was pressed, 1 and up
## for the extra notes chord mode added on top of it.
var emit_index := 0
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
	set_theme(String(settings["theme"]))
	song = Song.new_song()
	var auto = Files.read_json("user://autosave.json")
	if auto is Dictionary and auto.has("slots"):
		song = Song.repair(auto)
		project_name = String(song.get("name", "untitled"))
	engine.set_sample(make_default_sample())
	if FileAccess.file_exists("user://autosave_sample.wav"):
		var smp := Files.read_float_mono("user://autosave_sample.wav")
		if smp.size() > 64:
			set_sample(smp)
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
			changed.emit("pattern")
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


## Push the whole project into the audio engine.
func apply_song() -> void:
	apply_patch()
	for d in Cfg.DRUMS:
		apply_drum(d)
	apply_patterns()
	for i in Cfg.PATTERNS:
		apply_fam(i)
	apply_mix()
	apply_rack()
	engine.set_fx_lane(_floats(song["fx_lane"]))
	engine.set_tempo(float(song["bpm"]))
	engine.set_loop(bool(song["loop_on"]), int(song["loop_start"]), int(song["loop_bars"]))
	engine.swing = float(song["swing"])
	engine.metronome = bool(song["metronome"])
	engine.count_in_beats = 4 if bool(song["count_in"]) else 0
	engine.rec_track = int(song["track"])
	changed.emit("song")


static func _floats(a: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for x in a:
		out.append(float(x))
	return out


func apply_patch() -> void:
	var s := slot()
	engine.set_patch(Song.engine_index(String(s["engine"])), _floats(s["k"]), _floats(s["env"]), _floats(s["mot"]), int(s["fx"]), _floats(s["fxp"]))


func apply_drum(d: int) -> void:
	engine.set_drum(d, _floats(song["kit"][d]))


func apply_patterns() -> void:
	var list: Array = []
	for pat: Dictionary in song["patterns"]:
		var rows: Array = []
		for r: Array in pat["drums"]:
			var row := PackedInt32Array()
			for x in r:
				row.append(int(x))
			rows.append(row)
		var notes: Array = []
		for st in pat["notes"]:
			if st == null or not (st is Dictionary) or (st["n"] as Array).is_empty():
				notes.append(null)
			else:
				var ns := PackedInt32Array()
				for x in st["n"]:
					ns.append(int(x))
				notes.append({"n": ns, "len": float(st.get("len", 1)), "vel": float(st.get("vel", 0.8))})
		list.append({"drums": rows, "notes": notes})
	engine.set_patterns(list)
	engine.pattern = int(song["pattern"])
	engine.drum_on = bool(song["drum_on"])
	engine.seq_on = bool(song["seq_on"])
	engine.fam_on = bool(song["fam_on"])
	engine.kick_on = bool(song["kick_on"])
	if not bool(song["seq_on"]):
		engine.all_off(1)


## Hand FAM's steps and sound in pattern `i` (or the current one) to the engine.
func apply_fam(i: int = -1) -> void:
	if i < 0:
		i = int(song["pattern"])
	var f: Dictionary = song["patterns"][i]["fam"]
	engine.set_fam_steps(i, Fam.pack_steps(f, int(song["key"]), String(song["scale"])))
	engine.set_fam_sound(i, Fam.pack_sound(f))


func apply_rack() -> void:
	engine.set_rack(Rack.pack(song["rack"]))
	engine.set_finishers(Rack.finisher_bits(song["rack"]))


func apply_mix() -> void:
	for t in Cfg.TRACKS:
		engine.set_mix(t, float(song["levels"][t]), float(song["pans"][t]), int(song["mutes"][t]) != 0)
	engine.master = float(song["master"])
	engine.space = float(song["space"])
	engine.room = float(song["room"])


# ================================================================== notes

## The notes a key should sound, after scale lock and chord mode.
func notes_for(note: int) -> PackedInt32Array:
	var key := int(song["key"])
	var scale := String(song["scale"])
	var n := note
	var chord := int(song["chord"])
	if bool(song["lock"]) or chord > 0:
		n = Theory.snap(n, key, Theory.chord_scale(scale) if chord > 0 else scale)
	if chord > 0:
		return Theory.diatonic_chord(n, key, scale, 3 if chord == 1 else 4)
	return PackedInt32Array([n])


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
		_count[n] = int(_count.get(n, 0)) + 1
		engine.note_on(n, vel)
	for i in ns.size():
		emit_index = i
		note_played.emit(ns[i], vel)
	emit_index = 0
	if mode == "seq" and sel_step >= 0:
		_write_step(ns, fresh, vel)
	return ns


func release(source: String) -> void:
	if not _held.has(source):
		return
	var ns: PackedInt32Array = _held[source]
	_held.erase(source)
	if _held_fam.has(source):
		_held_fam.erase(source)
		for n in ns:
			engine.fam_note_off(n)
			note_released.emit(n)
		return
	for n in ns:
		var c := int(_count.get(n, 1)) - 1
		if c <= 0:
			_count.erase(n)
			engine.note_off(n)
			note_released.emit(n)
		else:
			_count[n] = c
	if _count.is_empty() and _step_open:
		_step_open = false
		sel_step = (sel_step + 1) % Cfg.STEPS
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
	for source in _held_fam:
		if part == "voice" and _held.has(source):
			out.append(_held[source][0])
	out.sort()
	return out


func hit_drum(d: int, vel: float = 0.9) -> void:
	engine.drum_hit(d, vel)
	drum_played.emit(d)


## Play a note for a moment without anyone holding a key (used by lessons).
func ping(note: int, seconds: float = 0.4, vel: float = 0.8) -> void:
	var source := "ping%d" % note
	if _held.has(source):
		release(source)
	_held[source] = PackedInt32Array([note])
	_count[note] = int(_count.get(note, 0)) + 1
	engine.note_on(note, vel)
	auto_note = true
	note_played.emit(note, vel)
	auto_note = false
	await get_tree().create_timer(seconds).timeout
	release(source)


func scope_snapshot() -> PackedFloat32Array:
	return engine.scope_snapshot()


# ========================================================= computer keys

func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or k.echo:
		return
	if k.ctrl_pressed or k.meta_pressed or k.alt_pressed:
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
	if code >= KEY_1 and code <= KEY_8:
		select_number(code - KEY_1)
		return
	if mode == "fx":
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
			select_drum(i)
			hit_drum(i)
		"seq", "fam":
			set_pattern(i)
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
	mode = m
	page = 0
	sel_step = -1
	held_steps.clear()
	_step_open = false
	changed.emit("mode")
	changed.emit("knobs")
	if m in ["fam", "fx"] and not engine.FULL:
		toast.emit("%s needs the fast sound engine, which could not be loaded on this computer." % MODE_TITLES[m])


func pages() -> PackedStringArray:
	match mode:
		"synth":
			var out: PackedStringArray = ["SOUND"]
			if (engine_info()["knobs"] as Array).size() > 4:
				out.append("MORE")
			out.append_array(PackedStringArray(["ENVELOPE", "MOTION", "EFFECT"]))
			return out
		"drum":
			return PackedStringArray(["DRUM", "GROOVE", "MAKER"])
		"fam":
			var out: PackedStringArray = []
			for pg in Fam.pages(fam(), part):
				out.append(pg[0])
			if part == "voice":
				out.append_array(PackedStringArray(["CABLE", "EFFECT"]))
			out.append_array(PackedStringArray(["GROOVE", "MAKER"]))
			return out
		"fx":
			return PackedStringArray([Rack.NAMES[sel_fx].to_upper(), "MASTER"])
		"seq":
			return PackedStringArray(["STEP", "GROOVE"])
		"tape":
			return PackedStringArray(["TRACK", "LOOP"])
		_:
			return PackedStringArray(["LEVELS", "PAN", "MASTER"])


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


## What the four knobs control right now.
func knob_info() -> Array:
	var out: Array = []
	var pg := page_name()
	if mode == "fam" and page < Fam.pages(fam(), part).size():
		return _fam_knobs()
	if mode == "fam" and pg == "EFFECT":
		return _fam_effect_knobs()
	if mode == "fx" and page == 0:
		return _fx_knobs()
	match pg:
		"MAKER":
			return _maker_knobs()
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
					var steps := 0
					if engine_id() == "glass" and idx == 0:
						steps = Synth.FM_RATIOS.size()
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
		"EFFECT":
			var type := int(slot()["fx"])
			for i in 4:
				var v := float(slot()["fxp"][i])
				if type == Fx.OFF:
					out.append(_blank())
				else:
					out.append(_knob(Fx.KNOBS[type][i], v, Song.fx_text(type, i, v), Fx.ECHO_DIVS.size() if (type == Fx.ECHO and i == 0) else 0))
		"DRUM":
			for i in 4:
				var v := float(song["kit"][sel_drum][i])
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
		"STEP":
			var st = null
			if sel_step >= 0:
				st = cur_pattern()["notes"][sel_step]
			if st == null:
				for i in 4:
					out.append(_blank())
			else:
				var ln := float(st.get("len", 1))
				out.append(_knob("Length", (ln - 1.0) / 15.0, "%d step%s" % [int(ln), "" if int(ln) == 1 else "s"], 16))
				var vel := float(st.get("vel", 0.8))
				out.append(_knob("Loudness", vel, Song.pct(vel)))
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
			out.append(_knob("Length", (lb - 1) / 15.0, "%d bar%s" % [lb, "" if lb == 1 else "s"], 16))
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
	if mode == "fx" and page == 0:
		var n := Rack.choices(sel_fx, i)
		song["rack"]["k"][sel_fx][i] = int((roundf(v * (n - 1)) + 0.5) * 128.0 / n) if n > 0 else int(roundf(v * 127.0))
		apply_rack()
		knob_moved.emit(i, v)
		changed.emit("knobs")
		return
	match pg:
		"MAKER":
			_set_maker_knob(i, v)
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
		"EFFECT":
			if steps > 1:
				v = (roundf(v * (steps - 1)) + 0.5) / steps
			slot()["fxp"][i] = v
			_push_sound()
		"DRUM":
			song["kit"][sel_drum][i] = v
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
		"STEP":
			var st = null
			if sel_step >= 0:
				st = cur_pattern()["notes"][sel_step]
			if st != null:
				if i == 0:
					st["len"] = 1 + int(roundf(v * 15.0))
				elif i == 1:
					st["vel"] = maxf(v, 0.05)
				apply_patterns()
				changed.emit("steps")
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
			engine.set_loop(bool(song["loop_on"]), int(song["loop_start"]), int(song["loop_bars"]))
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
	var s := slot()
	engine.set_patch_knobs(_floats(s["k"]), _floats(s["env"]), _floats(s["mot"]), _floats(s["fxp"]))


# ============================================================ sound choices

func set_slot(i: int) -> void:
	song["slot"] = clampi(i, 0, Cfg.SLOTS - 1)
	page = mini(page, pages().size() - 1)
	apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


func set_engine(id: String) -> void:
	var s := slot()
	if String(s["engine"]) == id:
		return
	s["engine"] = id
	var k := Song.default_engine_knobs(id)
	while k.size() < 8:
		k.append(0.0)
	s["k"] = k
	s["name"] = String(Song.ENGINES[Song.engine_index(id)]["name"])
	page = mini(page, pages().size() - 1)
	apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


## Put a sound slot back to its factory preset.
func reset_slot(i: int) -> void:
	i = clampi(i, 0, Cfg.SLOTS - 1)
	song["slots"][i] = (Song.PRESETS[i] as Dictionary).duplicate(true)
	if i == int(song["slot"]):
		page = mini(page, pages().size() - 1)
		apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


func step_engine(dir: int) -> void:
	var i := posmod(Song.engine_index(engine_id()) + dir, Song.ENGINES.size())
	set_engine(String(Song.ENGINES[i]["id"]))


func set_fx(type: int) -> void:
	var s := slot()
	type = posmod(type, Fx.NAMES.size())
	if int(s["fx"]) == type:
		return
	s["fx"] = type
	s["fxp"] = (Fx.DEFAULTS[type] as Array).duplicate()
	apply_patch()
	changed.emit("slot")
	changed.emit("knobs")


func set_octave(o: int) -> void:
	song["octave"] = clampi(o, 1, 7)
	release_all()
	changed.emit("scale")


func set_key(k: int) -> void:
	song["key"] = posmod(k, 12)
	release_all()
	for i in Cfg.PATTERNS:
		apply_fam(i)
	changed.emit("scale")


func set_scale(scale_name: String) -> void:
	if Theory.SCALES.has(scale_name):
		var before := String(song["scale"])
		song["scale"] = scale_name
		release_all()
		for i in Cfg.PATTERNS:
			if before != scale_name:
				Fam.change_scale(song["patterns"][i]["fam"], before, scale_name)
			apply_fam(i)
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
	var out: Array = [_knob("Effect", type / 4.0, Fx.NAMES[type], 5)]
	for i in 3:
		var k: int = [0, 1, 3][i]
		if type == Fx.OFF:
			out.append(_blank())
		else:
			var v := float(f["fxp"][k])
			out.append(_knob(Fx.KNOBS[type][k], v, Song.fx_text(type, k, v), Fx.ECHO_DIVS.size() if (type == Fx.ECHO and k == 0) else 0))
	return out


func _set_fam_effect(i: int, v: float) -> void:
	var f := fam()
	if i == 0:
		var type := int(roundf(v * 4.0))
		if type != int(f["fx"]):
			f["fx"] = type
			f["fxp"] = (Fx.DEFAULTS[type] as Array).duplicate()
	else:
		var k: int = [0, 1, 3][i - 1]
		if int(f["fx"]) == Fx.ECHO and k == 0:
			v = (roundf(v * (Fx.ECHO_DIVS.size() - 1)) + 0.5) / Fx.ECHO_DIVS.size()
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
		for q in Cfg.STEPS:
			row[q] = int(made["on"][q])
		apply_patterns()
		changed.emit("steps")
	else:
		var f := fam_lanes()
		for q in _maker_length():
			f["on"][q] = int(made["on"][q])
			f["rat"][q] = int(made["rat"][q])
		_fam_changed()


# ================================================================== FX pads

func _fx_knobs() -> Array:
	var out: Array = []
	for i in 4:
		var label: String = Rack.KNOBS[sel_fx][i]
		if label == "":
			out.append(_blank())
			continue
		var v := float(song["rack"]["k"][sel_fx][i])
		var n := Rack.choices(sel_fx, i)
		var shown := clampi(int(v * n / 128.0), 0, n - 1) / float(n - 1) if n > 0 else v / 127.0
		out.append(_knob(label, shown, Rack.text(sel_fx, i, v), n))
	return out


## A finger goes down on an FX pad (`source` is any unique name for it).
func fx_pad(source: String, i: int) -> void:
	sel_fx = clampi(i, 0, Rack.NAMES.size() - 1)
	if fx_latch:
		_fx_latched ^= 1 << i
	else:
		_fx_held[source] = i
	_push_fx()
	changed.emit("page")
	changed.emit("knobs")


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
	sel_fx = clampi(i, 0, Rack.NAMES.size() - 1)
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
	if engine.playing:
		engine.queued_pattern = i
	else:
		engine.pattern = i
	changed.emit("pattern")
	changed.emit("steps")


func select_drum(d: int) -> void:
	sel_drum = clampi(d, 0, Cfg.DRUMS - 1)
	changed.emit("select")
	changed.emit("knobs")


## Tap a drum step: off -> hit -> accent -> off.
func toggle_drum_step(step: int, d: int = -1) -> void:
	if d < 0:
		d = sel_drum
	var row: Array = cur_pattern()["drums"][d]
	row[step] = (int(row[step]) + 1) % 3
	cur_pattern()["makers"][d][0] = 0
	apply_patterns()
	changed.emit("steps")


func set_drum_step(d: int, step: int, value: int) -> void:
	cur_pattern()["drums"][d][step] = clampi(value, 0, 2)
	apply_patterns()
	changed.emit("steps")


func select_step(step: int) -> void:
	sel_step = -1 if step == sel_step else step
	_step_open = false
	changed.emit("select")
	changed.emit("knobs")
	if sel_step >= 0:
		var st = cur_pattern()["notes"][sel_step]
		if st != null:
			for n in st["n"]:
				ping(int(n), 0.25, float(st.get("vel", 0.8)))


func _write_step(ns: PackedInt32Array, fresh: bool, vel: float) -> void:
	var notes: Array = cur_pattern()["notes"]
	var st = notes[sel_step]
	if st == null or fresh or not _step_open:
		st = {"n": [], "len": 1 if st == null else int(st.get("len", 1)), "vel": vel}
		notes[sel_step] = st
	for n in ns:
		if not (st["n"] as Array).has(n):
			(st["n"] as Array).append(n)
	_step_open = true
	apply_patterns()
	changed.emit("steps")
	changed.emit("knobs")


func set_step(step: int, notes: Array, length: int = 1, vel: float = 0.8) -> void:
	if notes.is_empty():
		cur_pattern()["notes"][step] = null
	else:
		cur_pattern()["notes"][step] = {"n": notes.duplicate(), "len": length, "vel": vel}
	apply_patterns()
	changed.emit("steps")


func clear_step(step: int) -> void:
	if step < 0:
		return
	cur_pattern()["notes"][step] = null
	apply_patterns()
	changed.emit("steps")
	changed.emit("knobs")


func clear_pattern(what: String = "all") -> void:
	var pat := cur_pattern()
	var e := Song.empty_pattern()
	if what == "all" or what == "drums":
		pat["drums"] = e["drums"]
	if what == "all" or what == "drums":
		pat["makers"] = e["makers"]
	if what == "all" or what == "notes":
		pat["notes"] = e["notes"]
	if what == "all" or what == "fam":
		_remember_fam()
		pat["fam"]["v"] = e["fam"]["v"]
		pat["fam"]["k"] = e["fam"]["k"]
		pat["fam"]["makers"] = e["fam"]["makers"]
		held_steps.clear()
		apply_fam()
		changed.emit("fam")
	apply_patterns()
	changed.emit("steps")


func set_pattern_run(what: String, on: bool) -> void:
	song[what] = on
	apply_patterns()
	changed.emit("pattern")


# =============================================================== transport

func toggle_play() -> void:
	if engine.playing or engine.count_in_left > 0:
		engine.stop_transport()
	else:
		engine.play()
	changed.emit("transport")


func stop() -> void:
	engine.stop_transport()
	changed.emit("transport")


## Show the map of a song, or put it away ({}).
func show_map(m: Dictionary) -> void:
	song_map = m
	changed.emit("map")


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
	engine.rec_track = int(song["track"])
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
	engine.set_loop(on, int(song["loop_start"]), int(song["loop_bars"]))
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
	toast.emit("Last take removed." if ok else "Nothing to undo.")
	changed.emit("tape")


func erase_track(t: int) -> void:
	engine.tape_erase(t)
	toast.emit("Track %d erased. Undo brings it back." % (t + 1))
	changed.emit("tape")


func tape_overview(t: int, from: int, to: int, cols: int) -> PackedFloat32Array:
	return engine.tape_overview(t, from, to, cols)


## Take the recorded FX pads off the tape. Undo brings them back.
func clear_fx_lane() -> void:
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
	engine.set_sample(copy)
	changed.emit("sample")


func sample_snapshot() -> PackedFloat32Array:
	return engine.get_sample()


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
	Files.write_float_mono("user://autosave_sample.wav", _sample_without_guard())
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


func _sample_without_guard() -> PackedFloat32Array:
	return engine.get_sample()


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
	Files.write_float_mono(dir + "/sample.wav", _sample_without_guard())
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
	var smp := Files.read_float_mono(dir + "/sample.wav")
	if smp.size() > 64:
		set_sample(smp)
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
		new_project()
		toast.emit("Your own project is safe: it was saved as \"%s\"." % keep)
	song["lesson"] = true


## Has anything been made that would be a pity to lose?
func _has_work() -> bool:
	if project_name != "untitled":
		return true
	for t in Cfg.TRACKS:
		if engine.tape_has(t):
			return true
	var plain := Song.repair(JSON.parse_string(JSON.stringify(Song.new_song())))
	var now := Song.repair(JSON.parse_string(JSON.stringify(song)))
	for key in ["patterns", "slots", "kit"]:
		if JSON.stringify(plain[key]) != JSON.stringify(now[key]):
			return true
	return false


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
		"sample.wav": Files.wav_from_floats(_sample_without_guard()),
	}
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
			OS.shell_show_in_file_manager(path)
	return path


## Open a project somebody sent. It joins the saved projects under its own name.
func open_project_file(path: String) -> bool:
	var names: PackedStringArray = ["song.json", "sample.wav"]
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


func delete_project(project: String) -> void:
	var dir := project_dir(project)
	if not DirAccess.dir_exists_absolute(dir):
		return
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)
	DirAccess.remove_absolute(dir)


func new_project() -> void:
	engine.stop_transport()
	release_all()
	engine.tape_clear()
	engine.set_sample(make_default_sample())
	song = Song.new_song()
	project_name = "untitled"
	mode = "synth"
	page = 0
	sel_step = -1
	apply_song()
	engine.rewind()
	changed.emit("mode")
	changed.emit("knobs")
	changed.emit("tape")
	toast.emit("New project.")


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
func export_length(laps: int) -> int:
	if bool(song["loop_on"]):
		return (engine.loop_b - engine.loop_a) * maxi(laps, 1)
	var end_pos: int = engine.tape_end()
	if end_pos <= 0:
		end_pos = int(engine.samples_per_step() * Cfg.STEPS * 4.0)
	return end_pos


## Render the song to a 16-bit stereo WAV file. Returns the path, or "".
func export_wav(path: String = "", laps: int = 4) -> String:
	if busy != "":
		return ""
	if path == "":
		var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
		path = export_folder().path_join("%s-%s.wav" % [project_name, stamp])
	busy = "Exporting"
	progress = 0.0
	release_all()
	await get_tree().process_frame
	var use_loop := bool(song["loop_on"])
	var body := export_length(laps)
	var tail := Cfg.SR * 3
	var n := Cfg.BLOCK
	@warning_ignore("integer_division")
	var blocks := (body + tail) / n
	@warning_ignore("integer_division")
	var body_blocks := body / n
	var pcm := PackedByteArray()
	engine.export_begin(engine.loop_a if use_loop else 0, use_loop)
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
			progress = float(done) / blocks
			await get_tree().process_frame
			started = Time.get_ticks_msec()
	engine.export_end()
	var err := Files.write_pcm16_stereo(path, pcm)
	busy = ""
	if err != OK:
		toast.emit("Could not write the file.")
		return ""
	last_export = path
	toast.emit("Exported %s" % path.get_file())
	changed.emit("transport")
	return path
