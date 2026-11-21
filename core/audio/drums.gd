extends RefCounted
## The drum kit. Every drum is worked out from scratch (no recordings):
## sine waves that drop in pitch for the thumps, filtered noise for the
## sizzles. Each hit is rendered once into a little buffer when its knobs
## change, so playing it back costs almost nothing.

const Cfg = preload("res://core/config.gd")
const SR := float(Cfg.SR)

const NAMES: PackedStringArray = ["Kick", "Snare", "Hat", "Open Hat", "Clap", "Tom", "Tick", "Bell"]
const KNOBS: PackedStringArray = ["Tune", "Decay", "Tone", "Level"]
const DEFAULTS := [
	[0.5, 0.32, 0.4, 0.9], [0.5, 0.45, 0.55, 0.8], [0.5, 0.3, 0.5, 0.55], [0.5, 0.5, 0.5, 0.5],
	[0.5, 0.45, 0.5, 0.7], [0.45, 0.5, 0.3, 0.8], [0.5, 0.3, 0.5, 0.6], [0.5, 0.45, 0.5, 0.55],
]
enum { KICK, SNARE, HAT, OPEN_HAT, CLAP, TOM, TICK, BELL }

var params: Array[PackedFloat32Array] = []
var hits: Array[PackedFloat32Array] = []
# playback position per drum for each of the two chains (-1 = silent)
var _pos: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
var _gain: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
## Flashes for the display: set to 1 on a hit, faded by whoever draws it.
var flash := PackedFloat32Array()


func _init() -> void:
	for d in Cfg.DRUMS:
		params.append(PackedFloat32Array(DEFAULTS[d]))
		hits.append(render_hit(d, params[d]))
	for c in 2:
		_pos[c].resize(Cfg.DRUMS)
		_pos[c].fill(-1)
		_gain[c].resize(Cfg.DRUMS)
		_gain[c].fill(0.0)
	flash.resize(Cfg.DRUMS)
	flash.fill(0.0)


func set_params(d: int, p: PackedFloat32Array, new_hit: PackedFloat32Array) -> void:
	params[d] = p
	hits[d] = new_hit
	_pos[0][d] = -1
	_pos[1][d] = -1


func trigger(d: int, vel: float, origin: int) -> void:
	if d < 0 or d >= Cfg.DRUMS:
		return
	_pos[origin][d] = 0
	_gain[origin][d] = clampf(vel, 0.0, 1.0)
	flash[d] = 1.0
	if d == HAT:
		# a closed hat silences a ringing open hat, like a real hi-hat pedal
		_pos[0][OPEN_HAT] = -1
		_pos[1][OPEN_HAT] = -1


func panic() -> void:
	_pos[0].fill(-1)
	_pos[1].fill(-1)


## Returns bit 1 if hand-played drums sounded, bit 2 if sequenced ones did.
func render(out_played: PackedFloat32Array, out_seq: PackedFloat32Array, n: int) -> int:
	var any := 0
	for c in 2:
		var out := out_played if c == 0 else out_seq
		var pos := _pos[c]
		for d in Cfg.DRUMS:
			var p := pos[d]
			if p < 0:
				continue
			any |= 1 << c
			var hit := hits[d]
			var g := _gain[c][d]
			var count := mini(n, hit.size() - p)
			for i in count:
				out[i] += hit[p + i] * g
			p += count
			pos[d] = p if p < hit.size() else -1
	return any


# ------------------------------------------------------------ making hits

static func render_hit(d: int, p: PackedFloat32Array) -> PackedFloat32Array:
	var tune := pow(2.0, (p[0] - 0.5) * 2.0)
	var dec := p[1]
	var tone := p[2]
	var out := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + d
	match d:
		KICK:
			out = _kick(tune, dec, tone, rng)
		SNARE:
			out = _snare(tune, dec, tone, rng)
		HAT:
			out = _hat(tune, 0.018 + 0.09 * dec, tone, rng)
		OPEN_HAT:
			out = _hat(tune, 0.12 + 0.6 * dec, tone, rng)
		CLAP:
			out = _clap(tune, dec, tone, rng)
		TOM:
			out = _tom(tune, dec, tone, rng)
		TICK:
			out = _tick(tune, dec, tone, rng)
		_:
			out = _bell(tune, dec, tone)
	# same loudness for every drum, then the Level knob
	var peak := 0.0001
	for i in out.size():
		peak = maxf(peak, absf(out[i]))
	var g := 0.9 / peak * p[3] * p[3] * 0.85
	var n := out.size()
	var fade := mini(256, n)
	for i in n:
		out[i] *= g
	for i in fade:
		out[n - 1 - i] *= float(i) / fade
	return out


static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * SR))
	b.fill(0.0)
	return b


