extends RefCounted
## The conductor. Owns every sound-making part and renders the final audio
## one small block at a time, either live (on its own thread, feeding the
## sound card) or as fast as possible when exporting a song to a file.
##
## Signal flow for each block:
##
##   keys/pads ──► synth ─► effect ─┐
##                 drums ───────────┼─► "live" sound ──► tape (when recording)
##   sequencer ──► synth ─► effect ─┘         │
##                                            ▼
##                    tape tracks ──► mix ──► Space reverb ──► speakers / file
##
## Anything that touches the engine from the main thread takes `lock` first.

const Cfg = preload("res://core/config.gd")
const Tables = preload("res://core/audio/wavetables.gd")
const Synth = preload("res://core/audio/synth.gd")
const Drums = preload("res://core/audio/drums.gd")
const Fx = preload("res://core/audio/fx.gd")
const Reverb = preload("res://core/audio/reverb.gd")
const Tape = preload("res://core/audio/tape.gd")

const SR := Cfg.SR
const N := Cfg.BLOCK
const SCOPE_SIZE := 1024

var lock := Mutex.new()
var tables: Tables
var synth: Synth
var drums: Drums
var fx: Array[Fx] = []
var reverb: Reverb
var tape: Tape

# ---- transport
var playing := false
var recording := false
var pos := 0
var bpm := 100.0
var swing := 0.0
var loop_on := true
var loop_start_bar := 0
var loop_bars := 4
var loop_a := 0
var loop_b := 0
var rec_track := 0
var metronome := true
var count_in_beats := 4
var count_in_left := 0
## How much earlier hand-played sound is written to tape, to cancel out the
## delay between pressing a key and hearing it. Always a multiple of N.
var comp := 0

# ---- patterns
var patterns: Array = []
var pattern := 0
var queued_pattern := -1
var drum_on := true
var seq_on := true
var cur_step := -1

# ---- master
var master := 0.8
var space := 0.25

# ---- things the display reads
var out_peak := 0.0
var scope := PackedFloat32Array()
var notices: Array[String] = []
## Share of real time spent rendering (1.0 would mean it cannot keep up).
var cpu_load := 0.0
var underruns := 0

# ---- real-time plumbing
var offline := false
var target_fill := 1280
var _playback: AudioStreamGeneratorPlayback
var _thread: Thread
var _run := false
var _capacity := 0

var _bp := PackedFloat32Array()
var _bs := PackedFloat32Array()
var _tl := PackedFloat32Array()
var _tr := PackedFloat32Array()
var _mono := PackedFloat32Array()
var _out := PackedVector2Array()
var _click_lo := PackedFloat32Array()
var _click_hi := PackedFloat32Array()
var _click: PackedFloat32Array
var _click_pos := -1
var _next_k := 0
var _offs: Array = []
var _ci_elapsed := 0
var _take_had_seq := false
## Samples still to record in this take (one lap of the loop), or -1 for no limit.
var _take_left := -1
var _take_had_drum := false
var _idle_blocks := 0


func _init() -> void:
	tables = Tables.new()
	tables.build_classic()
	synth = Synth.new(tables)
	drums = Drums.new()
	fx = [Fx.new(), Fx.new()]
	reverb = Reverb.new()
	tape = Tape.new()
	for a: PackedFloat32Array in [_bp, _bs, _tl, _tr, _mono]:
		a.resize(N)
		a.fill(0.0)
	_out.resize(N)
	_out.fill(Vector2.ZERO)
	scope.resize(SCOPE_SIZE)
	scope.fill(0.0)
	_click_lo = _make_click(1100.0)
	_click_hi = _make_click(1650.0)
	_click = _click_lo
	for i in Cfg.PATTERNS:
		patterns.append(empty_pattern())
	set_tempo(bpm)


