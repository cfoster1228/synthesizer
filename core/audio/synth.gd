extends RefCounted
## The melodic synthesizer: a handful of voices, each playing one note with
## the current sound engine.
##
## Everything here runs on the audio thread, one small block of samples at a
## time. The loops inside the _render_* functions run once per sample per
## voice, so they are written with local variables and nothing fancy.

const Cfg = preload("res://core/config.gd")
const Tables = preload("res://core/audio/wavetables.gd")

const SR := float(Cfg.SR)
const TSIZE := 2048.0
const VOICE_GAIN := 0.32

enum { E_SAWMILL, E_GLASS, E_STRING, E_PIPES, E_SAMPLER, E_DRAW }
enum { ST_IDLE, ST_ATTACK, ST_DECAY, ST_SUSTAIN, ST_RELEASE }

const FM_RATIOS: PackedFloat32Array = [0.5, 1.0, 1.5, 2.0, 3.0, 3.5, 4.0, 5.0, 7.0, 9.0]
const STRING_LEN := 4096


class Voice:
	var active := false
	var gate := false
	var note := 60
	var origin := 0  # 0 = played by hand, 1 = played by the sequencer
	var vel := 1.0
	var born := 0
	var freq := 440.0
	var freq_cur := 440.0
	var stage := 0
	var env := 0.0
	var ph := 0.0
	var ph2 := 0.0
	var ph3 := 0.0
	var ic1 := 0.0
	var ic2 := 0.0
	var menv := 1.0
	var life := 0
	# plucked string state
	var dl := PackedFloat32Array()
	var dl2 := PackedFloat32Array()
	var r := 0
	var r2 := 0
	var s_prev := 0.0
	var s_apx := 0.0
	var s_apy := 0.0
	var t_prev := 0.0
	var t_apx := 0.0
	var t_apy := 0.0
	# sampler state
	var spos := 0.0


var tables: Tables
var voices: Array[Voice] = []
var clock := 0

# --- the current sound (set from the main thread while holding the engine lock)
var engine: int = E_SAWMILL
var k: PackedFloat32Array = [0.4, 0.3, 0.7, 0.2, 0.3, 0.0, 0.0, 0.0]
var env_knobs: PackedFloat32Array = [0.02, 0.3, 0.7, 0.3]
var mot: PackedFloat32Array = [0.5, 0.0, 0.0, 0.0]
var volume := 1.0

# derived from the knobs
var _att_inc := 0.01
var _dec_coef := 0.99
var _sus := 0.7
var _rel_coef := 0.99
var _lfo_ph := 0.0
var _lfo_inc := 0.0
var _lfo := 0.0
var _glide_coef := 0.0
var _last_freq := 0.0
var _pipes_table := PackedFloat32Array()
var _draw_bands: Array = []

# sampler
var sample := PackedFloat32Array()
var sample_len := 0

var _rng := RandomNumberGenerator.new()


func _init(p_tables: Tables) -> void:
	tables = p_tables
	for i in Cfg.VOICES:
		var v := Voice.new()
		v.dl.resize(STRING_LEN)
		v.dl.fill(0.0)
		v.dl2.resize(STRING_LEN)
		v.dl2.fill(0.0)
		voices.append(v)
	_rng.seed = 12345
	_pipes_table = tables.build_additive(PackedFloat32Array([0.0, 0.3, 1.0, 0.0, 0.5, 0.0, 0.2]))
	_draw_bands = tables.sets.get("saw", [])
	update_derived()


# ---------------------------------------------------------------- settings

func set_engine(e: int) -> void:
	if e != engine:
		engine = e
		for v in voices:
			v.active = false
			v.gate = false
	update_derived()


func set_sound(values: PackedFloat32Array) -> void:
	for i in mini(values.size(), k.size()):
		k[i] = values[i]
	update_derived()


func set_env(values: PackedFloat32Array) -> void:
	for i in 4:
		env_knobs[i] = values[i]
	update_derived()


