extends RefCounted
## The four-track tape.
##
## Each track is a long run of mono samples, stored in chunks that are only
## created once something is recorded there. Recording adds to what is
## already on the track (overdubbing), and the last take can be undone.

const Cfg = preload("res://core/config.gd")

const CHUNK := Cfg.TAPE_CHUNK
const CHUNK_SHIFT := 16
const CHUNK_MASK := 65535

## chunks[track] is an Array whose entries are PackedFloat32Array or null
var chunks: Array = []
var level: PackedFloat32Array = [0.8, 0.8, 0.8, 0.8]
var pan: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0]
var mute: PackedInt32Array = [0, 0, 0, 0]
## Loudest recent sample on each track, for meters (faded by the display).
var peak: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0]
## Goes up whenever the audio on a track changes, so displays can refresh.
var version: PackedInt32Array = [0, 0, 0, 0]
var max_samples := Cfg.TAPE_SECONDS * Cfg.SR

var _undo_track := -1
var _undo: Dictionary = {}
var _take_open := false


func _init() -> void:
	for t in Cfg.TRACKS:
		chunks.append([])


func clear_all() -> void:
	for t in Cfg.TRACKS:
		chunks[t] = []
		version[t] += 1
	_undo.clear()
	_undo_track = -1


func erase_track(t: int) -> void:
	_undo_track = t
	_undo = {"__all": chunks[t]}
	chunks[t] = []
	version[t] += 1


func has_audio(t: int) -> bool:
	for c in chunks[t]:
		if c != null:
			return true
	return false


func is_empty() -> bool:
	for t in Cfg.TRACKS:
		if has_audio(t):
			return false
	return true


## Sample position just past the last recorded chunk on any track.
func end_sample() -> int:
	var last := 0
	for t in Cfg.TRACKS:
		var list: Array = chunks[t]
		for i in range(list.size() - 1, -1, -1):
			if list[i] != null:
				last = maxi(last, (i + 1) * CHUNK)
				break
	return last


# ---------------------------------------------------------------- playback

## Add all tracks at `pos` into left/right. Returns true if anything played.
func read_block(pos: int, left: PackedFloat32Array, right: PackedFloat32Array, n: int) -> bool:
	var ci := pos >> CHUNK_SHIFT
	var off := pos & CHUNK_MASK
	var any := false
	for t in Cfg.TRACKS:
		var list: Array = chunks[t]
		if ci >= list.size() or mute[t] != 0:
			continue
		var c = list[ci]
		if c == null:
			continue
		var ch: PackedFloat32Array = c
		var lv := level[t] * level[t] * 1.5625
		var gl := lv * minf(1.0, 1.0 - pan[t])
		var gr := lv * minf(1.0, 1.0 + pan[t])
		var pk := 0.0
		for i in n:
			var s := ch[off + i]
			left[i] += s * gl
			right[i] += s * gr
			if s > pk:
				pk = s
		if pk * lv > peak[t]:
			peak[t] = pk * lv
		any = true
	return any


# --------------------------------------------------------------- recording

func begin_take(t: int) -> void:
	_undo_track = t
	_undo = {}
	_take_open = true


func end_take() -> void:
	_take_open = false


func can_undo() -> bool:
	return _undo_track >= 0 and not _undo.is_empty()


func undo() -> bool:
	if not can_undo():
		return false
	var t := _undo_track
	if _undo.has("__all"):
		chunks[t] = _undo["__all"]
	else:
		var list: Array = chunks[t]
		for ci in _undo:
			if int(ci) < list.size():
				list[int(ci)] = _undo[ci]
	_undo = {}
	_undo_track = -1
	version[t] += 1
	return true


## Add `src` onto track t at `pos` (overdub).
func write_block(t: int, pos: int, src: PackedFloat32Array, n: int) -> void:
	if pos < 0 or pos + n > max_samples:
		return
	var ci := pos >> CHUNK_SHIFT
	var off := pos & CHUNK_MASK
	var list: Array = chunks[t]
	while list.size() <= ci:
		list.append(null)
	var c = list[ci]
	if _take_open and not _undo.has(ci):
		if c == null:
			_undo[ci] = null
		else:
			_undo[ci] = (c as PackedFloat32Array).duplicate()
	var ch: PackedFloat32Array
	if c == null:
		ch = PackedFloat32Array()
		ch.resize(CHUNK)
		ch.fill(0.0)
		list[ci] = ch
	else:
		ch = c
	for i in n:
		ch[off + i] += src[i]
	version[t] += 1


# ---------------------------------------------------------------- display

## Rough loudness of a track over [from, to) in `cols` slices, for drawing.
func overview(t: int, from: int, to: int, cols: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(cols)
	out.fill(0.0)
	var list: Array = chunks[t]
	if list.is_empty() or to <= from:
		return out
	var span := float(to - from) / cols
	var probes := 12
	for x in cols:
		var a := from + int(x * span)
		var pk := 0.0
		for q in probes:
			var p := a + int(q * span / probes)
			var ci := p >> CHUNK_SHIFT
			if p < 0 or ci >= list.size() or list[ci] == null:
				continue
			var ch: PackedFloat32Array = list[ci]
			pk = maxf(pk, absf(ch[p & CHUNK_MASK]))
		out[x] = pk
	return out


# ------------------------------------------------------------------- files

## The whole track as one array (silence where nothing was recorded).
func track_samples(t: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var list: Array = chunks[t]
	var silent := PackedFloat32Array()
	silent.resize(CHUNK)
	silent.fill(0.0)
	var last := -1
	for i in list.size():
		if list[i] != null:
			last = i
	for i in last + 1:
		if list[i] == null:
			out.append_array(silent)
		else:
			out.append_array(list[i] as PackedFloat32Array)
	return out


func set_track_samples(t: int, data: PackedFloat32Array) -> void:
	var list: Array = []
	var total := data.size()
	var i := 0
	while i < total:
		var part := data.slice(i, i + CHUNK)
		var got := part.size()
		if got < CHUNK:
			part.resize(CHUNK)
			for q in range(got, CHUNK):
				part[q] = 0.0
		# keep silent stretches unallocated
		if part.count(0.0) < CHUNK:
			list.append(part)
		else:
			list.append(null)
		i += CHUNK
	chunks[t] = list
	version[t] += 1