static func empty_pattern() -> Dictionary:
	var d: Array = []
	for i in Cfg.DRUMS:
		var row := PackedInt32Array()
		row.resize(Cfg.STEPS)
		row.fill(0)
		d.append(row)
	var notes: Array = []
	notes.resize(Cfg.STEPS)
	return {"drums": d, "notes": notes}


static func _make_click(freq: float) -> PackedFloat32Array:
	var c := PackedFloat32Array()
	var n := int(SR * 0.03)
	c.resize(n)
	for i in n:
		c[i] = sin(TAU * freq * i / SR) * exp(-float(i) / (SR * 0.006)) * 0.5
	return c


# ------------------------------------------ the same words the fast engine uses
# (core/audio/native_engine.gd). FAM and the FX rack only exist there.

const FULL := false
var fam_on := false
var kick_on := false
var fam_step := -1
var kick_step := -1
var room: float:
	get: return reverb.size
	set(v): reverb.size = v
var sample_len: int:
	get: return synth.sample_len
var drum_flash: PackedFloat32Array:
	get: return drums.flash
	set(v): drums.flash = v
var tape_peak: PackedFloat32Array:
	get: return tape.peak
	set(v): tape.peak = v


func refresh() -> void:
	pass


func take_notices() -> PackedStringArray:
	if notices.is_empty():
		return PackedStringArray()
	lock.lock()
	var list := PackedStringArray(notices)
	notices.clear()
	lock.unlock()
	return list


func all_off(origin: int = -1) -> void:
	lock.lock()
	synth.all_off(origin)
	lock.unlock()


func set_patch(e: int, k: PackedFloat32Array, env: PackedFloat32Array, mot: PackedFloat32Array, type: int, fxp: PackedFloat32Array) -> void:
	lock.lock()
	synth.set_engine(e)
	for f in fx:
		f.set_type(type)
	lock.unlock()
	set_patch_knobs(k, env, mot, fxp)


func set_patch_knobs(k: PackedFloat32Array, env: PackedFloat32Array, mot: PackedFloat32Array, fxp: PackedFloat32Array) -> void:
	lock.lock()
	synth.set_sound(k)
	synth.set_env(env)
	synth.set_motion(mot)
	for f in fx:
		f.set_params(fxp)
	lock.unlock()


func set_drum(d: int, p: PackedFloat32Array) -> void:
	var hit := Drums.render_hit(d, p)
	lock.lock()
	drums.set_params(d, p, hit)
	lock.unlock()


func set_sample(data: PackedFloat32Array) -> void:
	lock.lock()
	synth.set_sample(data)
	lock.unlock()


func get_sample() -> PackedFloat32Array:
	lock.lock()
	var s := synth.sample.slice(0, synth.sample_len)
	lock.unlock()
	return s


func set_mix(t: int, level: float, pan: float, mute: bool) -> void:
	lock.lock()
	tape.level[t] = level
	tape.pan[t] = pan
	tape.mute[t] = int(mute)
	lock.unlock()


func set_patterns(list: Array) -> void:
	lock.lock()
	patterns = list
	lock.unlock()


func tape_version(t: int) -> int:
	return tape.version[t]


func tape_has(t: int) -> bool:
	lock.lock()
	var yes := tape.has_audio(t)
	lock.unlock()
	return yes


func tape_end() -> int:
	lock.lock()
	var at := tape.end_sample()
	lock.unlock()
	return at


func tape_samples(t: int) -> PackedFloat32Array:
	lock.lock()
	var data := tape.track_samples(t)
	lock.unlock()
	return data


func set_tape_samples(t: int, data: PackedFloat32Array) -> void:
	lock.lock()
	tape.set_track_samples(t, data)
	lock.unlock()


func tape_overview(t: int, from: int, to: int, cols: int) -> PackedFloat32Array:
	lock.lock()
	var o := tape.overview(t, from, to, cols)
	lock.unlock()
	return o


func tape_undo() -> bool:
	lock.lock()
	var ok := tape.undo()
	lock.unlock()
	return ok