func set_motion(values: PackedFloat32Array) -> void:
	for i in 4:
		mot[i] = values[i]
	update_derived()


func set_sample(data: PackedFloat32Array) -> void:
	for v in voices:
		if engine == E_SAMPLER:
			v.active = false
	sample = data.duplicate()
	sample_len = sample.size()
	# one guard sample so interpolation can read one past the end
	sample.append(0.0)


func set_draw_bands(bands: Array) -> void:
	_draw_bands = bands


static func knob_time(x: float, lo: float, hi: float) -> float:
	# Knobs feel right when time grows exponentially along their travel.
	return lo * pow(hi / lo, clampf(x, 0.0, 1.0))


func update_derived() -> void:
	var n := float(Cfg.BLOCK)
	var att := knob_time(env_knobs[0], 0.002, 3.0)
	var dec := knob_time(env_knobs[1], 0.02, 5.0)
	var rel := knob_time(env_knobs[3], 0.02, 6.0)
	_att_inc = n / (att * SR)
	_dec_coef = exp(-4.0 * n / (dec * SR))
	_rel_coef = exp(-5.0 * n / (rel * SR))
	_sus = clampf(env_knobs[2], 0.0, 1.0)
	var rate := knob_time(mot[0], 0.1, 14.0)
	_lfo_inc = TAU * rate * n / SR
	var glide := mot[3]
	_glide_coef = 0.0 if glide < 0.01 else exp(-n / (knob_time(glide, 0.01, 1.5) * SR * 0.3))
	if engine == E_PIPES:
		_pipes_table = tables.build_additive(PackedFloat32Array([0.0, k[0], k[1], 0.0, k[2], 0.0, k[3]]))


# ------------------------------------------------------------------- notes

func note_on(note: int, vel: float, origin: int) -> void:
	var v := _pick_voice(note, origin)
	var f := 440.0 * pow(2.0, (note - 69) / 12.0)
	v.note = note
	v.origin = origin
	v.vel = clampf(vel, 0.05, 1.0)
	v.freq = f
	v.freq_cur = f if (_glide_coef <= 0.0 or _last_freq <= 0.0) else _last_freq
	_last_freq = f
	v.gate = true
	v.stage = ST_ATTACK
	v.born = clock
	v.menv = 1.0
	if not v.active:
		v.env = 0.0
		v.ph = 0.0
		v.ph2 = _rng.randf() * TSIZE
		v.ph3 = 0.0
		v.ic1 = 0.0
		v.ic2 = 0.0
	v.active = true
	match engine:
		E_STRING:
			_pluck(v)
		E_SAMPLER:
			v.spos = k[0] * maxf(sample_len - 64, 0)
			v.env = 0.0
		E_GLASS:
			v.ph = 0.0
			v.ph2 = 0.0
			v.ph3 = 0.0


func note_off(note: int, origin: int) -> void:
	for v in voices:
		if v.active and v.gate and v.note == note and v.origin == origin:
			v.gate = false
			v.stage = ST_RELEASE


func all_off(origin: int = -1) -> void:
	for v in voices:
		if v.active and (origin < 0 or v.origin == origin):
			v.gate = false
			v.stage = ST_RELEASE


func panic() -> void:
	for v in voices:
		v.active = false
		v.gate = false
		v.env = 0.0


func held_notes() -> PackedInt32Array:
	var out := PackedInt32Array()
	for v in voices:
		if v.active and v.gate:
			out.append(v.note)
	return out


func _pick_voice(note: int, origin: int) -> Voice:
	# Same note again: reuse its voice. Otherwise a free one, otherwise the
	# quietest released voice, otherwise the oldest.
	var free_v: Voice = null
	var quiet: Voice = null
	var oldest: Voice = voices[0]
	for v in voices:
		if v.active and v.note == note and v.origin == origin:
			return v
		if not v.active:
			if free_v == null:
				free_v = v
		else:
			if not v.gate and (quiet == null or v.env < quiet.env):
				quiet = v
			if v.born < oldest.born:
				oldest = v
	if free_v != null:
		return free_v
	if quiet != null:
		return quiet
	return oldest


