extends RefCounted
## Other instruments: keyboards and knob boxes that speak MIDI can play
## Sprocket (on a computer), and any pattern or song can be written to a MIDI
## file that other music programs open.

const Cfg = preload("res://core/config.gd")
const Patterns = preload("res://core/patterns.gd")
const Chain = preload("res://core/chain.gd")
const Fam = preload("res://core/fam.gd")
const Drums = preload("res://core/audio/drums.gd")

## The notes drum machines have agreed on, for our eight pads.
const DRUM_NOTES: PackedInt32Array = [36, 38, 42, 46, 39, 45, 37, 56]
const ALSO := {35: 0, 40: 1, 44: 2, 57: 7, 49: 7, 51: 7, 41: 5, 43: 5, 47: 5, 48: 5, 50: 5, 70: 6, 54: 6, 75: 6}
const PPQ := 480

var app
var devices: PackedStringArray = []
var last := ""


func _init(p_app) -> void:
	app = p_app


## Godot can listen to MIDI on Windows, macOS and Linux, not on phones.
func start() -> void:
	if app.headless or OS.get_name() in ["Android", "iOS", "Web"]:
		return
	OS.open_midi_inputs()
	devices = OS.get_connected_midi_inputs()


func event(ev: InputEventMIDI) -> void:
	var note := int(ev.pitch)
	match ev.message:
		MIDI_MESSAGE_NOTE_ON when ev.velocity > 0:
			var vel := clampf(ev.velocity / 127.0, 0.05, 1.0)
			var pad := pad_for(note, int(ev.channel))
			last = "note"
			if pad >= 0:
				app.select_drum(pad)
				app.hit_drum(pad, vel)
			else:
				app.press("midi%d" % note, note, vel)
		MIDI_MESSAGE_NOTE_ON, MIDI_MESSAGE_NOTE_OFF:
			app.release("midi%d" % note)
		MIDI_MESSAGE_CONTROL_CHANGE:
			var i := knob_for(int(ev.controller_number))
			if i >= 0:
				last = "knob"
				app.set_knob(i, ev.controller_value / 127.0)
		MIDI_MESSAGE_START, MIDI_MESSAGE_CONTINUE:
			if not app.engine.playing:
				app.toggle_play()
		MIDI_MESSAGE_STOP:
			app.stop()


## Drum notes come on channel 10 (9 when counting from zero), or from any
## channel while DRUM is open.
func pad_for(note: int, channel: int) -> int:
	if channel != 9 and app.mode != "drum":
		return -1
	var pad := DRUM_NOTES.find(note)
	if pad < 0:
		pad = int(ALSO.get(note, -1))
	if pad < 0 and app.mode == "drum":
		pad = posmod(note, 8)
	return pad


## The first four knobs that are turned become the four knobs on the screen.
func knob_for(controller: int) -> int:
	var map: Array = app.settings.get("midi_knobs", [])
	var i := map.find(float(controller))
	if i < 0:
		i = map.find(controller)
	if i < 0 and map.size() < 4 and controller < 120:
		map.append(controller)
		app.settings["midi_knobs"] = map
		i = map.size() - 1
		app.toast.emit("That knob now turns number %d on the screen." % (i + 1))
	return i


func forget_knobs() -> void:
	app.settings["midi_knobs"] = []


# ------------------------------------------------------------ writing a file

static func _number(v: int) -> PackedByteArray:
	var out := PackedByteArray([v & 0x7F])
	v >>= 7
	while v > 0:
		out.insert(0, (v & 0x7F) | 0x80)
		v >>= 7
	return out


static func _chunk(name: String, body: PackedByteArray) -> PackedByteArray:
	var out := name.to_ascii_buffer()
	for shift in [24, 16, 8, 0]:
		out.append((body.size() >> shift) & 0xFF)
	out.append_array(body)
	return out


## events: [[tick, order, bytes]]
static func _track(name: String, events: Array) -> PackedByteArray:
	var body := PackedByteArray([0, 0xFF, 0x03])
	body.append_array(_number(name.to_utf8_buffer().size()))
	body.append_array(name.to_utf8_buffer())
	events.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var at := 0
	for e in events:
		body.append_array(_number(int(e[0]) - at))
		at = int(e[0])
		body.append_array(PackedByteArray(e[2]))
	body.append_array(PackedByteArray([0, 0xFF, 0x2F, 0]))
	return _chunk("MTrk", body)


