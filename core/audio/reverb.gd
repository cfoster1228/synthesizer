extends RefCounted
## "Space": a small room/hall reverb on the final mix.
##
## Four delay lines feed back into each other so that one clap turns into a
## dense wash of echoes. To keep it cheap it runs at half the sample rate,
## which is fine because reverb tails are dull anyway.

const Cfg = preload("res://core/config.gd")

const LENS: PackedInt32Array = [443, 631, 829, 1021]
const AP1 := 113
const AP2 := 173

var size := 0.6
var _d0 := PackedFloat32Array()
var _d1 := PackedFloat32Array()
var _d2 := PackedFloat32Array()
var _d3 := PackedFloat32Array()
var _i0 := 0
var _i1 := 0
var _i2 := 0
var _i3 := 0
var _l0 := 0.0
var _l1 := 0.0
var _l2 := 0.0
var _l3 := 0.0
var _tail := 0
var _a1 := PackedFloat32Array()
var _a2 := PackedFloat32Array()
var _j1 := 0
var _j2 := 0


func _init() -> void:
	for a: PackedFloat32Array in [_d0, _d1, _d2, _d3, _a1, _a2]:
		a.resize(1024)
		a.fill(0.0)


## Reads the mono `src`, adds reverb scaled by `amount` into left and right.
func process(src: PackedFloat32Array, left: PackedFloat32Array, right: PackedFloat32Array, n: int, amount: float, fresh: bool) -> void:
	if amount <= 0.001:
		return
	if fresh:
		_tail = Cfg.SR * 6
	elif _tail <= 0:
		return
	else:
		_tail -= n
	var g := 0.72 + 0.22 * size
	var damp := 0.6 - 0.3 * size
	var a1 := _a1
	var a2 := _a2
	var j1 := _j1
	var j2 := _j2
	var d0 := _d0
	var d1 := _d1
	var d2 := _d2
	var d3 := _d3
	var i0 := _i0
	var i1 := _i1
	var i2 := _i2
	var i3 := _i3
	var l0 := _l0
	var l1 := _l1
	var l2 := _l2
	var l3 := _l3
	var n0 := LENS[0]
	var n1 := LENS[1]
	var n2 := LENS[2]
	var n3 := LENS[3]
	var wet := amount * 1.25
	var i := 0
	while i < n:
		var x := (src[i] + src[i + 1]) * 0.5
		# two short all-pass loops smear the input so echoes blur together
		var y := a1[j1] - 0.6 * x
		a1[j1] = x + 0.6 * y
		j1 += 1
		if j1 >= AP1:
			j1 = 0
		x = a2[j2] - 0.6 * y
		a2[j2] = y + 0.6 * x
		j2 += 1
		if j2 >= AP2:
			j2 = 0
		l0 += damp * (d0[i0] - l0)
		l1 += damp * (d1[i1] - l1)
		l2 += damp * (d2[i2] - l2)
		l3 += damp * (d3[i3] - l3)
		var s := (l0 + l1 + l2 + l3) * 0.5
		d0[i0] = x + (l0 - s) * g
		d1[i1] = x + (l1 - s) * g
		d2[i2] = x + (l2 - s) * g
		d3[i3] = x + (l3 - s) * g
		i0 += 1
		if i0 >= n0:
			i0 = 0
		i1 += 1
		if i1 >= n1:
			i1 = 0
		i2 += 1
		if i2 >= n2:
			i2 = 0
		i3 += 1
		if i3 >= n3:
			i3 = 0
		# different mixes of the four lines for each ear give the sense of width
		var a := (l0 - l2) * wet
		var b := (l1 - l3) * wet
		left[i] += a
		left[i + 1] += a
		right[i] += b
		right[i + 1] += b
		i += 2
	_j1 = j1
	_j2 = j2
	_i0 = i0
	_i1 = i1
	_i2 = i2
	_i3 = i3
	_l0 = l0 if absf(l0) > 1e-20 else 0.0
	_l1 = l1 if absf(l1) > 1e-20 else 0.0
	_l2 = l2 if absf(l2) > 1e-20 else 0.0
	_l3 = l3 if absf(l3) > 1e-20 else 0.0