## Work out the delay-line length and tuning filter for a string at
## frequency f with damping b. Returns [length, allpass coefficient].
func _string_tuning(f: float, b: float) -> Array:
	var w := TAU * f / SR
	var period := SR / f
	# the damping filter itself delays the loop a little; allow for it
	var d_fir := atan2(b * sin(w), (1.0 - b) + b * cos(w)) / w
	var rest := period - d_fir
	var length := clampi(int(floor(rest - 0.1)), 2, STRING_LEN - 2)
	var delta := clampf(rest - length, 0.05, 1.6)
	var c := sin((1.0 - delta) * w * 0.5) / sin((1.0 + delta) * w * 0.5)
	return [length, c]


func _string_damping() -> float:
	return 0.5 * pow(1.0 - clampf(k[0], 0.0, 1.0), 1.5)


func _pluck(v: Voice) -> void:
	# Fill the string with a burst of noise. A soft pick is duller noise.
	var length: int = _string_tuning(v.freq, _string_damping())[0]
	var hard := 0.06 + 0.94 * k[2] * k[2]
	var lp := 0.0
	var dl := v.dl
	var dl2 := v.dl2
	var mean := 0.0
	for i in length:
		lp += hard * ((_rng.randf() * 2.0 - 1.0) - lp)
		dl[i] = lp
		mean += lp
	# remove any constant offset so the string does not thump, then set loudness
	mean /= length
	var peak := 0.0001
	for i in length:
		dl[i] -= mean
		peak = maxf(peak, absf(dl[i]))
	var g := v.vel / peak
	for i in length:
		dl[i] *= g
	if k[3] > 0.01:
		var length2: int = _string_tuning(v.freq * 1.004, _string_damping())[0]
		for i in length2:
			dl2[i] = dl[i % length]
	v.r = 0
	v.r2 = 0
	v.s_prev = 0.0
	v.s_apx = 0.0
	v.s_apy = 0.0
	v.t_prev = 0.0
	v.t_apx = 0.0
	v.t_apy = 0.0
	v.env = 1.0
	v.stage = ST_SUSTAIN
	var t60 := knob_time(k[1], 0.25, 10.0)
	v.life = int(t60 * SR * 1.6)


# ------------------------------------------------------------------ render

## Add this block of synth sound into out_played / out_seq (mono).
## Returns bit 1 if hand-played voices sounded, bit 2 if sequenced ones did.
func render(out_played: PackedFloat32Array, out_seq: PackedFloat32Array, n: int) -> int:
	var act := 0
	clock += 1
	_lfo_ph += _lfo_inc
	if _lfo_ph > TAU:
		_lfo_ph -= TAU
	_lfo = sin(_lfo_ph)
	for v in voices:
		if not v.active:
			continue
		var out := out_seq if v.origin == 1 else out_played
		act |= 2 if v.origin == 1 else 1
		# glide and vibrato
		if _glide_coef > 0.0:
			v.freq_cur = v.freq + (v.freq_cur - v.freq) * _glide_coef
		else:
			v.freq_cur = v.freq
		var f := v.freq_cur * (1.0 + _lfo * mot[1] * mot[1] * 0.06)
		var e0 := v.env
		var e1 := _advance_env(v)
		match engine:
			E_SAWMILL:
				_render_sawmill(v, out, n, f, e0, e1)
			E_GLASS:
				_render_glass(v, out, n, f, e0, e1)
			E_STRING:
				_render_string(v, out, n, e0, e1)
			E_PIPES:
				_render_table(v, out, n, f * 0.5, e0, e1, _pipes_table)
			E_SAMPLER:
				_render_sampler(v, out, n, e0, e1)
			E_DRAW:
				if _draw_bands.size() > 0:
					_render_table(v, out, n, f, e0, e1, _draw_bands[Tables.band_for(f)])
		v.env = e1
		if v.stage == ST_IDLE:
			v.active = false
	return act