func tape_erase(t: int) -> void:
	lock.lock()
	tape.erase_track(t)
	lock.unlock()


func tape_clear() -> void:
	lock.lock()
	tape.clear_all()
	lock.unlock()


func scope_snapshot() -> PackedFloat32Array:
	lock.lock()
	var s := scope
	lock.unlock()
	return s


func wave_table(which: int, band: int = 0) -> PackedFloat32Array:
	if which >= 4:
		return tables.sine
	return tables.sets[["tri", "saw", "square", "pulse"][which]][band]


func pipes_table() -> PackedFloat32Array:
	lock.lock()
	var t := synth._pipes_table
	lock.unlock()
	return t


func export_song_over() -> void:
	playing = false
	synth.all_off(-1)


func export_pcm(blocks: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(blocks * N * 4)
	var o := 0
	for b in blocks:
		for v in export_block():
			out.encode_s16(o, int(clampf(v.x, -1.0, 1.0) * 32767.0))
			out.encode_s16(o + 2, int(clampf(v.y, -1.0, 1.0) * 32767.0))
			o += 4
	return out


# nothing to do here without the fast engine
func fam_note_on(_n: int, _v: float, _u: float) -> void: pass
func fam_note_off(_n: int) -> void: pass
func fam_kick(_v: float, _s: float, _a: bool = false) -> void: pass
func fx_hold(_bits: int) -> void: pass
func set_fam_steps(_i: int, _numbers: PackedFloat32Array) -> void: pass
func set_fam_sound(_i: int, _numbers: PackedFloat32Array) -> void: pass
func set_rack(_knobs: PackedFloat32Array) -> void: pass
func set_finishers(_bits: int) -> void: pass
func loudness(_i: int, _kick: bool, _note: int = 48) -> PackedFloat32Array: return PackedFloat32Array([0.5, 0.2, 0.1, 0.0])
func set_fx_lane(_pairs: PackedFloat32Array) -> void: pass
func clear_fx() -> void: pass
func fx_now() -> int: return 0
func fx_used() -> bool: return false
func fx_version() -> int: return 0
func fx_view(_from: int, _to: int, cols: int) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	o.resize(cols)
	return o
func fx_lane() -> PackedFloat32Array: return PackedFloat32Array()
func fam_wave(_t: int, n: int) -> PackedFloat32Array: return fx_view(0, 0, n)
func kick_picture(_i: int, n: int) -> PackedFloat32Array: return fx_view(0, 0, n)
func open_fast_output() -> bool: return false
func close_fast_output() -> void: pass
func fast_output_info(_what: int) -> float: return 0.0


# ------------------------------------------------------------- real time

func start(playback: AudioStreamGeneratorPlayback, use_thread: bool) -> void:
	_playback = playback
	_capacity = playback.get_frames_available()
	_run = true
	if use_thread:
		_thread = Thread.new()
		_thread.start(_thread_main, Thread.PRIORITY_HIGH)


func stop() -> void:
	_run = false
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


## Let go of the sound card connection (call after stop(), when quitting).
func release_output() -> void:
	_playback = null


func is_threaded() -> bool:
	return _thread != null


func _thread_main() -> void:
	while _run:
		if not _fill_once(target_fill):
			OS.delay_usec(1000)


## Without a thread, call this every frame from the main loop instead.
func pump(fill: int) -> void:
	var guard := 0
	while _run and guard < 64 and _fill_once(fill):
		guard += 1


func _fill_once(fill: int) -> bool:
	if offline or _playback == null:
		return false
	var avail := _playback.get_frames_available()
	if _capacity - avail >= fill or avail < N:
		return false
	var t0 := Time.get_ticks_usec()
	lock.lock()
	_render_block()
	lock.unlock()
	_playback.push_buffer(_out)
	var spent := float(Time.get_ticks_usec() - t0) / (1000000.0 * N / SR)
	cpu_load += (spent - cpu_load) * 0.02
	return true


func queued_frames() -> int:
	if _playback == null:
		return 0
	return _capacity - _playback.get_frames_available()


# -------------------------------------------------------------- transport

func samples_per_step() -> float:
	return SR * 15.0 / bpm


func set_tempo(value: float) -> void:
	lock.lock()
	bpm = clampf(value, 40.0, 240.0)
	fx[0].bpm = bpm
	fx[1].bpm = bpm
	_update_loop()
	_resync()
	lock.unlock()


func set_loop(on: bool, start_bar: int, bars: int) -> void:
	lock.lock()
	loop_on = on
	loop_start_bar = maxi(start_bar, 0)
	loop_bars = clampi(bars, 1, 64)
	_update_loop()
	if loop_on and (pos < loop_a or pos >= loop_b):
		pos = loop_a
		_resync()
	lock.unlock()


func _floor_block(x: float) -> int:
	return int(floor(x / N)) * N


func _update_loop() -> void:
	var bar := samples_per_step() * Cfg.STEPS
	loop_a = _floor_block(loop_start_bar * bar)
	loop_b = _floor_block((loop_start_bar + loop_bars) * bar)
	loop_b = mini(loop_b, _floor_block(tape.max_samples))
	if loop_b <= loop_a:
		loop_b = loop_a + N * 8


func play() -> void:
	lock.lock()
	if not playing and count_in_left <= 0:
		if loop_on and (pos < loop_a or pos >= loop_b):
			pos = loop_a
		_resync()
		playing = true
	lock.unlock()


func stop_transport() -> void:
	lock.lock()
	if recording:
		_finish_take(false)
	if not playing and count_in_left <= 0:
		# pressing stop while stopped rewinds
		pos = loop_a if loop_on else 0
	playing = false
	count_in_left = 0
	synth.all_off(1)
	_offs.clear()
	cur_step = -1
	lock.unlock()


func rewind() -> void:
	seek(loop_a if loop_on else 0)


func seek(sample: int) -> void:
	lock.lock()
	pos = clampi(_floor_block(sample), 0, _floor_block(tape.max_samples) - N)
	synth.all_off(1)
	_offs.clear()
	_resync()
	lock.unlock()


func toggle_record() -> void:
	lock.lock()
	if recording:
		_finish_take(false)
	elif count_in_left > 0:
		count_in_left = 0
	elif playing:
		_begin_take()
	else:
		if loop_on and (pos < loop_a or pos >= loop_b):
			pos = loop_a
		if count_in_beats > 0:
			count_in_left = _floor_block(count_in_beats * samples_per_step() * 4.0)
			_ci_elapsed = 0
		else:
			_resync()
			playing = true
			_begin_take()
	lock.unlock()


func _begin_take() -> void:
	tape.begin_take(rec_track)
	recording = true
	_take_left = (loop_b - loop_a) if loop_on else -1
	_take_had_seq = false
	_take_had_drum = false


func _finish_take(lap_done: bool) -> void:
	recording = false
	tape.end_take()
	notices.append("take_done")
	if lap_done:
		# The pattern is on tape now; mute the live copy so it is not heard twice.
		if _take_had_drum and drum_on:
			drum_on = false
			notices.append("drums_printed")
		if _take_had_seq and seq_on:
			seq_on = false
			synth.all_off(1)
			_offs.clear()
			notices.append("seq_printed")


func _resync() -> void:
	var sps := samples_per_step()
	var k := int(floor(pos / sps))
	while _step_time(k, sps) < pos:
		k += 1
	_next_k = k


func _step_time(k: int, sps: float) -> float:
	return k * sps + (swing * sps * 0.5 if (k & 1) == 1 else 0.0)


## Tape position as [bar, beat, step] counted from 1.
func position_bbs() -> Array:
	var sps := samples_per_step()
	var k := int(floor(pos / sps))
	@warning_ignore("integer_division")
	return [k / 16 + 1, (k % 16) / 4 + 1, k % 4 + 1]


# ------------------------------------------------------------ live input

func note_on(note: int, vel: float) -> void:
	lock.lock()
	synth.note_on(note, vel, 0)
	lock.unlock()


func note_off(note: int) -> void:
	lock.lock()
	synth.note_off(note, 0)
	lock.unlock()


func drum_hit(d: int, vel: float) -> void:
	lock.lock()
	drums.trigger(d, vel, 0)
	lock.unlock()


func panic() -> void:
	lock.lock()
	synth.panic()
	drums.panic()
	_offs.clear()
	lock.unlock()


# ---------------------------------------------------------------- render

func _render_block() -> void:
	var n := N
	_bp.fill(0.0)
	_bs.fill(0.0)
	var click := -1
	var counting := count_in_left > 0

	if counting:
		var spb := samples_per_step() * 4.0
		if _ci_elapsed == 0 or int((_ci_elapsed + n) / spb) > int(_ci_elapsed / spb):
			click = 1 if _ci_elapsed == 0 else 0
		_ci_elapsed += n
		count_in_left -= n
		if count_in_left <= 0:
			count_in_left = 0
			_resync()
			playing = true
			_begin_take()
	elif playing:
		click = _sequence(n)

	var act := synth.render(_bp, _bs, n)
	var act_p := fx[0].process(_bp, n, (act & 1) != 0)
	var act_s := fx[1].process(_bs, n, (act & 2) != 0)
	var dact := drums.render(_bp, _bs, n)
	act_p = act_p or (dact & 1) != 0
	act_s = act_s or (dact & 2) != 0

	_tl.fill(0.0)
	_tr.fill(0.0)
	var tape_on := false
	if playing:
		tape_on = tape.read_block(pos, _tl, _tr, n)
		if recording:
			if act_s:
				tape.write_block(rec_track, pos, _bs, n)
			if act_p:
				var wp := pos - comp
				if loop_on and wp < loop_a:
					wp += loop_b - loop_a
				tape.write_block(rec_track, wp, _bp, n)
			# with the loop on, a take is exactly one lap long, wherever it started
			if _take_left > 0:
				_take_left -= n
				if _take_left <= 0:
					_finish_take(true)

	var live := act_p or act_s
	if click >= 0 and (metronome or counting):
		_click = _click_hi if click == 1 else _click_lo
		_click_pos = 0

	if live or tape_on or _click_pos >= 0:
		_idle_blocks = 0
	else:
		_idle_blocks += 1

	if _idle_blocks > 2600:
		# nothing has sounded for a while and the reverb tail is long gone
		_out.fill(Vector2.ZERO)
		out_peak *= 0.9
	else:
		_mix_down(n, live, tape_on)

	if playing:
		pos += n
		if loop_on:
			if pos >= loop_b:
				var length := loop_b - loop_a
				pos = loop_a
				for o in _offs:
					o[0] -= length
				_resync()
		elif pos + n >= tape.max_samples:
			if recording:
				_finish_take(false)
			playing = false
			synth.all_off(1)
			_offs.clear()
			notices.append("tape_end")


func _mix_down(n: int, live: bool, tape_on: bool) -> void:
	var left := _tl
	var right := _tr
	var mono := _mono
	if live:
		var bp := _bp
		var bs := _bs
		for i in n:
			var m := bp[i] + bs[i]
			var l := left[i] + m
			var r := right[i] + m
			left[i] = l
			right[i] = r
			mono[i] = (l + r) * 0.5
	elif tape_on:
		for i in n:
			mono[i] = (left[i] + right[i]) * 0.5
	else:
		mono.fill(0.0)
	reverb.process(mono, left, right, n, pow(space, 1.5), live or tape_on)
	if _click_pos >= 0:
		var c := _click
		var count := mini(n, c.size() - _click_pos)
		var cp := _click_pos
		for i in count:
			var s := c[cp + i]
			left[i] += s
			right[i] += s
		_click_pos = cp + count if cp + count < c.size() else -1
	var g := master * master * 1.25
	var pk := 0.0
	var out := _out
	for i in n:
		var l := left[i] * g
		var r := right[i] * g
		# gentle limiter: untouched below 0.8, squeezed smoothly above
		if l > 0.8:
			l = 0.8 + 0.2 * tanh((l - 0.8) * 5.0)
		elif l < -0.8:
			l = -0.8 - 0.2 * tanh((-l - 0.8) * 5.0)
		if r > 0.8:
			r = 0.8 + 0.2 * tanh((r - 0.8) * 5.0)
		elif r < -0.8:
			r = -0.8 - 0.2 * tanh((-r - 0.8) * 5.0)
		out[i] = Vector2(l, r)
		if l > pk:
			pk = l
	out_peak = maxf(out_peak * 0.97, pk)
	scope = scope.slice(n)
	scope.append_array(mono)


## Fire every pattern step that starts inside this block. Returns the kind of
## metronome click to play (-1 none, 0 beat, 1 first beat of the bar).
func _sequence(n: int) -> int:
	var sps := samples_per_step()
	var end := pos + n
	var click := -1
	while true:
		var k := _next_k
		var t := _step_time(k, sps)
		if t >= end:
			break
		var step := posmod(k, Cfg.STEPS)
		if step == 0 and queued_pattern >= 0:
			pattern = queued_pattern
			queued_pattern = -1
			notices.append("pattern_changed")
		cur_step = step
		if (k & 3) == 0:
			click = 1 if step == 0 else 0
		var pat: Dictionary = patterns[pattern]
		if drum_on:
			var rows: Array = pat["drums"]
			for d in Cfg.DRUMS:
				var row: PackedInt32Array = rows[d]
				var v := row[step]
				if v > 0:
					drums.trigger(d, 0.72 if v == 1 else 1.0, 1)
					_take_had_drum = true
		if seq_on:
			var st = pat["notes"][step]
			if st != null:
				var notes: PackedInt32Array = st["n"]
				var off_at := pos + int(float(st["len"]) * sps * 0.92)
				for note in notes:
					for j in range(_offs.size() - 1, -1, -1):
						if _offs[j][1] == note:
							_offs.remove_at(j)
					synth.note_on(note, float(st["vel"]), 1)
					_offs.append([off_at, note])
				if notes.size() > 0:
					_take_had_seq = true
		_next_k = k + 1
	var i := 0
	while i < _offs.size():
		if _offs[i][0] < end:
			synth.note_off(_offs[i][1], 1)
			_offs.remove_at(i)
		else:
			i += 1
	return click


# ------------------------------------------------------- offline (export)

var _saved := {}

## Freeze the live engine and get ready to render from `from` as fast as the
## computer can go. Call export_block() repeatedly, then export_end().
func export_begin(from: int, use_loop: bool) -> void:
	lock.lock()
	offline = true
	_saved = {
		"playing": playing, "recording": recording, "pos": pos, "loop_on": loop_on,
		"metronome": metronome, "drum_on": drum_on, "seq_on": seq_on,
	}
	if recording:
		_finish_take(false)
	synth.panic()
	drums.panic()
	_offs.clear()
	count_in_left = 0
	metronome = false
	loop_on = use_loop
	pos = _floor_block(from)
	_resync()
	playing = true
	_idle_blocks = 0
	lock.unlock()


func export_block() -> PackedVector2Array:
	_render_block()
	return _out


func export_end() -> void:
	lock.lock()
	synth.panic()
	drums.panic()
	_offs.clear()
	playing = false
	recording = false
	pos = _saved.get("pos", 0)
	loop_on = _saved.get("loop_on", true)
	metronome = _saved.get("metronome", true)
	drum_on = _saved.get("drum_on", true)
	seq_on = _saved.get("seq_on", true)
	cur_step = -1
	_resync()
	offline = false
	lock.unlock()
