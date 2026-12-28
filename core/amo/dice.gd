# SPDX-License-Identifier: MPL-2.0
# Copyright (C) 2026 David Amo.
#
# Dice: the random generators of MY-FAM and FM-KICK by David Amo
#   https://github.com/davidamomusic/my-fam     (fam/app.c, the "random" part)
#   https://github.com/davidamomusic/fm-kick    (kick/app.c, rnd_param)
# rewritten in GDScript for Sprocket. The odds and ranges are his. Changes:
# pitches become steps of the song's scale, loudness runs from 0 to 1, and the
# tempo, the scale and the effects are left alone. This file stays under his
# license, core/amo/LICENSE.
#
# They are not evenly random: every roll follows a drum programmer's habits
# (the first beat always plays, notes come from five-note scales, most knobs
# stay in a range that sounds good), so most rolls are worth keeping.
extends RefCounted

var _r := RandomNumberGenerator.new()


func _init(seed_: int = 0) -> void:
	if seed_ == 0:
		_r.randomize()
	else:
		_r.seed = seed_


func _n(below: int) -> int:
	return _r.randi() % below


## True once in `n` times.
func one_in(n: int) -> bool:
	return _n(n) == 0


func _range(lo: int, hi: int) -> int:
	return lo + _n(hi - lo + 1)


## Zero for `percent` of the rolls, otherwise somewhere from lo to hi.
func _or_off(lo: int, hi: int, percent: int, off: int = 0) -> int:
	return off if _n(100) < percent else _range(lo, hi)


# ------------------------------------------------------------------ sounds

## A whole new FAM voice: mostly bass-like sounds, now and then a high "hat".
func voice() -> Array:
	var hat := _n(100) < 15
	var p: Array = []
	p.resize(24)
	p[0] = 64 + 2 * ((48 + _n(24) if hat else 24 + _n(32)) - 40)
	p[1] = _n(16) * 8 + 4
	p[2] = _range(75, 127)
	p[3] = _or_off(4, 80, 49)
	var detune := _n(21) - 10 if _n(10) < 7 else 0
	p[4] = int(p[0]) + 2 * int([0, 0, 7, 12, -12, 5][_n(6)]) + (-1 if detune < -4 else (1 if detune > 4 else 0))
	p[5] = _n(16) * 8 + 4
	p[6] = _or_off(40, 115, 25)
	p[7] = _or_off(4, 80, 51)
	p[8] = _or_off(10, 65, 54)
	p[9] = 0 if _n(100) < 74 else 127
	p[10] = _or_off(10, 70, 61)
	p[11] = _range(10, 85)
	p[12] = 15 + _n(41) if hat else 62 + _n(59)
	p[13] = _range(0, 50)
	p[14] = (3 if hat else _n(2)) * 32 + 16
	p[15] = _or_off(0, 127, 20)
	p[16] = _range(20, 100)
	p[17] = _or_off(8, 24, 92)
	p[18] = _range(35, 100)
	p[19] = 100
	p[20] = _or_off(10, 60, 50)
	p[21] = _range(60, 127)
	p[22] = _or_off(2, 10, 70)
	p[23] = 64
	return _tidy(p)


## An electronic tom or a low drum: a plain wave at a low pitch that falls.
func drum_voice() -> Array:
	var waves := [4, 4, 4, 4, 0, 0, 2, 7]
	var body := _n(10) < 5
	var p: Array = []
	p.resize(24)
	p[0] = 64 + 2 * (_n(17) - 16)
	p[1] = int(waves[_n(8)]) * 8 + 4
	p[2] = 105 + _n(23)
	p[3] = 50 + _n(46)
	p[4] = int(p[0]) + 2 * int([0, 0, 7, 5, 12, -12][_n(6)]) + (1 if _n(3) == 0 else 0)
	p[5] = int(waves[_n(6)]) * 8 + 4
	p[6] = 30 + _n(41) if body else 0
	p[7] = int(p[3]) + _n(21) - 10
	p[8] = 0 if _n(10) < 7 else 10 + _n(26)
	p[9] = 0
	p[10] = 0 if _n(10) < 7 else 5 + _n(14)
	p[11] = 30 + _n(41)
	p[12] = 55 + _n(41)
	p[13] = _n(26)
	p[14] = _n(2) * 32 + 16
	p[15] = 10 + _n(41)
	p[16] = 25 + _n(36)
	p[17] = 0
	p[18] = 35 + _n(41)
	p[19] = 100
	p[20] = 5 + _n(36)
	p[21] = 70 + _n(41)
	p[22] = 0
	p[23] = 64
	return _tidy(p)