func _advance_env(v: Voice) -> float:
	var e := v.env
	if engine == E_STRING:
		# A string rings on its own; the envelope only damps it on release.
		if v.stage == ST_RELEASE:
			e *= _rel_coef
			if e < 0.0005:
				e = 0.0
				v.stage = ST_IDLE
		else:
			v.life -= Cfg.BLOCK
			if v.life <= 0:
				v.stage = ST_RELEASE
		return e
	match v.stage:
		ST_ATTACK:
			e += _att_inc
			if e >= 1.0:
				e = 1.0
				v.stage = ST_DECAY
		ST_DECAY:
			e = _sus + (e - _sus) * _dec_coef
			if absf(e - _sus) < 0.001:
				e = _sus
				v.stage = ST_SUSTAIN
		ST_SUSTAIN:
			e = _sus
			if _sus <= 0.0005:
				v.stage = ST_IDLE
		ST_RELEASE:
			e *= _rel_coef
			if e < 0.0005:
				e = 0.0
				v.stage = ST_IDLE
	return e


func _render_sawmill(v: Voice, out: PackedFloat32Array, n: int, f: float, e0: float, e1: float) -> void:
	# knobs: 0 Shape  1 Fat  2 Cutoff  3 Reso  4 Snap  5 Sub  6 Noise  7 Drive
	var x := clampf(k[0], 0.0, 1.0) * 3.0
	var seg := mini(int(x), 2)
	var mix := x - seg
	var names: PackedStringArray = ["tri", "saw", "square", "pulse"]
	var fat := k[1]
	var det := fat * 0.012
	var band := Tables.band_for(f * (1.0 + det))
	var ta: PackedFloat32Array = tables.sets[names[seg]][band]
	var tb: PackedFloat32Array = tables.sets[names[seg + 1]][band]
	var sine: PackedFloat32Array = tables.sine
	var inc := f * (1.0 - det) * TSIZE / SR
	var inc2 := f * (1.0 + det) * TSIZE / SR
	var inc3 := f * 0.5 * TSIZE / SR
	var lvl2 := clampf(fat * 5.0, 0.0, 1.0) * 0.8
	var sub := k[5]
	var noise := k[6] * 0.6
	var drive := 1.0 + k[7] * 7.0
	var full := lvl2 > 0.0 or sub > 0.0 or noise > 0.0 or k[7] > 0.0
	var norm := 1.0 / (1.0 + lvl2 * 0.6 + sub * 0.5)

	# filter: cutoff follows the key a little, the envelope (Snap) and the LFO (Wobble)
	var emid := (e0 + e1) * 0.5
	var fc := 40.0 * pow(2.0, k[2] * 9.0)
	fc *= pow(f / 261.6, 0.4)
	fc *= pow(2.0, k[4] * 6.0 * emid + _lfo * mot[2] * 2.5)
	fc = clampf(fc, 30.0, SR * 0.45)
	var g := tan(PI * fc / SR)
	var kq := 2.0 - 1.9 * clampf(k[3], 0.0, 1.0)
	var a1 := 1.0 / (1.0 + g * (g + kq))
	var a2 := g * a1
	var a3 := g * a2

	var ph := v.ph
	var ph2 := v.ph2
	var ph3 := v.ph3
	var ic1 := v.ic1
	var ic2 := v.ic2
	var gain := VOICE_GAIN * v.vel * volume * norm
	var e := e0 * gain
	var de := (e1 * gain - e) / n
	if full:
		for i in n:
			ph += inc
			if ph >= 2048.0:
				ph -= 2048.0
			ph2 += inc2
			if ph2 >= 2048.0:
				ph2 -= 2048.0
			ph3 += inc3
			if ph3 >= 2048.0:
				ph3 -= 2048.0
			var ia := int(ph)
			var ib := int(ph2)
			var s := ta[ia]
			s += (tb[ia] - s) * mix
			var s2 := ta[ib]
			s2 += (tb[ib] - s2) * mix
			s += s2 * lvl2 + sine[int(ph3)] * sub + (randf() - 0.5) * noise
			s *= drive
			s = s / (1.0 + absf(s) * (drive - 1.0) * 0.25)
			var v3 := s - ic2
			var v1 := a1 * ic1 + a2 * v3
			var v2 := ic2 + a2 * ic1 + a3 * v3
			ic1 = 2.0 * v1 - ic1
			ic2 = 2.0 * v2 - ic2
			e += de
			out[i] += v2 * e
	else:
		for i in n:
			ph += inc
			if ph >= 2048.0:
				ph -= 2048.0
			var ia := int(ph)
			var s := ta[ia]
			s += (tb[ia] - s) * mix
			var v3 := s - ic2
			var v1 := a1 * ic1 + a2 * v3
			var v2 := ic2 + a2 * ic1 + a3 * v3
			ic1 = 2.0 * v1 - ic1
			ic2 = 2.0 * v2 - ic2
			e += de
			out[i] += v2 * e
	v.ph = ph
	v.ph2 = ph2
	v.ph3 = ph3
	# keep the filter memory from drifting into denormal numbers
	v.ic1 = ic1 if absf(ic1) > 1e-20 else 0.0
	v.ic2 = ic2 if absf(ic2) > 1e-20 else 0.0


