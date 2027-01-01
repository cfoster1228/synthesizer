extends "res://core/screen_mod.gd"
## Dancing robot: every part of it listens to a part of the music. Kick for the
## knees, snare and clap for the arms, hats for the antennas, the melody for the
## eyes, and its mouth is the sound itself.

var _bend := 0.0
var _side := 1.0
var _arm := 0.0
var _arm_goal := 0.0
var _hat := 0.0
var _look := 0.0
var _look_goal := 0.0
var _wide := 0.0
var _blink := 2.0
var _turn := 0.0
var _chip := PackedFloat32Array()


func title() -> String:
	return "Dancing robot"


func start() -> void:
	_chip.resize(16)


func drum(index: int) -> void:
	match index:
		0:
			_bend = 1.0
			_side = -_side
		1, 4:
			_arm_goal = 1.0 if _arm_goal < 0.5 else 0.0
		_:
			_hat = 1.0


func kick(_vel: float) -> void:
	drum(0)


func note_on(note: int, vel: float) -> void:
	_look_goal = clampf(remap(note, 36, 84, -1.0, 1.0), -1.0, 1.0)
	_wide = maxf(_wide, 0.4 + 0.6 * vel)


func beat(step: int) -> void:
	if step < _chip.size():
		_chip[step] = 1.0


func update(dt: float) -> void:
	_bend = maxf(_bend - dt * 5.0, 0.0)
	_arm = lerpf(_arm, _arm_goal, minf(dt * 14.0, 1.0))
	_hat = maxf(_hat - dt * 7.0, 0.0)
	_look = lerpf(_look, _look_goal, minf(dt * 9.0, 1.0))
	_wide = maxf(_wide - dt * 1.8, 0.0)
	_turn = lerpf(_turn, _side if is_playing() else 0.0, minf(dt * 7.0, 1.0))
	_blink -= dt
	if _blink < -0.12:
		_blink = 2.0 + fmod(time * 7.3, 3.0)
	for i in _chip.size():
		_chip[i] = maxf(_chip[i] - dt * 3.0, 0.0)


func draw(c: CanvasItem) -> void:
	var u := minf(h / 190.0, w / 330.0)              # everything in here is drawn for 190 high
	var ground := h - 14.0
	var mid := w * 0.5 + _turn * 9.0 * u
	var down := _bend * 9.0 * u
	var ink := col("ink")
	var dim := col("dim")
	c.draw_line(Vector2(16, ground), Vector2(w - 16, ground), Color(dim, 0.6), 2.0)
	dot(c, Vector2(w * 0.5, ground + 2.0), 3.0, Color(dim, 0.6))
	# legs that fold
	var hip := Vector2(mid, ground - 40.0 * u + down)
	for s in [-1.0, 1.0]:
		var foot := Vector2(w * 0.5 + s * 26.0 * u, ground - 4.0 * u)
		var top := hip + Vector2(s * 16.0 * u, 0)
		var knee := (foot + top) * 0.5 + Vector2(s * (4.0 * u + down * 1.2), 0)
		c.draw_polyline(PackedVector2Array([top, knee, foot]), dim, 6.0 * u, true)
		dot(c, knee, 4.5 * u, ink)
		rounded(c, Rect2(foot.x - 12.0 * u, foot.y - 4.0 * u, 24.0 * u, 8.0 * u), 3.0 * u, ink)
	# arms: up on one snare, down on the next
	var body := Rect2(mid - 30.0 * u, hip.y - 52.0 * u, 60.0 * u, 54.0 * u)
	for s in [-1.0, 1.0]:
		var shoulder := Vector2(mid + s * 32.0 * u, body.position.y + 10.0 * u)
		var lift := _arm if s > 0.0 else 1.0 - _arm
		if not is_playing():
			lift = 0.15
		var elbow := shoulder + Vector2(s * 18.0 * u, lerpf(16.0, -4.0, lift) * u)
		var hand := elbow + Vector2(s * lerpf(2.0, 8.0, lift) * u, lerpf(20.0, -24.0, lift) * u)
		c.draw_polyline(PackedVector2Array([shoulder, elbow, hand]), dim, 6.0 * u, true)
		dot(c, elbow, 4.0 * u, ink)
		dot(c, hand, 6.0 * u, col("a"))
		dot(c, hand + Vector2(0, -2.0 * u if lift > 0.5 else 2.0 * u), 3.0 * u, col("bg"))
	# body, with a chip on its chest whose legs light up on every step
	rounded(c, body, 9.0 * u, col("b"))
	var chip := Rect2(mid - 13.0 * u, body.position.y + 15.0 * u, 26.0 * u, 26.0 * u)
	for i in 16:
		var along := (i % 4 + 0.5) / 4.0 * 26.0 * u
		@warning_ignore("integer_division")
		var edge := i / 4
		var at: Vector2 = [Vector2(chip.position.x + along, chip.position.y - 4.0 * u), Vector2(chip.end.x + 4.0 * u, chip.position.y + along),
			Vector2(chip.end.x - along, chip.end.y + 4.0 * u), Vector2(chip.position.x - 4.0 * u, chip.end.y - along)][edge]
		dot(c, at, 1.8 * u, col("bg").lerp(col("c"), _chip[i]))
	rounded(c, chip, 3.0 * u, col("bg"))
	dot(c, chip.get_center(), (3.0 + 5.0 * level()) * u, col("c"))
	# head
	var tilt := _turn * 4.0 * u
	var head := Rect2(mid - 34.0 * u + tilt, body.position.y - 54.0 * u + down * 0.35, 68.0 * u, 46.0 * u)
	c.draw_line(Vector2(mid + tilt * 0.5, head.end.y - 2.0), Vector2(mid, body.position.y + 2.0), dim, 9.0 * u)
	for s in [-1.0, 1.0]:
		var root := Vector2(head.get_center().x + s * 20.0 * u, head.position.y + 3.0)
		var tip := root + Vector2(s * (5.0 + 5.0 * _hat) * u, -13.0 * u)
		c.draw_line(root, tip, dim, 2.5 * u, true)
		dot(c, tip, (3.0 + 2.5 * _hat) * u, col("a").lerp(col("c"), _hat))
	rounded(c, head, 11.0 * u, ink)
	# eyes follow the tune
	for s in [-1.0, 1.0]:
		var eye := head.get_center() + Vector2(s * 15.0 * u, -7.0 * u)
		if _blink < 0.0:
			c.draw_line(eye + Vector2(-7.0 * u, 0), eye + Vector2(7.0 * u, 0), col("bg"), 2.5 * u)
			continue
		dot(c, eye, (7.0 + 2.0 * _wide) * u, col("bg"))
		dot(c, eye + Vector2(_turn * 1.5, -_look * 3.5) * u, 3.2 * u, col("d"))
	# and the mouth is what you hear
	var snap := wave()
	var pts := PackedVector2Array()
	var y := head.end.y - 11.0 * u
	for i in 23:
		var x := lerpf(head.position.x + 13.0 * u, head.end.x - 13.0 * u, i / 22.0)
		var v := snap[i * 14] if snap.size() > 330 else 0.0
		pts.append(Vector2(x, y + clampf(v * 9.0, -6.5, 6.5) * u))
	c.draw_polyline(pts, col("a"), 2.5 * u, true)
