# SPDX-License-Identifier: MPL-2.0
# Copyright (C) 2026 David Amo.
#
# Rhythm makers: the pattern generators of FM-KICK by David Amo
#   https://github.com/davidamomusic/fm-kick    (kick/app.c, gen_into)
# rewritten in GDScript for Sprocket. Changes: each maker keeps three of its
# four knobs, bars do not vary by themselves, and it can fill any lane, not
# only the kick. This file stays under his license, core/amo/LICENSE.
extends RefCounted

enum { HAND, EUCLID, POLY, METRIC, SYNCOPATE, BOUNCE, MIRROR, FRACTAL, BITS, ROLLS }
const NAMES: PackedStringArray = [
	"By hand", "Euclid", "Poly", "Metric", "Syncopate", "Bounce", "Mirror", "Fractal", "Bits", "Rolls",
]
const ABOUT: PackedStringArray = [
	"You choose the steps yourself",
	"Spreads its hits as evenly as it can",
	"Two pulses of different lengths, laid over each other",
	"Strong beats are more likely than weak ones",
	"Pushes beats a little early",
	"A ball bouncing: the gaps get shorter and shorter",
	"A random idea, then the same idea backwards",
	"Patterns that repeat inside themselves",
	"Counts in binary: every number is a rhythm",
	"A steady beat with a drum roll in it",
]
## What the three knobs do for each maker.
const KNOBS := [
	["", "", ""], ["Hits", "Turn", "Accent"], ["Every", "And every", "Accent"], ["Density", "Weight", "Accent"],
	["Push", "Offbeats", "Accent"], ["Start", "Speed", "Turn"], ["Density", "Size", "Seed"],
	["Kind", "Turn", "Accent"], ["Number", "Turn", "Accent"], ["Where", "Length", "Rate"],
]
const DEFAULTS := [
	[0, 0, 0], [36, 0, 40], [48, 72, 90], [64, 50, 40], [50, 40, 40], [70, 60, 0], [60, 50, 20],
	[60, 0, 40], [70, 0, 40], [96, 50, 60],
]
const _M32 := 0xFFFFFFFF


static func _hash3(a: int, b: int, c: int) -> int:
	var h := ((a * 0x9E3779B1) ^ (((b + 0x7F4A7C15) & _M32) * 0x85EBCA6B) ^ (((c + 0x165667B1) & _M32) * 0xC2B2AE35)) & _M32
	h ^= h >> 15
	h = (h * 0x2C1B3C6D) & _M32
	h ^= h >> 12
	h = (h * 0x297A2D39) & _M32
	return h ^ (h >> 15)


static func _chance(a: int, b: int, c: int) -> float:
	return (_hash3(a & _M32, b, c) % 10000) * 0.0001