func _render_glass(v: Voice, out: PackedFloat32Array, n: int, f: float, e0: float, e1: float) -> void:
	# knobs: 0 Ratio  1 Depth  2 Fade  3 Shimmer
	# One sine wave (the modulator) wobbles the pitch of another (the carrier)
	# so fast that it changes the tone instead of sounding like vibrato.
	var ratio := FM_RATIOS[clampi(int(k[0] * FM_RATIOS.size()), 0, FM_RATIOS.size() - 1)]
	var fade := k[2]
	var m0 := v.menv
	var m1 := m0
	if fade < 0.97:
		m1 = m0 * exp(-4.0 * n / (knob_time(fade, 0.04, 6.0) * SR))
	v.menv = m1
	var key_scale := minf(1.0, sqrt(700.0 / f))
	var depth := k[1] * k[1] * 9.0 * key_scale * (0.4 + 0.6 * v.vel)
	depth *= 1.0 + _lfo * mot[2] * 0.6
	var idx := depth * m0
	var didx := (depth * m1 - idx) / n
	var cinc := TAU * f / SR
	var minc := cinc * ratio
	var shim := k[3]
	var cinc2 := cinc * (1.0 + shim * 0.006)
	var cp := v.ph
	var mp := v.ph2
	var cp2 := v.ph3
	var gain := VOICE_GAIN * v.vel * volume * (0.75 if shim <= 0.01 else 0.5)
	var e := e0 * gain
	var de := (e1 * gain - e) / n
	if shim > 0.01:
		for i in n:
			mp += minc
			if mp > TAU:
				mp -= TAU
			cp += cinc
			if cp > TAU:
				cp -= TAU
			cp2 += cinc2
			if cp2 > TAU:
				cp2 -= TAU
			idx += didx
			var m := idx * sin(mp)
			e += de
			out[i] += (sin(cp + m) + sin(cp2 + m)) * e
	else:
		for i in n:
			mp += minc
			if mp > TAU:
				mp -= TAU
			cp += cinc
			if cp > TAU:
				cp -= TAU
			idx += didx
			e += de
			out[i] += sin(cp + idx * sin(mp)) * e
	v.ph = cp
	v.ph2 = mp
	v.ph3 = cp2


