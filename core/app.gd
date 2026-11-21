extends Node
## The hub of the instrument. It is loaded automatically at start-up and is
## reachable from any script as `App`.
##
## It holds the current project (`song`), owns the audio engine, turns key
## presses into notes, and tells the interface and the lessons what happened
## through signals.

const Cfg = preload("res://core/config.gd")
const AudioEngine = preload("res://core/audio/engine.gd")
const Synth = preload("res://core/audio/synth.gd")
const Drums = preload("res://core/audio/drums.gd")
const Fx = preload("res://core/audio/fx.gd")
const Song = preload("res://core/song.gd")
const Theory = preload("res://core/music/theory.gd")
const Files = preload("res://core/files.gd")
const Mods = preload("res://core/mods.gd")

signal note_played(note: int, vel: float)
signal note_released(note: int)
signal drum_played(index: int)
signal step_reached(step: int)
## Something changed; `what` says which part so displays can refresh:
## mode, page, knobs, slot, pattern, steps, scale, transport, tape, mix,
## song, theme, mods, select, sample
signal changed(what: String)
signal knob_moved(index: int, value: float)
## Things the engine reports: take_done, drums_printed, seq_printed, tape_end
signal notice(kind: String)
signal toast(text: String)
## Ask the screen to show the visual (true) or the working screen (false).
@warning_ignore("unused_signal")
signal request_view(on: bool)

const MODES: PackedStringArray = ["synth", "drum", "seq", "tape", "mix"]
const MODE_TITLES := {"synth": "SYNTH", "drum": "DRUM", "seq": "SEQ", "tape": "TAPE", "mix": "MIX"}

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

var engine: AudioEngine
var song: Dictionary = {}
var mods: Mods
var mode := "synth"
var page := 0
var sel_drum := 0
var sel_step := -1
var sel_knob := 0
var settings := {
	"threaded": true, "buffer": 1280, "latency_trim_ms": 0.0,
	"theme": "dusk", "visual": "", "lessons_done": {}, "key_labels": true,
}
var colors: Dictionary = {}
## Set by lessons: {"keys": [midi notes], "controls": [names]} to light up.
var hint: Dictionary = {}
## Non-empty while a long job (export, save) is running; shown as an overlay.
var busy := ""
var progress := 0.0
var project_name := "untitled"
var last_export := ""

var _player: AudioStreamPlayer
var _held: Dictionary = {}
var _count: Dictionary = {}
var _last_step := -1
var _step_open := false
var _mic_player: AudioStreamPlayer
var _mic_capture: AudioEffectCapture
var _mic_data := PackedFloat32Array()
var mic_recording := false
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
	engine = AudioEngine.new()
	engine.target_fill = int(settings["buffer"])
	mods = Mods.new(self)
	mods.scan()
	set_theme(String(settings["theme"]))
	song = Song.new_song()
	var auto = Files.read_json("user://autosave.json")
	if auto is Dictionary and auto.has("slots"):
		song = Song.repair(auto)
		project_name = String(song.get("name", "untitled"))
	engine.lock.lock()
	engine.synth.set_sample(make_default_sample())
	engine.lock.unlock()
	if FileAccess.file_exists("user://autosave_sample.wav"):
		var smp := Files.read_float_mono("user://autosave_sample.wav")
		if smp.size() > 64:
			set_sample(smp)
	for t in Cfg.TRACKS:
		var path := "user://autosave_track%d.wav" % (t + 1)
		if FileAccess.file_exists(path):
			engine.tape.set_track_samples(t, Files.read_float_mono(path))
	_tape_saved = Array(engine.tape.version)
	apply_song()
	_start_audio()


func _start_audio() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = Cfg.SR
	gen.buffer_length = 0.2
	_player = AudioStreamPlayer.new()
	_player.stream = gen
	add_child(_player)
	_player.play()
	var pb := _player.get_stream_playback() as AudioStreamGeneratorPlayback
	engine.start(pb, bool(settings["threaded"]))
	update_latency()


## Work out how far to shift hand-played recordings so they line up.
func update_latency() -> void:
	var seconds := float(engine.target_fill) / Cfg.SR + AudioServer.get_output_latency() + 0.012
	seconds += float(settings["latency_trim_ms"]) / 1000.0
	var blocks := int(round(maxf(seconds, 0.0) * Cfg.SR / Cfg.BLOCK))
	engine.lock.lock()
	engine.comp = blocks * Cfg.BLOCK
	engine.lock.unlock()


func _exit_tree() -> void:
	if engine != null:
		engine.stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		shutdown()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		autosave()


## Save what should be remembered, stop the audio cleanly, then quit.
func shutdown(exit_code: int = 0) -> void:
	if _quitting:
		return
	_quitting = true
	autosave()
	engine.stop()
	engine.release_output()
	_player.stop()
	# give the sound card thread a moment to let go before the program ends
	await get_tree().create_timer(0.2).timeout
	get_tree().quit(exit_code)