static func _kick(tune: float, dec: float, tone: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var tau := 0.07 + 0.4 * dec
	var out := _buf(tau * 5.0 + 0.05)
	# 55 Hz is low enough to thump and high enough for small speakers to hint at
	var f_end := 55.0 * tune
	var f_start := f_end * (3.0 + 6.0 * tone)
	var ph := 0.0
	for i in out.size():
		var t := i / SR
		var f := f_end + (f_start - f_end) * exp(-t / 0.03)
		ph += TAU * f / SR
		var s := sin(ph) * exp(-t / tau)
		if t < 0.004:
			s += (rng.randf() - 0.5) * tone * (1.0 - t / 0.004)
		# squashing the wave adds overtones, which is what laptop speakers can play
		out[i] = tanh(s * 2.2)
	return out


static func _snare(tune: float, dec: float, tone: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var tau := 0.06 + 0.28 * dec
	var out := _buf(tau * 5.0 + 0.05)
	var p1 := 0.0
	var p2 := 0.0
	var hp := 0.0
	var prev := 0.0
	var lpn := 0.0
	for i in out.size():
		var t := i / SR
		p1 += TAU * 185.0 * tune * (1.0 + 0.5 * exp(-t / 0.01)) / SR
		p2 += TAU * 331.0 * tune / SR
		var body := (sin(p1) + 0.5 * sin(p2)) * exp(-t / 0.085)
		var w := rng.randf() * 2.0 - 1.0
		# simple high-pass keeps the hiss, drops the rumble
		hp = 0.86 * (hp + w - prev)
		prev = w
		lpn += 0.55 * (hp - lpn)
		var noise := lpn * 1.4 * exp(-t / tau)
		out[i] = body * (1.0 - tone * 0.7) + noise * (0.35 + tone)
	return out


static func _hat(tune: float, tau: float, tone: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := _buf(tau * 6.0 + 0.03)
	# six clashing square waves make the metallic part
	var freqs: PackedFloat32Array = [205.3, 304.4, 369.6, 522.7, 540.0, 800.0]
	var ph := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var hp1 := 0.0
	var hp2 := 0.0
	var prev1 := 0.0
	var prev2 := 0.0
	var mult := 2.1 * tune
	var c := 0.6 + 0.3 * tone
	for i in out.size():
		var t := i / SR
		var m := 0.0
		for q in 6:
			ph[q] += freqs[q] * mult / SR
			if ph[q] >= 1.0:
				ph[q] -= 1.0
			m += 1.0 if ph[q] < 0.5 else -1.0
		var x := m / 6.0 + (rng.randf() - 0.5) * (0.6 + tone)
		hp1 = c * (hp1 + x - prev1)
		prev1 = x
		hp2 = c * (hp2 + hp1 - prev2)
		prev2 = hp1
		out[i] = hp2 * exp(-t / tau)
	return out


static func _clap(tune: float, dec: float, tone: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var tau := 0.05 + 0.25 * dec
	var out := _buf(tau * 5.0 + 0.06)
	# band-pass filtered noise in a few quick bursts, like several hands
	var fc := 1100.0 * tune * (0.7 + tone * 0.8)
	var g := tan(PI * fc / SR)
	var kq := 0.7
	var a1 := 1.0 / (1.0 + g * (g + kq))
	var a2 := g * a1
	var a3 := g * a2
	var ic1 := 0.0
	var ic2 := 0.0
	for i in out.size():
		var t := i / SR
		var e := 0.0
		for b in 3:
			var tb := t - b * 0.011
			if tb >= 0.0:
				e = maxf(e, exp(-tb / 0.006))
		var tt := t - 0.03
		if tt >= 0.0:
			e = maxf(e, exp(-tt / tau))
		var x := rng.randf() * 2.0 - 1.0
		var v3 := x - ic2
		var v1 := a1 * ic1 + a2 * v3
		var v2 := ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		out[i] = v1 * e
	return out


static func _tom(tune: float, dec: float, tone: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var tau := 0.1 + 0.45 * dec
	var out := _buf(tau * 5.0 + 0.05)
	var f0 := 105.0 * tune
	var ph := 0.0
	for i in out.size():
		var t := i / SR
		ph += TAU * f0 * (1.0 + 0.7 * exp(-t / 0.05)) / SR
		var s := sin(ph) * exp(-t / tau)
		if t < 0.006:
			s += (rng.randf() - 0.5) * tone * (1.0 - t / 0.006)
		out[i] = s
	return out


static func _tick(tune: float, dec: float, tone: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var tau := 0.008 + 0.06 * dec
	var out := _buf(tau * 6.0 + 0.02)
	var p1 := 0.0
	var p2 := 0.0
	for i in out.size():
		var t := i / SR
		p1 += TAU * 1720.0 * tune / SR
		p2 += TAU * 2540.0 * tune / SR
		var s := (sin(p1) + tone * sin(p2)) * exp(-t / tau)
		if t < 0.001:
			s += (rng.randf() - 0.5) * 0.8
		out[i] = s
	return out


static func _bell(tune: float, dec: float, tone: float) -> PackedFloat32Array:
	var tau := 0.08 + 0.5 * dec
	var out := _buf(tau * 5.0 + 0.05)
	var ph1 := 0.0
	var ph2 := 0.0
	var fc := 850.0 * tune
	var g := tan(PI * fc / SR)
	var kq := 0.5 - 0.3 * tone
	var a1 := 1.0 / (1.0 + g * (g + kq))
	var a2 := g * a1
	var a3 := g * a2
	var ic1 := 0.0
	var ic2 := 0.0
	for i in out.size():
		var t := i / SR
		ph1 += 540.0 * tune / SR
		if ph1 >= 1.0:
			ph1 -= 1.0
		ph2 += 800.0 * tune / SR
		if ph2 >= 1.0:
			ph2 -= 1.0
		var x := (1.0 if ph1 < 0.5 else -1.0) + (1.0 if ph2 < 0.5 else -1.0)
		var v3 := x - ic2
		var v1 := a1 * ic1 + a2 * v3
		var v2 := ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		out[i] = v1 * (0.4 * exp(-t / 0.012) + 0.6 * exp(-t / tau))
	return out