func _render_string(v: Voice, out: PackedFloat32Array, n: int, e0: float, e1: float) -> void:
	# knobs: 0 Bright  1 Sustain  2 Pick  3 Twin
	# A short loop of memory is read and written round and round. Each trip a
	# little brightness is lost, just like a real string settling down.
	var f := v.freq
	var b := _string_damping()
	var tune := _string_tuning(f, b)
	var length: int = tune[0]
	var c: float = tune[1]
	var t60 := knob_time(k[1], 0.25, 10.0)
	var fb := exp(-6.9 / (f * t60))
	var gain := VOICE_GAIN * volume * 0.9
	var twin := k[3]
	var e := e0 * gain
	var de := (e1 * gain - e) / n
	var dl := v.dl
	var r := v.r
	if r >= length:
		r = 0
	var prev := v.s_prev
	var apx := v.s_apx
	var apy := v.s_apy
	for i in n:
		var y0 := dl[r]
		var d := y0 + (prev - y0) * b
		prev = y0
		var ap := c * (d - apy) + apx
		apx = d
		apy = ap
		dl[r] = ap * fb
		r += 1
		if r >= length:
			r = 0
		e += de
		out[i] += ap * e
	v.r = r
	v.s_prev = prev
	v.s_apx = apx
	v.s_apy = apy if absf(apy) > 1e-20 else 0.0
	if twin > 0.01:
		var tune2 := _string_tuning(f * 1.004, b)
		var length2: int = tune2[0]
		var c2: float = tune2[1]
		var dl2 := v.dl2
		var r2 := v.r2
		if r2 >= length2:
			r2 = 0
		prev = v.t_prev
		apx = v.t_apx
		apy = v.t_apy
		e = e0 * gain * twin
		de = (e1 * gain * twin - e) / n
		for i in n:
			var y0 := dl2[r2]
			var d := y0 + (prev - y0) * b
			prev = y0
			var ap := c2 * (d - apy) + apx
			apx = d
			apy = ap
			dl2[r2] = ap * fb
			r2 += 1
			if r2 >= length2:
				r2 = 0
			e += de
			out[i] += ap * e
		v.r2 = r2
		v.t_prev = prev
		v.t_apx = apx
		v.t_apy = apy if absf(apy) > 1e-20 else 0.0


func _render_table(v: Voice, out: PackedFloat32Array, n: int, f: float, e0: float, e1: float, table: PackedFloat32Array) -> void:
	var inc := f * TSIZE / SR
	var ph := v.ph
	var trem := 1.0 + _lfo * mot[2] * 0.5
	var gain := VOICE_GAIN * v.vel * volume * trem
	var e := e0 * gain
	var de := (e1 * gain - e) / n
	for i in n:
		ph += inc
		if ph >= 2048.0:
			ph -= 2048.0
		e += de
		out[i] += table[int(ph)] * e
	v.ph = ph


func _render_sampler(v: Voice, out: PackedFloat32Array, n: int, e0: float, e1: float) -> void:
	# knobs: 0 Start  1 Length  2 Tune  3 Loop
	if sample_len < 64:
		v.stage = ST_IDLE
		return
	var start := k[0] * (sample_len - 64)
	var end_pos := minf(start + maxf(k[1], 0.01) * (sample_len - start), sample_len - 1.0)
	end_pos = maxf(end_pos, start + 32.0)
	var tune := roundf((k[2] - 0.5) * 24.0)
	var rate := pow(2.0, (v.note - 60 + tune) / 12.0) * (v.freq_cur / v.freq)
	rate *= 1.0 + _lfo * mot[1] * mot[1] * 0.06
	var looping := k[3] > 0.5
	var pos := v.spos
	var gain := VOICE_GAIN * v.vel * volume * 1.3
	var e := e0 * gain
	var de := (e1 * gain - e) / n
	var smp := sample
	var i := 0
	while i < n:
		if pos >= end_pos:
			if looping:
				pos = start + fmod(pos - start, end_pos - start)
			else:
				v.stage = ST_IDLE
				break
		var count := mini(n - i, int((end_pos - pos) / rate) + 1)
		for j in count:
			var idx := int(pos)
			var s := smp[idx]
			s += (smp[idx + 1] - s) * (pos - idx)
			pos += rate
			e += de
			out[i + j] += s * e
		i += count
	v.spos = pos