func _process(_dt: float) -> void:
	if engine == null or _quitting:
		return
	if not engine.is_threaded():
		engine.pump(maxi(engine.target_fill, 2400))
	if not engine.notices.is_empty():
		engine.lock.lock()
		var list := engine.notices.duplicate()
		engine.notices.clear()
		engine.lock.unlock()
		for kind in list:
			_on_notice(kind)
	var step := engine.cur_step
	if step != _last_step:
		_last_step = step
		if step >= 0:
			step_reached.emit(step)
	if mic_recording:
		_mic_poll()
	_watch_dropouts()
	# keep the tape safe on disk while nothing is happening, in case of a crash
	var now := Time.get_ticks_msec()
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
	if skips > _skips_seen + 2 and engine.target_fill < 4096 and engine.cpu_load < 0.7:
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


## Push the whole project into the audio engine.
func apply_song() -> void:
	apply_patch()
	for d in Cfg.DRUMS:
		apply_drum(d)
	apply_patterns()
	apply_mix()
	engine.set_tempo(float(song["bpm"]))
	engine.set_loop(bool(song["loop_on"]), int(song["loop_start"]), int(song["loop_bars"]))
	engine.lock.lock()
	engine.swing = float(song["swing"])
	engine.metronome = bool(song["metronome"])
	engine.count_in_beats = 4 if bool(song["count_in"]) else 0
	engine.rec_track = int(song["track"])
	engine.lock.unlock()
	changed.emit("song")


