extends RefCounted
## One effect that the synth sound passes through. Works on a mono block in
## place. There are two of these in the instrument (one for notes you play by
## hand, one for notes the sequencer plays) with identical settings.

const Cfg = preload("res://core/config.gd")
const SR := float(Cfg.SR)

## The original engine knows the first five; the others are in native/src/effects.c.
enum { OFF, ECHO, CHORUS, CRUSH, SWEEP, PHASER, FUZZ, GATE, RING, TALK }
const NAMES: PackedStringArray = ["Off", "Echo", "Chorus", "Crush", "Sweep", "Phaser", "Fuzz", "Gate", "Ring", "Talk"]
const ABOUT: PackedStringArray = [
	"The sound as it is", "Repeats in time with the music", "Several copies, slightly out of tune", "Fewer, coarser numbers",
	"A filter that wanders by itself", "A swirl that moves through the sound", "From warm to broken", "Chops held notes into a rhythm",
	"Multiplied by a tone: bells and robots", "Two filters shaped like a mouth",
]
## How many rhythms the gate has.
const GATES := 12
const KNOBS := [
	["-", "-", "-", "-"],
	["Time", "Repeats", "Tone", "Mix"],
	["Speed", "Depth", "Delay", "Mix"],
	["Bits", "Rate", "Drive", "Mix"],
	["Speed", "Depth", "Center", "Mix"],
	["Speed", "Depth", "Feedback", "Mix"],
	["Drive", "Tone", "Shape", "Mix"],
	["Pattern", "Depth", "Length", "Smooth"],
	["Pitch", "Wobble", "Tone", "Mix"],
	["Vowel", "Motion", "Speed", "Mix"],
]
const DEFAULTS := [
	[0.0, 0.0, 0.0, 0.0], [0.5, 0.45, 0.5, 0.35], [0.3, 0.5, 0.4, 0.5],
	[0.6, 0.5, 0.2, 1.0], [0.3, 0.6, 0.5, 0.8],
	[0.3, 0.6, 0.45, 0.8], [0.45, 0.55, 0.3, 0.75], [0.04, 1.0, 0.5, 0.15], [0.45, 0.1, 0.6, 0.6], [0.3, 0.7, 0.35, 0.9],
]
## Echo times as fractions of a beat: sixteenth, eighth, dotted eighth, quarter, half.
const ECHO_DIVS: PackedFloat32Array = [0.25, 0.5, 0.75, 1.0, 1.5, 2.0]
const ECHO_NAMES: PackedStringArray = ["1/16", "1/8", "1/8.", "1/4", "1/4.", "1/2"]

const DL_SIZE := 131072
const DL_MASK := 131071

var type: int = OFF
var p: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0]
var bpm := 100.0

var _dl := PackedFloat32Array()
var _w := 0
var _lp := 0.0
var _lfo := 0.0
var _hold := 0.0
var _hold_count := 0.0
var _ic1 := 0.0
var _ic2 := 0.0
var _tail := 0


func _init() -> void:
	_dl.resize(DL_SIZE)
	_dl.fill(0.0)


func set_type(t: int) -> void:
	if t != type:
		type = t
		_dl.fill(0.0)
		_lp = 0.0
		_ic1 = 0.0
		_ic2 = 0.0
		_tail = 0


func set_params(values: PackedFloat32Array) -> void:
	for i in 4:
		p[i] = values[i]


## `fresh` says whether anything was added to the block this time; when the
## input has been silent for long enough the effect skips its work.
func process(buf: PackedFloat32Array, n: int, fresh: bool) -> bool:
	if type == OFF:
		return fresh
	if fresh:
		_tail = int(SR * 8.0) if type == ECHO else int(SR * 0.25)
	elif _tail <= 0:
		return false
	else:
		_tail -= n
	match type:
		ECHO:
			_echo(buf, n)
		CHORUS:
			_chorus(buf, n)
		CRUSH:
			_crush(buf, n)
		SWEEP:
			_sweep(buf, n)
	return true


