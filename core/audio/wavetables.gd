extends RefCounted
## Band-limited wavetables.
##
## A wavetable is one cycle of a waveform stored as SIZE numbers. Playing it
## back faster gives a higher note. A naive sawtooth played high up contains
## overtones above what the sample rate can represent, and those fold back as
## harsh "aliasing". So each wave is stored several times ("bands"), each with
## only as many overtones as are safe for that range of notes.

const Cfg = preload("res://core/config.gd")

const SIZE := 2048
const MASK := 2047
const BANDS := 9
const BASE_FREQ := 55.0
const MAX_HARMONICS := 128

var sine := PackedFloat32Array()
## name -> Array of BANDS PackedFloat32Array
var sets := {}


func _init() -> void:
	sine.resize(SIZE)
	for i in SIZE:
		sine[i] = sin(TAU * i / SIZE)


## Which band is safe for a note of this frequency.
static func band_for(freq: float) -> int:
	var b := 0
	var top := BASE_FREQ
	while freq > top and b < BANDS - 1:
		top *= 2.0
		b += 1
	return b


static func harmonics_for_band(b: int) -> int:
	var top := BASE_FREQ * pow(2.0, b)
	return clampi(int(0.45 * Cfg.SR / top), 1, MAX_HARMONICS)


func build_classic() -> void:
	var n := MAX_HARMONICS + 1
	var tri := PackedFloat32Array()
	var saw := PackedFloat32Array()
	var sqr := PackedFloat32Array()
	var pul := PackedFloat32Array()
	var pul_c := PackedFloat32Array()
	var zero := PackedFloat32Array()
	for a: PackedFloat32Array in [tri, saw, sqr, pul, pul_c, zero]:
		a.resize(n)
		a.fill(0.0)
	for h in range(1, n):
		var odd := h % 2 == 1
		saw[h] = (1.0 if odd else -1.0) / h
		if odd:
			sqr[h] = 1.0 / h
			tri[h] = (1.0 if ((h >> 1) & 1) == 0 else -1.0) / float(h * h)
		# A pulse that is "on" for 20% of the cycle needs both sine and cosine parts.
		var d := 0.2
		pul[h] = (1.0 - cos(TAU * h * d)) / h
		pul_c[h] = sin(TAU * h * d) / h
	sets["tri"] = build_bands(tri, zero)
	sets["saw"] = build_bands(saw, zero)
	sets["square"] = build_bands(sqr, zero)
	sets["pulse"] = build_bands(pul, pul_c)


## Build all bands from a harmonic recipe. sin_amp[h] and cos_amp[h] give the
## strength of overtone h (index 0 unused). Result is normalised to peak 1.
func build_bands(sin_amp: PackedFloat32Array, cos_amp: PackedFloat32Array) -> Array:
	var out: Array = []
	out.resize(BANDS)
	var acc := PackedFloat32Array()
	acc.resize(SIZE)
	acc.fill(0.0)
	var done := 0
	var hmax := mini(sin_amp.size() - 1, MAX_HARMONICS)
	var quarter := SIZE >> 2
	# Start with the highest band (fewest overtones) and keep adding.
	for b in range(BANDS - 1, -1, -1):
		var want := mini(harmonics_for_band(b), hmax)
		for h in range(done + 1, want + 1):
			var sa := sin_amp[h]
			var ca := cos_amp[h] if h < cos_amp.size() else 0.0
			if sa != 0.0:
				for i in SIZE:
					acc[i] += sa * sine[(h * i) & MASK]
			if ca != 0.0:
				for i in SIZE:
					acc[i] += ca * sine[(h * i + quarter) & MASK]
		done = maxi(done, want)
		out[b] = acc.duplicate()
	# Normalise using the fullest band so all bands keep the same loudness.
	var peak := 0.0001
	var full: PackedFloat32Array = out[0]
	for i in SIZE:
		peak = maxf(peak, absf(full[i]))
	var g := 1.0 / peak
	for b in BANDS:
		var t: PackedFloat32Array = out[b]
		for i in SIZE:
			t[i] *= g
	return out


## A single table from a short list of overtone strengths (no banding).
## Used by the Pipes engine, which only has a handful of low overtones.
func build_additive(amps: PackedFloat32Array) -> PackedFloat32Array:
	var t := PackedFloat32Array()
	t.resize(SIZE)
	t.fill(0.0)
	var total := 0.0001
	for h in range(1, amps.size()):
		var a := amps[h]
		if a <= 0.0:
			continue
		total += a
		for i in SIZE:
			t[i] += a * sine[(h * i) & MASK]
	var g := 1.0 / maxf(total, 1.0)
	for i in SIZE:
		t[i] *= g
	return t


## Measure the overtones of an arbitrary single cycle (any length) so it can be
## rebuilt band-limited. Returns [sin_amp, cos_amp].
func analyse_cycle(cycle: PackedFloat32Array, harmonics: int = 48) -> Array:
	var n := cycle.size()
	var sa := PackedFloat32Array()
	var ca := PackedFloat32Array()
	sa.resize(harmonics + 1)
	ca.resize(harmonics + 1)
	sa.fill(0.0)
	ca.fill(0.0)
	if n < 4:
		return [sa, ca]
	var quarter := SIZE >> 2
	for h in range(1, harmonics + 1):
		if h * 2 >= n:
			break
		var s := 0.0
		var c := 0.0
		for i in n:
			var idx := int(float(h * i) * SIZE / n)
			var x := cycle[i]
			s += x * sine[idx & MASK]
			c += x * sine[(idx + quarter) & MASK]
		sa[h] = 2.0 * s / n
		ca[h] = 2.0 * c / n
	return [sa, ca]