static func _plays(cond: int, round: int) -> bool:
	const WHICH: PackedInt32Array = [1, 1, 2, 1, 2, 3, 1, 2, 3, 4]
	const OF: PackedInt32Array = [1, 2, 2, 3, 3, 3, 4, 4, 4, 4]
	if cond >= 10:
		return round % 2 == 0
	return cond <= 0 or round % OF[cond] == WHICH[cond] - 1


## The whole song, or the current pattern repeated for `bars` bars.
func file(whole_song: bool, bars: int = 4) -> PackedByteArray:
	var song: Dictionary = app.song
	var chain: Array = song["chain"] if whole_song else [Chain.section(int(song["pattern"]), bars)]
	var lists: Array = [[], [], [], [], [], [], []]      # drums, A-D, FAM, its kick
	var swing := float(song["swing"]) * 0.5 * PPQ / 4.0
	var put := func(list: Array, at: float, length: float, channel: int, note: int, vel: float) -> void:
		var n := clampi(note, 0, 127)
		list.append([roundi(at), 1, [0x90 | channel, n, clampi(roundi(vel * 127.0), 1, 127)]])
		list.append([roundi(at + maxf(length, 10.0)), 0, [0x80 | channel, n, 0]])
	var bar0 := 0
	for s in chain:
		var pat: Dictionary = song["patterns"][int(s["pat"])]
		var n := Patterns.steps(pat)
		var off: Array = s["off"]
		for k in int(s["bars"]) * Cfg.STEPS:
			var tick := PPQ / 4.0
			var at := (bar0 * Cfg.STEPS + k) * tick + (swing if k % 2 == 1 else 0.0)
			if bool(song["drum_on"]) and not off.has("drums"):
				for d in Cfg.DRUMS:
					var hit := int(pat["drums"][d][k % n])
					var x := Patterns.extras(pat, d, k % n)
					if hit == 0 or not _plays(int(x[1]), int(k / float(n))):
						continue
					var vel := float(x[2]) if float(x[2]) > 0.0 else (0.72 if hit == 1 else 1.0)
					for r in int(x[0]) + 1:
						put.call(lists[0], at + tick * r / (int(x[0]) + 1), tick * 0.5, 9, DRUM_NOTES[d], vel)
			for lane in Patterns.LANES:
				if not bool(song["seq_on"]) or off.has(["a", "b", "c", "d"][lane]):
					continue
				var many := int(pat["lens"][lane]) if int(pat["lens"][lane]) > 0 else n
				var st = Patterns.note_at(pat, lane, k % many)
				if st == null or not _plays(int(st.get("cond", 0)), int(k / float(many))):
					continue
				var hits := int(st.get("rat", 0)) + 1
				for r in hits:
					for note in st["n"]:
						var length := tick * 0.8 / hits if hits > 1 else float(st["len"]) * tick * (1.05 if int(st.get("slide", 0)) else 0.92)
						put.call(lists[1 + lane], at + tick * r / hits, length, lane, int(note), minf(float(st["vel"]) * (1.25 if int(st.get("accent", 0)) else 1.0), 1.0))
			var f: Dictionary = pat["fam"]
			for q in 2:
				var which: Dictionary = f[["v", "k"][q]]
				var i := k % int(which["len"])
				if not bool(song[["fam_on", "kick_on"][q]]) or off.has(["fam", "kick"][q]) or int(which["on"][i]) == 0:
					continue
				var note := Fam.degree_to_note(f, int(which["deg"][i]), int(song["key"]), String(song["scale"])) if q == 0 else 36
				put.call(lists[5 + q], at, tick, 4 if q == 0 else 9, note, float(which["vel"][i]))
		bar0 += int(s["bars"])
	var us := roundi(60000000.0 / float(song["bpm"]))
	var tracks: Array = [_track(app.project_name, [[0, 0, [0xFF, 0x51, 3, (us >> 16) & 0xFF, (us >> 8) & 0xFF, us & 0xFF]], [0, 0, [0xFF, 0x58, 4, 4, 2, 24, 8]]])]
	var names: Array = ["Drums"]
	for lane in Patterns.LANES:
		names.append("%s %s" % [Patterns.TRACK_NAMES[lane], song["slots"][int(song["tracks"][lane])]["name"]])
	names.append_array(["FAM", "FAM kick"])
	for i in lists.size():
		if not (lists[i] as Array).is_empty():
			tracks.append(_track(names[i], lists[i]))
	var out := _chunk("MThd", PackedByteArray([0, 1, 0, tracks.size(), PPQ >> 8, PPQ & 0xFF]))
	for tr in tracks:
		out.append_array(tr)
	return out