func _echo(buf: PackedFloat32Array, n: int) -> void:
	var div := ECHO_DIVS[clampi(int(p[0] * ECHO_DIVS.size()), 0, ECHO_DIVS.size() - 1)]
	var delay := clampi(int(div * 60.0 / bpm * SR), 64, DL_SIZE - 256)
	var fb := p[1] * 0.92
	var a := 0.08 + 0.92 * p[2] * p[2]
	var mix := p[3]
	var dl := _dl
	var w := _w
	var r := (w - delay) & DL_MASK
	var lp := _lp
	for i in n:
		var x := buf[i]
		lp += a * (dl[r] - lp)
		dl[w] = x + lp * fb
		r = (r + 1) & DL_MASK
		w = (w + 1) & DL_MASK
		buf[i] = x + lp * mix
	_w = w
	_lp = lp if absf(lp) > 1e-20 else 0.0


func _chorus(buf: PackedFloat32Array, n: int) -> void:
	var rate := 0.1 * pow(60.0, p[0])
	var base := (0.004 + 0.02 * p[2]) * SR
	var depth := p[1] * 0.004 * SR
	var mix := p[3] * 0.5
	var l0 := sin(_lfo)
	_lfo += TAU * rate * n / SR
	if _lfo > TAU:
		_lfo -= TAU
	var d := base + depth * l0
	var dd := (base + depth * sin(_lfo) - d) / n
	var dl := _dl
	var w := _w
	for i in n:
		var x := buf[i]
		dl[w] = x
		d += dd
		var rp := w - d
		if rp < 0.0:
			rp += 131072.0
		var i0 := int(rp)
		var y := dl[i0]
		y += (dl[(i0 + 1) & DL_MASK] - y) * (rp - i0)
		w = (w + 1) & DL_MASK
		buf[i] = x * (1.0 - mix * 0.4) + y * mix * 1.4
	_w = w


func _crush(buf: PackedFloat32Array, n: int) -> void:
	# Fewer bits = coarser steps. Lower rate = each sample held for longer.
	var levels := pow(2.0, 1.5 + p[0] * 10.0)
	var step := pow(p[1], 2.0) * 0.98 + 0.02
	var drive := 1.0 + p[2] * 8.0
	var mix := p[3]
	var hold := _hold
	var count := _hold_count
	for i in n:
		var x := buf[i]
		count += step
		if count >= 1.0:
			count -= 1.0
			hold = roundf(clampf(x * drive, -1.0, 1.0) * levels) / levels / sqrt(drive)
		buf[i] = x + (hold - x) * mix
	_hold = hold
	_hold_count = count


func _sweep(buf: PackedFloat32Array, n: int) -> void:
	# A low-pass filter whose cutoff rocks up and down on its own.
	var rate := 0.05 * pow(200.0, p[0])
	_lfo += TAU * rate * n / SR
	if _lfo > TAU:
		_lfo -= TAU
	var fc := clampf(150.0 * pow(2.0, p[2] * 6.0 + sin(_lfo) * p[1] * 3.0), 40.0, SR * 0.45)
	var g := tan(PI * fc / SR)
	var kq := 0.35
	var a1 := 1.0 / (1.0 + g * (g + kq))
	var a2 := g * a1
	var a3 := g * a2
	var mix := p[3]
	var ic1 := _ic1
	var ic2 := _ic2
	for i in n:
		var x := buf[i]
		var v3 := x - ic2
		var v1 := a1 * ic1 + a2 * v3
		var v2 := ic2 + a2 * ic1 + a3 * v3
		ic1 = 2.0 * v1 - ic1
		ic2 = 2.0 * v2 - ic2
		buf[i] = x + (v2 * 0.8 - x) * mix
	_ic1 = ic1 if absf(ic1) > 1e-20 else 0.0
	_ic2 = ic2 if absf(ic2) > 1e-20 else 0.0