## A voice that holds a pitch, for melodies.
func tune_voice() -> Array:
	var waves := [0, 1, 2, 3, 4, 5, 6, 8, 10, 15]
	var p: Array = []
	p.resize(24)
	p[0] = 64
	p[1] = int(waves[_n(10)]) * 8 + 4
	p[2] = 95 + _n(33)
	p[3] = 0
	p[4] = 64 + 2 * int([0, 0, 12, -12, 7][_n(5)]) + (1 if _n(10) < 3 else 0)
	p[5] = int(waves[_n(10)]) * 8 + 4
	p[6] = 0 if _n(10) < 4 else 50 + _n(51)
	p[7] = 0
	p[8] = 0 if _n(10) < 8 else 5 + _n(21)
	p[9] = 0
	p[10] = 0
	p[11] = 50
	p[12] = 60 + _n(51)
	p[13] = _n(41)
	p[14] = _n(2) * 32 + 16
	p[15] = 20 + _n(61)
	p[16] = 40 + _n(61)
	p[17] = 0 if _n(10) < 7 else 8 + _n(23)
	p[18] = 55 + _n(56)
	p[19] = 100
	p[20] = _n(31)
	p[21] = 60 + _n(41)
	p[22] = 0 if _n(10) < 6 else 10 + _n(31)
	p[23] = 64
	return _tidy(p)


## FAM's own drum, as a kick.
func drum() -> Array:
	return _tidy([
		_range(14, 42), _range(15, 120), _range(15, 60), _range(35, 85), _range(0, 9), _or_off(8, 105, 40),
		_range(90, 100), _n(3) * 21 + 10, _or_off(5, 60, 70), _n(128), _or_off(5, 40, 70), _n(128),
	])


## A whole new FM-KICK kick.
func kick() -> Array:
	var dirt := _n(20)
	var filter := 0 if _n(5) > 0 else _n(4)
	return [
		_n(7), _range(26, 42), _range(50, 105), _range(104, 114),
		_n(128), _n(128), _n(128), _n(128),
		_range(15, 110), _range(35, 85), _range(20, 120), 0 if _n(2) == 0 else _range(2, 30),
		_range(40, 110), _range(20, 80), 0 if _n(10) < 7 else _range(5, 40), _range(0, 60),
		0 if _n(5) > 0 else _range(1, 12), _range(0, 60), _range(40, 90), _range(0, 80),
		_n(5), 0 if _n(2) == 0 else _range(1, 40), _range(30, 120), _range(10, 80),
		0 if _n(5) < 3 else _range(20, 70), 1 if _n(5) > 0 else (0 if _n(2) == 0 else 3), _range(30, 100), _range(0, 60),
		0 if _n(5) < 3 else _range(5, 50), _range(30, 120), _range(5, 60), _range(20, 110),
		0 if dirt < 9 else (1 if dirt < 13 else (4 if dirt < 15 else (2 if dirt < 17 else (3 if dirt < 19 else 5)))),
		_range(0, 100), _range(0, 100), _range(70, 127),
		filter, (127 if _n(2) == 0 else _range(60, 126)) if filter == 0 else _range(20, 100), _range(0, 70), _range(50, 100),
		_range(54, 84), _range(50, 78), _range(20, 100), _range(50, 80),
		_range(95, 127), 64, _range(40, 90), _range(0, 60),
	]


## Two to four cables between random sockets.
func cables() -> Array:
	var c: Array = []
	for i in 8:
		c.append([0, 64])
	for i in 2 + _n(3):
		var depth := 13 + _n(39)
		c[_n(8)] = [1 + _n(7), 64 + (depth if _n(10) < 7 else -depth)]
	return c


static func _tidy(p: Array) -> Array:
	for i in p.size():
		p[i] = clampi(int(p[i]), 0, 127)
	return p


# ------------------------------------------------------------------- steps
# These fill the lanes of a pattern (see core/fam.gd). `to_step` turns a
# distance in half steps above the key note into a step of the song's scale.

func _pitch(more: bool) -> int:
	var v: int = [0, 3, 5, 7, 10, 12, 15, 19][_n(8 if more else 5)]
	return v - 12 if _n(100) < 15 else v


func _details(v: Dictionary, n: int) -> void:
	for i in n:
		v["gate"][i] = 0.0 if _n(3) == 0 else (4 + _n(29)) / 32.0
		v["rat"][i] = 1 + _n(3) if _n(8) == 0 else 0
		v["cond"][i] = 0
		v["locks"][i] = {}


## The kick: always on step 1, then one of three habits, never twice in a row.
func kick_steps(k: Dictionary) -> void:
	var style := _n(3)
	var n := int(k["len"])
	for i in n:
		var r := _n(100)
		var on := i == 0
		if not on:
			match style:
				0: on = i % 4 == 0 or r < 12
				1: on = i == 10 or r < 30
				_: on = r < 60 if i == 8 else r < 15
			if on and int(k["on"][i - 1]) > 0:
				on = false
		k["on"][i] = 2 if i == 0 else ((2 if _n(4) == 0 else 1) if on else 0)
		k["vel"][i] = 1.0
		k["st"][i] = 0
		k["rat"][i] = 0
		k["cond"][i] = 0
		k["slide"][i] = 0
		k["locks"][i] = {}


