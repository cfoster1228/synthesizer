extends "res://core/screen_mod.gd"
## Warehouse: a dance floor seen from the back. The crowd hops with the kick.
## When the kick stays away, arms go up, and everybody waits for it.

const ROWS := 3
const PER_ROW := 13
var _crowd: Array = []        # {x, row, size, late, up}
var _hop := 0.0               # seconds since the last kick
var _missing := 0.0           # beats without a kick while music plays
var _arms := 0.0
var _beams: Array = []        # {side, angle, lit, tint}
var _clap := 0.0
var _sweep := 0.0


func title() -> String:
	return "Warehouse"


func start() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	_crowd.clear()
	for row in ROWS:
		for i in PER_ROW:
			_crowd.append({
				"x": (i + 0.5 * (row % 2) + rng.randf_range(-0.22, 0.22)) / (PER_ROW - 0.5), "row": row,
				"size": rng.randf_range(0.85, 1.15), "late": rng.randf_range(0.0, 0.07), "up": rng.randf(),
			})
	_beams.clear()
	for i in 8:
		_beams.append({"side": i % 2, "angle": 0.25 + 0.17 * i, "lit": 0.0, "tint": i % 4})


func drum(index: int) -> void:
	if index == 0:
		_hop = 0.0
		_missing = 0.0
	elif index in [1, 4]:
		_clap = 1.0


func kick(_vel: float) -> void:
	drum(0)


func note_on(note: int, vel: float) -> void:
	# every note throws light from one of the lamps
	var b: Dictionary = _beams[posmod(note * 5, _beams.size())]
	b["lit"] = maxf(float(b["lit"]), 0.35 + 0.5 * vel)
	b["angle"] = 0.2 + 1.1 * posmod(note * 7, 24) / 24.0


func update(dt: float) -> void:
	_hop += dt
	if is_playing():
		_missing += dt * bpm() / 60.0
		_sweep += dt * bpm() / 480.0
	else:
		_missing = 0.0
		_sweep += dt * 0.05
	# four beats without a kick, and the arms go up
	_arms = move_toward(_arms, 1.0 if _missing > 4.0 else 0.0, dt * (1.2 if _missing > 4.0 else 5.0))
	_clap = maxf(_clap - dt * 4.0, 0.0)
	for b in _beams:
		b["lit"] = maxf(float(b["lit"]) - dt * 1.3, 0.0)


func draw(c: CanvasItem) -> void:
	var floor_y := h * 0.80
	var stage := h * 0.50
	var loud := level()
	# haze, thicker when it is loud; slow, so that nothing flashes
	for i in 5:
		var puff := Vector2(w * (0.1 + 0.2 * i) + sin(time * 0.3 + i * 2.0) * 18.0, stage - 14.0 + (i % 2) * 14.0)
		for ring in 6:
			dot(c, puff, h * (0.40 - 0.06 * ring), Color(col("d"), 0.008 + 0.014 * loud))
	# light from two lamps above the stage
	for b in _beams:
		var lit := float(b["lit"])
		var from := Vector2(w * (0.16 if b["side"] == 0 else 0.84), 12.0)
		var a := PI * 0.5 + (float(b["angle"]) + 0.16 * sin(_sweep * TAU + float(b["tint"]))) * (-1.0 if b["side"] == 0 else 1.0)
		var to := from + Vector2(cos(a), sin(a)) * h * 2.0
		c.draw_line(from, to, Color(col(["a", "b", "c", "d"][b["tint"]]), 0.10 + 0.55 * lit), 1.5 + 2.0 * lit, true)
	for side in 2:
		dot(c, Vector2(w * (0.16 if side == 0 else 0.84), 12.0), 4.0, col("ink"))
	# the desk, with somebody behind it who nods
	var nod := maxf(1.0 - _hop * 5.0, 0.0) * 4.0 if is_playing() else 0.0
	dot(c, Vector2(w * 0.5, stage - 17.0 + nod), 8.0, col("ink"))
	rounded(c, Rect2(w * 0.5 - 13.0, stage - 9.0, 26.0, 20.0), 7.0, col("ink"))
	rounded(c, Rect2(w * 0.5 - 52.0, stage, 104.0, 24.0), 4.0, col("dim"))
	for i in 9:                                     # what is playing, on the front of the desk
		var tall := 4.0 + 13.0 * loud * (0.5 + 0.5 * sin(time * 9.0 + i * 1.7))
		c.draw_rect(Rect2(w * 0.5 - 41.0 + i * 9.6, stage + 20.0 - tall, 6.0, tall), col("c"))
	# the crowd, from the front row to the one nearest to us
	for p in _crowd:
		var row := int(p["row"])
		var near := 1.0 + 0.45 * row
		var size := 6.5 * near * float(p["size"])
		var jump := 0.0
		if is_playing():
			var t := (_hop - float(p["late"])) * bpm() / 60.0
			jump = sin(clampf(t, 0.0, 1.0) * PI) * (5.0 + 3.5 * row) * (1.0 - 0.8 * _arms)
		var at := Vector2(float(p["x"]) * w, floor_y + row * 13.0 - jump + 6.0)
		var shade := col("bg").lerp(col("dim"), 0.75 - 0.22 * row)
		var up := _arms if float(p["up"]) < 0.75 else _arms * 0.25
		if up > 0.05:
			var sway := sin(time * 2.2 + float(p["x"]) * 9.0) * 4.0
			for s in [-1.0, 1.0]:
				c.draw_line(at + Vector2(s * size * 0.9, size * 0.6), at + Vector2(s * size * 1.2 + sway, size * 0.6 - size * 2.8 * up), shade, 3.0 * near * 0.8, true)
		dot(c, at, size, shade)
		rounded(c, Rect2(at.x - size * 1.15, at.y + size * 0.75, size * 2.3, size * 3.2), size * 0.9, shade)
		if row == 0 and _clap > 0.02:
			dot(c, at + Vector2(0, -size * 1.7), 1.8, Color(col("c"), _clap * 0.8))
