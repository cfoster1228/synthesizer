extends SceneTree
## Offline checks of the sound engine. Run with:
##   godot --headless --path . --script res://tests/audio_test.gd -- /tmp/out
## Writes WAV files and a report.json into the folder for inspection.

const Cfg = preload("res://core/config.gd")
const AudioEngine = preload("res://core/audio/engine.gd")
const Files = preload("res://core/files.gd")
const Song = preload("res://core/song.gd")
const Theory = preload("res://core/music/theory.gd")
const Drums = preload("res://core/audio/drums.gd")

var out_dir := "/tmp/sprocket_test"
var report := {}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var t0 := Time.get_ticks_msec()
	var e := AudioEngine.new()
	report["engine_init_ms"] = Time.get_ticks_msec() - t0
	e.space = 0.0
	e.metronome = false
	e.loop_on = false
	_test_theory()
	_test_engines(e)
	_test_drums(e)
	_test_sequencer()
	_test_tape()
	_test_speed()
	Files.write_json(out_dir + "/report.json", report)
	print("REPORT ", JSON.stringify(report))
	quit()


func _render(e: AudioEngine, blocks: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(blocks * Cfg.BLOCK)
	var o := 0
	for b in blocks:
		var fr := e.export_block()
		for i in Cfg.BLOCK:
			out[o] = fr[i].x
			o += 1
	return out


func _test_theory() -> void:
	var t := {}
	t["c_major"] = Theory.scale_note_names(0, "major")
	t["a_minor"] = Theory.scale_note_names(9, "minor")
	t["snap_c#_in_c"] = Theory.snap(61, 0, "major")
	t["chord_on_d"] = Array(Theory.diatonic_chord(62, 0, "major", 3))
	t["chord_on_b"] = Array(Theory.diatonic_chord(71, 0, "major", 3))
	t["chord_on_g7"] = Array(Theory.diatonic_chord(67, 0, "major", 4))
	t["detect_ceg"] = Theory.detect_chord([60, 64, 67]).get("name", "?")
	t["detect_ace"] = Theory.detect_chord([57, 60, 64]).get("name", "?")
	t["detect_egc"] = Theory.detect_chord([52, 55, 60]).get("name", "?")
	t["detect_bdf"] = Theory.detect_chord([59, 62, 65]).get("name", "?")
	t["detect_gbdf"] = Theory.detect_chord([55, 59, 62, 65]).get("name", "?")
	t["roman_dm_in_c"] = Theory.roman(Theory.detect_chord([62, 65, 69]), 0, "major")
	t["roman_g_in_c"] = Theory.roman(Theory.detect_chord([55, 59, 62]), 0, "major")
	t["degree_7_c_major_oct4"] = Theory.degree_note(7, 0, "major", 4)
	t["degree_0_a_minor_oct4"] = Theory.degree_note(0, 9, "minor", 4)
	t["interval"] = Theory.detect_chord([60, 67]).get("name", "?")
	report["theory"] = t


func _test_engines(e: AudioEngine) -> void:
	var res := {}
	for idx in Song.ENGINES.size():
		var id: String = Song.ENGINES[idx]["id"]
		e.synth.set_engine(idx)
		var k := Song.default_engine_knobs(id)
		while k.size() < 8:
			k.append(0.0)
		e.synth.set_sound(PackedFloat32Array(k))
		e.synth.set_env(PackedFloat32Array([0.0, 0.5, 1.0, 0.2]))
		e.synth.set_motion(PackedFloat32Array([0.5, 0.0, 0.0, 0.0]))
		if id == "sampler":
			e.synth.set_sample(_default_sample())
		for note in [33, 57, 69, 81, 93]:
			e.synth.panic()
			e.synth.note_on(note, 0.8, 0)
			var blocks := int(1.5 * Cfg.SR / Cfg.BLOCK)
			var data := _render(e, blocks)
			e.synth.note_off(note, 0)
			var tail := _render(e, int(0.6 * Cfg.SR / Cfg.BLOCK))
			data.append_array(tail)
			Files.write_float_mono("%s/eng_%s_%d.wav" % [out_dir, id, note], data)
		res[id] = "ok"
	# presets, a C major chord each
	for i in Song.PRESETS.size():
		var p: Dictionary = Song.PRESETS[i]
		e.synth.set_engine(Song.engine_index(p["engine"]))
		var kk: Array = (p["k"] as Array).duplicate()
		while kk.size() < 8:
			kk.append(0.0)
		e.synth.set_sound(PackedFloat32Array(kk))
		e.synth.set_env(PackedFloat32Array(p["env"]))
		e.synth.set_motion(PackedFloat32Array(p["mot"]))
		for f in e.fx:
			f.set_type(int(p["fx"]))
			f.set_params(PackedFloat32Array(p["fxp"]))
		if p["engine"] == "sampler":
			e.synth.set_sample(_default_sample())
		e.synth.panic()
		e.space = 0.3
		for note in [48, 60, 64, 67]:
			e.synth.note_on(note, 0.8, 0)
		var data := _render(e, int(1.2 * Cfg.SR / Cfg.BLOCK))
		e.synth.all_off(0)
		data.append_array(_render(e, int(1.8 * Cfg.SR / Cfg.BLOCK)))
		Files.write_float_mono("%s/preset_%d.wav" % [out_dir, i], data)
	e.space = 0.0
	for f in e.fx:
		f.set_type(0)
	report["engines"] = res


func _default_sample() -> PackedFloat32Array:
	var app_script = load("res://core/app.gd")
	return app_script.make_default_sample()


func _test_drums(e: AudioEngine) -> void:
	var res := {}
	for d in Cfg.DRUMS:
		var hit := e.drums.hits[d]
		var peak := 0.0
		var bad := 0
		for i in hit.size():
			peak = maxf(peak, absf(hit[i]))
			if is_nan(hit[i]) or is_inf(hit[i]):
				bad += 1
		res[Drums.NAMES[d]] = {"len": hit.size(), "peak": peak, "bad": bad}
		Files.write_float_mono("%s/drum_%d.wav" % [out_dir, d], hit)
	report["drums"] = res


func _test_sequencer() -> void:
	var e := AudioEngine.new()
	e.space = 0.0
	e.metronome = false
	e.set_tempo(120.0)
	e.set_loop(true, 0, 1)
	var pat: Dictionary = e.patterns[0]
	for s in [0, 4, 8, 12]:
		pat["drums"][Drums.KICK][s] = 2
	for s in [2, 6, 10, 14]:
		pat["drums"][Drums.TICK][s] = 1
	pat["notes"][0] = {"n": PackedInt32Array([69]), "len": 2.0, "vel": 0.8}
	pat["notes"][8] = {"n": PackedInt32Array([72, 76]), "len": 4.0, "vel": 0.8}
	e.export_begin(0, true)
	# two bars at 120 bpm = 4 seconds
	var data := _render(e, int(4.0 * Cfg.SR / Cfg.BLOCK))
	e.export_end()
	Files.write_float_mono(out_dir + "/seq_120.wav", data)
	report["sequencer"] = {"loop_a": e.loop_a, "loop_b": e.loop_b, "sps": e.samples_per_step()}
	# swing
	var e2 := AudioEngine.new()
	e2.space = 0.0
	e2.metronome = false
	e2.set_tempo(120.0)
	e2.swing = 0.5
	for s in 16:
		e2.patterns[0]["drums"][Drums.TICK][s] = 1
	e2.export_begin(0, true)
	Files.write_float_mono(out_dir + "/seq_swing.wav", _render(e2, int(2.0 * Cfg.SR / Cfg.BLOCK)))
	e2.export_end()


func _test_tape() -> void:
	var res := {}
	var e := AudioEngine.new()
	e.space = 0.0
	e.metronome = false
	e.count_in_beats = 0
	e.comp = 0
	e.set_tempo(120.0)
	e.set_loop(true, 0, 1)
	for s in [0, 4, 8, 12]:
		e.patterns[0]["drums"][Drums.KICK][s] = 2
	for s in [4, 12]:
		e.patterns[0]["drums"][Drums.SNARE][s] = 1
	e.offline = true
	e.rec_track = 1
	e.toggle_record()
	res["recording_started"] = e.recording and e.playing
	@warning_ignore("integer_division")
	var lap_blocks := (e.loop_b - e.loop_a) / Cfg.BLOCK
	var lap1 := _render(e, lap_blocks)
	res["recording_after_lap"] = e.recording
	res["drum_on_after_lap"] = e.drum_on
	res["notices"] = Array(e.notices)
	res["track_has_audio"] = e.tape.has_audio(1)
	var lap2 := _render(e, lap_blocks)
	var diff := 0.0
	var energy := 0.0
	for i in lap1.size():
		diff += absf(lap1[i] - lap2[i])
		energy += absf(lap1[i])
	res["lap2_vs_lap1_error"] = diff / maxf(energy, 0.0001)
	Files.write_float_mono(out_dir + "/tape_lap1.wav", lap1)
	Files.write_float_mono(out_dir + "/tape_lap2.wav", lap2)
	# undo removes the take
	res["undo"] = e.tape.undo()
	res["audio_after_undo"] = e.tape.has_audio(1)
	# overdub: hand-played note with latency compensation
	e.comp = Cfg.BLOCK * 8
	e.drum_on = false
	e.rec_track = 0
	e.stop_transport()
	e.rewind()
	e.toggle_record()
	_render(e, 40)
	var hit_pos := e.pos
	e.synth.set_engine(1)
	e.synth.note_on(72, 1.0, 0)
	_render(e, 20)
	e.synth.note_off(72, 0)
	_render(e, lap_blocks)
	var trk := e.tape.track_samples(0)
	var first := -1
	for i in trk.size():
		if absf(trk[i]) > 0.001:
			first = i
			break
	res["played_at"] = hit_pos
	res["landed_at"] = first
	res["expected_at"] = hit_pos - e.comp
	# save / load round trip
	var path := out_dir + "/track_roundtrip.wav"
	Files.write_float_mono(path, trk)
	var back := Files.read_float_mono(path)
	res["roundtrip_same"] = back.size() == trk.size() and back.size() > 0 and absf(back[first + 50] - trk[first + 50]) < 1e-6
	e.tape.set_track_samples(2, back)
	res["reload_has_audio"] = e.tape.has_audio(2)
	res["end_sample"] = e.tape.end_sample()
	# punching in half-way round still records exactly one lap, wrapping past the loop end
	var e3 := AudioEngine.new()
	e3.space = 0.0
	e3.metronome = false
	e3.count_in_beats = 0
	e3.comp = 0
	e3.offline = true
	e3.set_tempo(120.0)
	e3.set_loop(true, 0, 1)
	for s in 16:
		e3.patterns[0]["drums"][Drums.TICK][s] = 1
	e3.play()
	@warning_ignore("integer_division")
	var half := lap_blocks / 2
	_render(e3, half)
	e3.rec_track = 0
	e3.toggle_record()
	_render(e3, lap_blocks - 1)
	res["midlap_still_recording_before_full_lap"] = e3.recording
	_render(e3, 1)
	res["midlap_stopped_after_exactly_one_lap"] = not e3.recording
	var t3 := e3.tape.track_samples(0)
	var early := 0.0
	var late := 0.0
	var mid := half * Cfg.BLOCK
	for i in range(0, mid, 7):
		early = maxf(early, absf(t3[i]))
	for i in range(mid, mini(t3.size(), e3.loop_b), 7):
		late = maxf(late, absf(t3[i]))
	res["midlap_audio_before_and_after_punch_point"] = early > 0.01 and late > 0.01
	report["tape"] = res


func _test_speed() -> void:
	var res := {}
	var e := AudioEngine.new()
	e.offline = true
	var blocks := int(float(Cfg.SR) / Cfg.BLOCK)
	for idx in 4:
		var id: String = Song.ENGINES[idx]["id"]
		e.synth.set_engine(idx)
		var k := [0.4, 0.4, 0.7, 0.2, 0.3, 0.3, 0.0, 0.2] if idx == 0 else [0.4, 0.5, 0.6, 0.5, 0, 0, 0, 0]
		e.synth.set_sound(PackedFloat32Array(k))
		e.synth.set_env(PackedFloat32Array([0.0, 0.5, 1.0, 0.2]))
		e.synth.panic()
		for i in 8:
			e.synth.note_on(48 + i * 3, 0.8, 0)
		for f in e.fx:
			f.set_type(1)
			f.set_params(PackedFloat32Array([0.5, 0.4, 0.5, 0.3]))
		e.space = 0.3
		var t := Time.get_ticks_usec()
		for b in blocks:
			e._render_block()
		res[id + "_8_voices_pct"] = (Time.get_ticks_usec() - t) / 10000.0
	e.synth.panic()
	e.synth.set_engine(0)
	e.synth.note_on(60, 0.8, 0)
	var t1 := Time.get_ticks_usec()
	for b in blocks:
		e._render_block()
	res["one_voice_pct"] = (Time.get_ticks_usec() - t1) / 10000.0
	e.synth.panic()
	e._idle_blocks = 5000
	for f in e.fx:
		f._tail = 0
	var t2 := Time.get_ticks_usec()
	for b in blocks:
		e._render_block()
	res["idle_pct"] = (Time.get_ticks_usec() - t2) / 10000.0
	res["cpu"] = OS.get_processor_name()
	report["speed"] = res