## Make a rhythm of `length` steps. `args` are three knobs from 0 to 127.
## Returns {"on": 0, 1 or 2 (accent) per step, "rat": extra hits per step}.
static func make(maker: int, args: Array, length: int) -> Dictionary:
	var n := maxi(length, 1)
	var a := int(args[0])
	var b := int(args[1])
	var c := int(args[2])
	var on := PackedInt32Array()
	var rat := PackedInt32Array()
	on.resize(n)
	rat.resize(n)
	var accents := c >> 5
	var seed_ := (a << 24) ^ (b << 16) ^ (c << 8)
	@warning_ignore_start("integer_division")
	match maker:
		EUCLID:
			var hits := 1 + a * (n - 1) / 127
			var turn := b * n / 128
			for i in n:
				if ((i + turn) % n * hits) % n < hits:
					on[i] = 1
		POLY:
			accents = 0
			var ea := 1 + a * 7 / 127
			var eb := 1 + b * 7 / 127
			for i in n:
				var x := i % ea == 0
				var y := i % eb == 0
				if x or y:
					on[i] = 2 if (x and y and c > 40) else 1
		METRIC:
			var d := a / 127.0
			var power := 0.5 + b / 127.0 * 4.0
			for i in n:
				var w := 1.0 if i % 16 == 0 else (0.85 if i % 8 == 0 else (0.7 if i % 4 == 0 else (0.45 if i % 2 == 0 else 0.25)))
				if _chance(seed_ ^ 0x5A, 0, i) < d * 2.0 * pow(w, power):
					on[i] = 1
			if d > 0.0:
				on[0] = 1
		SYNCOPATE:
			for i in range(0, n, 4):
				if i > 0 and _chance(seed_, 0, i) < a / 127.0:
					on[i - 1] = 1
				else:
					on[i] = 1
				if i + 2 < n and _chance(seed_ ^ 0xA5, 0, i) < b / 127.0:
					on[i + 2] = 1
		BOUNCE:
			accents = 1
			var gap0 := 2.0 + a / 127.0 * 6.0
			var f := 0.5 + b / 127.0 * 0.45
			var at := 0.0
			var gap := gap0
			var turn := c * n / 128
			while at < n:
				on[(int(at + 0.5) + turn) % n] = 1
				at += maxf(gap, 1.0)
				gap *= f
				if gap < 1.0:
					gap = gap0
		MIRROR:
			accents = 1
			var u: int = [2, 4, 8, 16][b >> 5]
			for i in n:
				var j := i % u
				if _chance(c, 91, j if j < u / 2 else u - 1 - j) < a / 127.0:
					on[i] = 1
		FRACTAL:
			var kind := a * 3 / 128
			var turn := b * n / 128
			for i in n:
				var j := (i + turn) % n
				var hit := false
				if kind == 0:      # Thue-Morse: an odd number of ones in binary
					var v := j
					while v > 0:
						hit = hit != (v & 1 == 1)
						v >>= 1
				elif kind == 1:    # Cantor: no 1 among its digits in base three
					hit = true
					var v := j
					while v > 0:
						if v % 3 == 1:
							hit = false
						v /= 3
				else:              # Fibonacci word
					hit = int((j + 2) * 0.618034) - int((j + 1) * 0.618034) == 0
				if hit:
					on[i] = 1
		BITS:
			var v := a * 2 + 1
			var turn := b * n / 128
			for i in n:
				if (v >> (((i + turn) % n) % 8)) & 1 == 1:
					on[i] = 1
		ROLLS:
			accents = 0
			for i in range(0, n, 4):
				on[i] = 1
			var at := a * n / 128
			var count := 1 + b * 7 / 127
			for k in count:
				if at + k < n:
					on[at + k] = 1
					rat[at + k] = 1 + c * 2 / 127
			if at + count - 1 < n:
				on[at + count - 1] = 2
	@warning_ignore_restore("integer_division")
	var nth := 0
	var any := false
	for i in n:
		if on[i] > 0:
			any = true
			if (accents == 1 and nth == 0) or (accents == 2 and nth % 2 == 0) or (accents == 3 and i % 2 == 1):
				on[i] = 2
			nth += 1
	if not any and maker != HAND:
		on[0] = 1          # never a silent bar
	return {"on": on, "rat": rat}


## What a knob of a maker says, in words.
static func text(maker: int, i: int, v: int, length: int) -> String:
	@warning_ignore_start("integer_division")
	var knob: String = KNOBS[maker][i]
	match knob:
		"Hits":
			return "%d of %d" % [1 + v * (length - 1) / 127, length]
		"Turn", "Where":
			return "step %d" % (v * length / 128 + 1) if knob == "Where" else str(v * length / 128)
		"Every", "And every":
			return "%d steps" % (1 + v * 7 / 127)
		"Accent":
			if maker == POLY:
				return "together" if v > 40 else "none"
			return ["none", "first", "every 2nd", "offbeat"][v >> 5]
		"Size":
			return "%d steps" % [2, 4, 8, 16][v >> 5]
		"Kind":
			return ["Thue", "Cantor", "Fibonacci"][v * 3 / 128]
		"Number":
			return str(v * 2 + 1)
		"Length":
			return "%d steps" % (1 + v * 7 / 127)
		"Rate":
			return "x%d" % (2 + v * 2 / 127)
	@warning_ignore_restore("integer_division")
	return str(int(round(v / 1.27)))