static func _floats(a: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for x in a:
		out.append(float(x))
	return out


func apply_patch() -> void:
	var s := slot()
	var idx := Song.engine_index(String(s["engine"]))
	engine.lock.lock()
	engine.synth.set_engine(idx)
	engine.synth.set_sound(_floats(s["k"]))
	engine.synth.set_env(_floats(s["env"]))
	engine.synth.set_motion(_floats(s["mot"]))
	for f in engine.fx:
		f.set_type(int(s["fx"]))
		f.set_params(_floats(s["fxp"]))
	engine.lock.unlock()


func apply_drum(d: int) -> void:
	var p := _floats(song["kit"][d])
	var hit := Drums.render_hit(d, p)
	engine.lock.lock()
	engine.drums.set_params(d, p, hit)
	engine.lock.unlock()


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
	engine.lock.lock()
	engine.patterns = list
	engine.pattern = int(song["pattern"])
	engine.drum_on = bool(song["drum_on"])
	engine.seq_on = bool(song["seq_on"])
	if not engine.seq_on:
		engine.synth.all_off(1)
	engine.lock.unlock()


func apply_mix() -> void:
	engine.lock.lock()
	for t in Cfg.TRACKS:
		engine.tape.level[t] = float(song["levels"][t])
		engine.tape.pan[t] = float(song["pans"][t])
		engine.tape.mute[t] = int(song["mutes"][t])
	engine.master = float(song["master"])
	engine.space = float(song["space"])
	engine.reverb.size = float(song["room"])
	engine.lock.unlock()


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


func sounding_notes() -> Array:
	var out := _count.keys()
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
	engine.lock.lock()
	var s := engine.scope
	engine.lock.unlock()
	return s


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
		"seq":
			set_pattern(i)
		"tape", "mix":
			if i < Cfg.TRACKS:
				set_track(i)


# ============================================================ mode & pages

func set_mode(m: String) -> void:
	if not MODES.has(m) or m == mode:
		return
	mode = m
	page = 0
	sel_step = -1
	_step_open = false
	changed.emit("mode")
	changed.emit("knobs")


func pages() -> PackedStringArray:
	match mode:
		"synth":
			var out: PackedStringArray = ["SOUND"]
			if (engine_info()["knobs"] as Array).size() > 4:
				out.append("MORE")
			out.append_array(PackedStringArray(["ENVELOPE", "MOTION", "EFFECT"]))
			return out
		"drum":
			return PackedStringArray(["DRUM", "GROOVE"])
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
	match pg:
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
		return "centre"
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
	match pg:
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
				engine.lock.lock()
				engine.swing = v * 0.66
				engine.lock.unlock()
			elif i == 1:
				set_tempo(40.0 + roundf(v * 200.0))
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
	engine.lock.lock()
	engine.synth.set_sound(_floats(s["k"]))
	engine.synth.set_env(_floats(s["env"]))
	engine.synth.set_motion(_floats(s["mot"]))
	for f in engine.fx:
		f.set_params(_floats(s["fxp"]))
	engine.lock.unlock()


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
	changed.emit("scale")


func set_scale(scale_name: String) -> void:
	if Theory.SCALES.has(scale_name):
		song["scale"] = scale_name
		release_all()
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


# ================================================================ patterns

func set_pattern(i: int) -> void:
	i = clampi(i, 0, Cfg.PATTERNS - 1)
	song["pattern"] = i
	engine.lock.lock()
	if engine.playing:
		engine.queued_pattern = i
	else:
		engine.pattern = i
	engine.lock.unlock()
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
	if what == "all" or what == "notes":
		pat["notes"] = e["notes"]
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


func toggle_record() -> void:
	engine.lock.lock()
	engine.rec_track = int(song["track"])
	engine.lock.unlock()
	engine.toggle_record()
	changed.emit("transport")


func set_track(t: int) -> void:
	song["track"] = clampi(t, 0, Cfg.TRACKS - 1)
	engine.lock.lock()
	if not engine.recording:
		engine.rec_track = int(song["track"])
	engine.lock.unlock()
	changed.emit("tape")
	changed.emit("knobs")


func set_loop_on(on: bool) -> void:
	song["loop_on"] = on
	engine.set_loop(on, int(song["loop_start"]), int(song["loop_bars"]))
	changed.emit("tape")


func set_metronome(on: bool) -> void:
	song["metronome"] = on
	engine.lock.lock()
	engine.metronome = on
	engine.lock.unlock()
	changed.emit("transport")


func set_count_in(on: bool) -> void:
	song["count_in"] = on
	engine.lock.lock()
	engine.count_in_beats = 4 if on else 0
	engine.lock.unlock()
	changed.emit("transport")


func toggle_mute(t: int) -> void:
	song["mutes"][t] = 0 if int(song["mutes"][t]) != 0 else 1
	apply_mix()
	changed.emit("mix")


func undo_take() -> void:
	engine.lock.lock()
	var ok := engine.tape.undo()
	engine.lock.unlock()
	toast.emit("Last take removed." if ok else "Nothing to undo.")
	changed.emit("tape")


func erase_track(t: int) -> void:
	engine.lock.lock()
	engine.tape.erase_track(t)
	engine.lock.unlock()
	toast.emit("Track %d erased. Undo brings it back." % (t + 1))
	changed.emit("tape")


func tape_overview(t: int, from: int, to: int, cols: int) -> PackedFloat32Array:
	engine.lock.lock()
	var o := engine.tape.overview(t, from, to, cols)
	engine.lock.unlock()
	return o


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
	engine.lock.lock()
	engine.synth.set_sample(copy)
	engine.lock.unlock()
	changed.emit("sample")


func sample_snapshot() -> PackedFloat32Array:
	engine.lock.lock()
	var s := engine.synth.sample
	engine.lock.unlock()
	return s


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
	Files.write_json("user://autosave.json", song)
	Files.write_float_mono("user://autosave_sample.wav", _sample_without_guard())
	autosave_tape()
	save_settings()


## Write any tape track that has changed since it was last written.
func autosave_tape() -> void:
	for t in Cfg.TRACKS:
		engine.lock.lock()
		var version := engine.tape.version[t]
		var changed_now: bool = version != int(_tape_saved[t])
		var data := engine.tape.track_samples(t) if changed_now else PackedFloat32Array()
		engine.lock.unlock()
		if not changed_now:
			continue
		_tape_saved[t] = version
		var path := "user://autosave_track%d.wav" % (t + 1)
		if data.is_empty():
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		else:
			Files.write_float_mono(path, data)


func _sample_without_guard() -> PackedFloat32Array:
	engine.lock.lock()
	var s := engine.synth.sample.slice(0, engine.synth.sample_len)
	engine.lock.unlock()
	return s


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
	var dir := project_dir(project_name)
	DirAccess.make_dir_recursive_absolute(dir)
	busy = "Saving"
	progress = 0.0
	await get_tree().process_frame
	song["name"] = project_name
	var ok := Files.write_json(dir + "/song.json", song) == OK
	Files.write_float_mono(dir + "/sample.wav", _sample_without_guard())
	for t in Cfg.TRACKS:
		engine.lock.lock()
		var data := engine.tape.track_samples(t)
		engine.lock.unlock()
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
		engine.lock.lock()
		engine.tape.set_track_samples(t, samples)
		engine.lock.unlock()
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


func new_project() -> void:
	engine.stop_transport()
	release_all()
	engine.lock.lock()
	engine.tape.clear_all()
	engine.synth.set_sample(make_default_sample())
	engine.lock.unlock()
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


func export_folder() -> String:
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
	engine.lock.lock()
	var end_pos := engine.tape.end_sample()
	engine.lock.unlock()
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
	pcm.resize(blocks * n * 4)
	engine.export_begin(engine.loop_a if use_loop else 0, use_loop)
	var o := 0
	var started := Time.get_ticks_msec()
	for b in blocks:
		if b == body_blocks:
			# the song is over: stop the transport but let echoes and reverb ring out
			engine.playing = false
			engine.synth.all_off(-1)
		var frames := engine.export_block()
		for i in n:
			var v := frames[i]
			pcm.encode_s16(o, int(clampf(v.x, -1.0, 1.0) * 32767.0))
			pcm.encode_s16(o + 2, int(clampf(v.y, -1.0, 1.0) * 32767.0))
			o += 4
		if Time.get_ticks_msec() - started > 30:
			progress = float(b) / blocks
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