## A groove that keeps the beat: every fourth step plays, the rest is up to chance.
func groove(v: Dictionary, k: Dictionary, to_step: Callable) -> void:
	var n := int(v["len"])
	var more := _n(10) < 5
	_details(v, n)
	for i in n:
		var beat := i % 4 == 0
		v["deg"][i] = to_step.call(0 if i == 0 else _pitch(more))
		v["on"][i] = (2 if i == 0 or _n(3) == 0 else 1) if beat else (1 if _n(3) > 0 else 0)
		v["vel"][i] = (100 + _n(28) if beat else 70 + _n(45)) / 127.0
	kick_steps(k)


static func _spread(n: int, hits: int, turn: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(n)
	for i in n:
		out[(i + turn) % n] = 1 if (i * hits) % n < hits else 0
	return out


## Hits spread evenly over the steps, with a four-note figure said again and again.
func spread(v: Dictionary, k: Dictionary, to_step: Callable) -> void:
	var n := int(v["len"])
	var more := _n(10) < 3
	@warning_ignore("integer_division")
	var on := _spread(n, mini(n / 2 + _n(n / 3 + 1), n), _n(n))
	var figure := [0, _pitch(more), _pitch(more), _pitch(more)]
	_details(v, n)
	for i in n:
		var p: int = figure[i % 4]
		@warning_ignore("integer_division")
		if i >= 4 and i % 4 == (i / 4) % 4:
			p = _pitch(more)
		v["deg"][i] = to_step.call(0 if i == 0 else p)
		v["on"][i] = 2 if i == 0 else ((2 if i % 4 == 0 and _n(2) > 0 else 1) if on[i] > 0 else 0)
		v["vel"][i] = (75 + _n(50)) / 127.0
	var kn := int(k["len"])
	kick_steps(k)
	on = _spread(kn, mini(3 + _n(4), kn), 0)
	for i in kn:
		k["on"][i] = 2 if i == 0 else ((2 if _n(4) == 0 else 1) if on[i] > 0 else 0)


## A question and its answer: the second half repeats the first with a new ending.
func answer(v: Dictionary, k: Dictionary, to_step: Callable) -> void:
	var n := int(v["len"])
	@warning_ignore("integer_division")
	var half := maxi(n / 2, 1)
	var more := _n(10) < 3
	_details(v, n)
	for i in half:
		v["deg"][i] = to_step.call(0 if i == 0 else _pitch(more))
		v["on"][i] = 2 if i == 0 else (1 if _n(4) > 0 else 0)
		v["vel"][i] = (70 + _n(50)) / 127.0
	for i in range(half, n):
		var j := (i - half) % half
		v["deg"][i] = v["deg"][j]
		v["on"][i] = 1 if int(v["on"][j]) > 0 else 0
		v["vel"][i] = v["vel"][j]
		v["gate"][i] = v["gate"][j]
		if i + 2 >= n:
			v["deg"][i] = to_step.call(_pitch(more))
			v["on"][i] = 1 if _n(3) > 0 else 0
	kick_steps(k)


## A phrase that walks up and down the scale and comes home. Works in scale
## steps, so `home` is the step of the key note and `size` the notes per octave.
func melody(v: Dictionary, k: Dictionary, home: int, size: int) -> void:
	var n := int(v["len"])
	var top := size + size - home
	var figure := [0, 0, 0, 0]
	var d := 0
	_details(v, n)
	for i in 4:
		var r := _n(10)
		var up := _n(2) > 0
		figure[i] = d
		d += (1 if up else -1) if r < 6 else ((2 if up else -2) if r < 8 else ((4 if up else -3) if r < 9 else 0))
		d = clampi(d, 0, top)
	for i in n:
		@warning_ignore("integer_division")
		var bar := i / 4
		var g: int = figure[i % 4] + (2 if bar == 1 else (1 if bar == 3 else 0))
		if bar > 0 and _n(5) == 0:
			g += 1 if _n(2) > 0 else -1
		if i == n - 1:
			g = 0 if _n(3) > 0 else 4
		v["deg"][i] = home + clampi(g, 0, top)
		v["on"][i] = 2 if i == 0 else (0 if _n(6) == 0 else (2 if i % 4 == 0 and _n(3) == 0 else 1))
		v["vel"][i] = (105 + _n(16) if i % 4 == 0 else 72 + _n(30)) / 127.0
		v["gate"][i] = 0.0 if _n(3) == 0 else (18 + _n(15)) / 32.0
		v["rat"][i] = 0
	kick_steps(k)
	for i in int(k["len"]):
		k["on"][i] = (2 if i == 0 else 1) if i % 4 == 0 else 0
