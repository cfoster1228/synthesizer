extends RefCounted
## The hand-drawn controls of the device: buttons, knobs, piano keys, drum
## pads and the step row. Each one works the same with a mouse or with
## several fingers at once.

const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")
const Drums = preload("res://core/audio/drums.gd")
const Draw = preload("res://ui/draw.gd")

enum { DOWN, MOVE, UP }
const KNOB_KEYS: PackedStringArray = ["screen_a", "screen_b", "screen_c", "screen_d"]


## Base class: turns mouse and touch events into one kind of "pointer".
class Widget extends Control:
	const MOUSE_ID := 100
	## Name lessons use to point at this control.
	var hint_name := ""

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventScreenTouch:
			_pointer(ev.index, ev.position, DOWN if ev.pressed else UP)
			accept_event()
		elif ev is InputEventScreenDrag:
			_pointer(ev.index, ev.position, MOVE)
			accept_event()
		elif ev is InputEventMouseButton:
			if ev.device == InputEvent.DEVICE_ID_EMULATION:
				return
			if ev.button_index == MOUSE_BUTTON_LEFT:
				_pointer(MOUSE_ID, ev.position, DOWN if ev.pressed else UP)
				accept_event()
			elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_UP:
				_wheel(1)
				accept_event()
			elif ev.pressed and ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_wheel(-1)
				accept_event()
		elif ev is InputEventMouseMotion:
			if ev.device != InputEvent.DEVICE_ID_EMULATION and (ev.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
				_pointer(MOUSE_ID, ev.position, MOVE)

	func _pointer(_id: int, _pos: Vector2, _phase: int) -> void:
		pass

	func _wheel(_dir: int) -> void:
		pass

	func hinted() -> bool:
		return hint_name != "" and (App.hint.get("controls", []) as Array).has(hint_name)

	func _process(_dt: float) -> void:
		if hinted():
			queue_redraw()

	func draw_hint(rect: Rect2, radius: float) -> void:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var c := App.color("hint")
		c.a = 0.45 + 0.55 * pulse
		var grow := 2.0 + 3.0 * pulse
		Draw.box(self, rect.grow(grow), Color.TRANSPARENT, radius + grow, 3.0, c)


## A push button. `lit` shows a state (on/off); `glyph` draws a symbol.
class Btn extends Widget:
	signal hit
	var text := ""
	var glyph := ""
	var lit := false
	var small := false
	var enabled := true
	var accent := ""
	var _down := false

	func _init(p_text: String = "", p_hint: String = "") -> void:
		super()
		text = p_text
		hint_name = p_hint

	func set_lit(on: bool) -> void:
		if lit != on:
			lit = on
			queue_redraw()

	func set_text(t: String) -> void:
		if text != t:
			text = t
			queue_redraw()

	func _pointer(_id: int, _pos: Vector2, phase: int) -> void:
		if not enabled:
			return
		if phase == DOWN:
			_down = true
			hit.emit()
		elif phase == UP:
			_down = false
		queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var base := App.color("button_on") if lit else App.color("button")
		if accent != "" and lit:
			base = App.color(accent)
		if _down:
			base = base.darkened(0.2)
		if not enabled:
			base = App.color("button").darkened(0.25)
		Draw.box(self, r.grow(-1.0), App.color("panel_lo"), 9.0)
		Draw.box(self, Rect2(r.position + Vector2(1, 1 if _down else 0), r.size - Vector2(2, 3)), base, 8.0)
		var fg := App.color("button_text_on") if lit else App.color("button_text")
		if not enabled:
			fg = App.color("label_dim")
		var cx := size.x * 0.5
		var cy := size.y * 0.5 - (0.0 if _down else 1.0)
		var gx := cx
		if glyph != "" and text != "":
			gx = 18.0
		if glyph != "":
			_draw_glyph(Vector2(gx, cy), fg)
		if text != "":
			var fs := 12 if small else 14
			var tx := cx if glyph == "" else cx + 9.0
			Draw.label(self, Vector2(tx, cy + fs * 0.36), text, fs, fg, 1)
		if hinted():
			draw_hint(r, 9.0)

	func _draw_glyph(c: Vector2, fg: Color) -> void:
		match glyph:
			"play":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -7), c + Vector2(7, 0), c + Vector2(-5, 7)]), App.color("play") if not lit else fg)
			"stop":
				draw_rect(Rect2(c - Vector2(6, 6), Vector2(12, 12)), fg)
			"rec":
				draw_circle(c, 7.0, App.color("rec") if not lit else fg, true, -1.0, true)
			"loop":
				draw_arc(c, 7.0, 0.6, TAU - 0.4, 20, fg, 2.0, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(4, -9), c + Vector2(11, -5), c + Vector2(4, -1)]), fg)
			"click":
				draw_line(c + Vector2(0, 7), c + Vector2(5, -8), fg, 2.0, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-7, 8), c + Vector2(7, 8), c + Vector2(3, -4), c + Vector2(-3, -4)]), Color(fg, 0.45))
			"left":
				draw_colored_polygon(PackedVector2Array([c + Vector2(5, -7), c + Vector2(-6, 0), c + Vector2(5, 7)]), fg)
			"right":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -7), c + Vector2(6, 0), c + Vector2(-5, 7)]), fg)
			"rewind":
				draw_rect(Rect2(c + Vector2(-8, -7), Vector2(3, 14)), fg)
				draw_colored_polygon(PackedVector2Array([c + Vector2(8, -7), c + Vector2(-4, 0), c + Vector2(8, 7)]), fg)


## "< value >" chooser. Tap an arrow (or scroll) to step through choices.
class Selector extends Widget:
	signal step(dir: int)
	var text := ""
	var caption := ""
	var _flash := 0

	func _init(p_caption: String = "", p_hint: String = "") -> void:
		super()
		caption = p_caption
		hint_name = p_hint

	func set_text(t: String) -> void:
		if text != t:
			text = t
			queue_redraw()

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		if phase == DOWN:
			var dir := -1 if pos.x < size.x * 0.33 else 1
			_flash = dir
			step.emit(dir)
		elif phase == UP:
			_flash = 0
		queue_redraw()

	func _wheel(dir: int) -> void:
		step.emit(dir)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		Draw.box(self, r.grow(-1.0), App.color("panel_lo"), 9.0)
		Draw.box(self, Rect2(r.position + Vector2(1, 0), r.size - Vector2(2, 3)), App.color("panel_lo").lightened(0.06), 8.0, 1.0, App.color("edge"))
		var fg := App.color("label")
		var cy := size.y * 0.5 - 1.0
		var dim := App.color("label_dim")
		draw_colored_polygon(PackedVector2Array([Vector2(16, cy - 6), Vector2(7, cy), Vector2(16, cy + 6)]), fg if _flash == -1 else dim)
		draw_colored_polygon(PackedVector2Array([Vector2(size.x - 16, cy - 6), Vector2(size.x - 7, cy), Vector2(size.x - 16, cy + 6)]), fg if _flash == 1 else dim)
		if caption != "":
			Draw.label(self, Vector2(size.x * 0.5, 13.0), caption, 9, dim, 1)
			Draw.label(self, Vector2(size.x * 0.5, cy + 12.0), text, 14, fg, 1)
		else:
			Draw.label(self, Vector2(size.x * 0.5, cy + 5.0), text, 14, fg, 1)
		if hinted():
			draw_hint(r, 9.0)


## A knob. Drag up and down (or scroll) to turn it.
class Knob extends Widget:
	signal turned(value: float)
	var index := 0
	var value := 0.0
	var title := ""
	var readout := ""
	var off := false
	var selected := false
	var _drag_id := -1
	var _drag_from := Vector2.ZERO
	var _drag_value := 0.0

	func _init(p_index: int = 0) -> void:
		super()
		index = p_index
		hint_name = "knob%d" % (p_index + 1)

	func set_info(info: Dictionary, is_selected: bool) -> void:
		value = float(info.get("value", 0.0))
		title = String(info.get("label", ""))
		readout = String(info.get("text", ""))
		off = bool(info.get("off", false))
		selected = is_selected
		queue_redraw()

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		if off:
			return
		if phase == DOWN:
			_drag_id = id
			_drag_from = pos
			_drag_value = value
		elif phase == MOVE and id == _drag_id:
			var fine := 0.25 if Input.is_key_pressed(KEY_SHIFT) else 1.0
			var delta := ((_drag_from.y - pos.y) + (pos.x - _drag_from.x) * 0.5) / 180.0 * fine
			turned.emit(clampf(_drag_value + delta, 0.0, 1.0))
		elif phase == UP and id == _drag_id:
			_drag_id = -1

	func _wheel(dir: int) -> void:
		if not off:
			turned.emit(clampf(value + dir * 0.02, 0.0, 1.0))

	func _draw() -> void:
		var c := Vector2(size.x * 0.5, size.y * 0.5 + 2.0)
		var rad := minf(size.x * 0.5 - 22.0, size.y * 0.5 - 30.0)
		var col: Color = App.color(KNOB_KEYS[index])
		var dim := App.color("label_dim")
		if off:
			draw_circle(c, rad, App.color("panel_lo"), true, -1.0, true)
			draw_arc(c, rad + 8.0, deg_to_rad(135), deg_to_rad(405), 40, Color(dim, 0.25), 3.0, true)
			return
		Draw.label(self, Vector2(c.x, 15.0), title.to_upper(), 12, App.color("label"), 1)
		Draw.label(self, Vector2(c.x, size.y - 5.0), readout, 14, App.color("label"), 1)
		var a0 := deg_to_rad(135.0)
		var a1 := a0 + deg_to_rad(270.0) * value
		draw_arc(c, rad + 8.0, a0, deg_to_rad(405.0), 48, App.color("panel_lo"), 5.0, true)
		if value > 0.004:
			draw_arc(c, rad + 8.0, a0, a1, 48, col, 5.0, true)
		draw_circle(c + Vector2(0, 3), rad, App.color("panel_lo"), true, -1.0, true)
		draw_circle(c, rad, App.color("button").lightened(0.08), true, -1.0, true)
		draw_circle(c, rad - 5.0, App.color("button"), true, -1.0, true)
		var dir := Vector2(cos(a1), sin(a1))
		draw_line(c + dir * (rad * 0.35), c + dir * (rad - 6.0), col, 4.0, true)
		# each knob has its own shape as well as its own colour
		var m := 7.0
		match index:
			0:
				draw_circle(c, m * 0.8, col, true, -1.0, true)
			1:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -m), c + Vector2(m, m * 0.8), c + Vector2(-m, m * 0.8)]), col)
			2:
				draw_rect(Rect2(c - Vector2(m, m) * 0.75, Vector2(m, m) * 1.5), col)
			_:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -m), c + Vector2(m, 0), c + Vector2(0, m), c + Vector2(-m, 0)]), col)
		if selected:
			draw_arc(c, rad + 14.0, 0.0, TAU, 48, Color(col, 0.35), 1.5, true)
		if hinted():
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
			draw_arc(c, rad + 15.0 + 3.0 * pulse, 0.0, TAU, 48, Color(App.color("hint"), 0.5 + 0.5 * pulse), 3.0, true)


## Two octaves of piano keys.
class Keys extends Widget:
	const WHITE_STEPS: PackedInt32Array = [0, 2, 4, 5, 7, 9, 11]
	const WHITES := 15
	var low := 60
	var _ptr_note: Dictionary = {}
	var _labels: Dictionary = {}

	func _init() -> void:
		super()
		hint_name = "keys"

	func _ready() -> void:
		App.note_played.connect(func(_n: int, _v: float): queue_redraw())
		App.note_released.connect(func(_n: int): queue_redraw())

	func refresh() -> void:
		low = (int(App.song["octave"]) + 1) * 12
		_labels.clear()
		if bool(App.settings.get("key_labels", true)):
			if bool(App.song["lock"]) or int(App.song["chord"]) > 0:
				var rows := [[App.SCALE_ROW_LOW, ["A", "S", "D", "F", "G", "H", "J", "K", "L", ";", "'"]], [App.SCALE_ROW_HIGH, ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"]]]
				for row in rows:
					for i in (row[0] as Array).size():
						var n: int = App.key_to_note(row[0][i])
						if n >= 0 and not _labels.has(n):
							_labels[n] = row[1][i]
			else:
				for i in App.PIANO_KEYS.size():
					_labels[low + i] = App.PIANO_KEY_LABELS[i]
		queue_redraw()

	func _white_note(i: int) -> int:
		@warning_ignore("integer_division")
		return low + (i / 7) * 12 + WHITE_STEPS[i % 7]

	func note_at(pos: Vector2) -> int:
		var ww := size.x / WHITES
		var bw := ww * 0.6
		var bh := size.y * 0.6
		if pos.y < bh:
			for i in WHITES - 1:
				var s := WHITE_STEPS[i % 7]
				if s == 4 or s == 11:
					continue
				var cx := (i + 1) * ww
				if absf(pos.x - cx) <= bw * 0.5:
					return _white_note(i) + 1
		var w := clampi(int(pos.x / ww), 0, WHITES - 1)
		return _white_note(w)

	func _pointer(id: int, pos: Vector2, phase: int) -> void:
		if phase == UP:
			if _ptr_note.has(id):
				App.release("touch%d" % id)
				_ptr_note.erase(id)
			queue_redraw()
			return
		var inside := Rect2(Vector2.ZERO, size).has_point(pos)
		var note := note_at(pos) if inside else -1
		if phase == MOVE and not _ptr_note.has(id):
			return
		if _ptr_note.get(id, -1) == note:
			return
		if _ptr_note.has(id):
			App.release("touch%d" % id)
		if note >= 0:
			var black := Theory.is_black(note)
			var depth := pos.y / (size.y * (0.6 if black else 1.0))
			_ptr_note[id] = note
			App.press("touch%d" % id, note, clampf(0.4 + 0.6 * depth, 0.35, 1.0))
		else:
			_ptr_note[id] = -1
		queue_redraw()

	func _process(_dt: float) -> void:
		if not (App.hint.get("keys", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var ww := size.x / WHITES
		var bw := ww * 0.6
		var bh := size.y * 0.6
		var key := int(App.song["key"])
		var scale_name := String(App.song["scale"])
		var lock := bool(App.song["lock"]) or int(App.song["chord"]) > 0
		var sounding: Array = App.sounding_notes()
		var hints: Array = App.hint.get("keys", [])
		var next_hint := int(App.hint.get("next", -1))
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		Draw.box(self, Rect2(Vector2(-4, -6), size + Vector2(8, 10)), App.color("panel_lo"), 10.0)
		for i in WHITES:
			var note := _white_note(i)
			var r := Rect2(i * ww + 1.5, 0, ww - 3.0, size.y - 2.0)
			var in_scale := Theory.in_scale(note, key, scale_name)
			var c := App.color("key_white")
			if lock and not in_scale:
				c = App.color("out_scale")
			if sounding.has(note):
				c = App.color("key_white_down").lerp(App.color("screen_c"), 0.35)
				r.position.y += 2.0
			Draw.box(self, r, c, 7.0)
			draw_rect(Rect2(r.position.x, 0, r.size.x, 8.0), c)
			_decorate(note, r, false, in_scale, lock, key, hints, next_hint, pulse)
		for i in WHITES - 1:
			var s := WHITE_STEPS[i % 7]
			if s == 4 or s == 11:
				continue
			var note := _white_note(i) + 1
			var r := Rect2((i + 1) * ww - bw * 0.5, 0, bw, bh)
			var in_scale := Theory.in_scale(note, key, scale_name)
			var c := App.color("key_black")
			if sounding.has(note):
				c = App.color("key_black_down").lerp(App.color("screen_c"), 0.45)
			Draw.box(self, Rect2(r.position + Vector2(-1, 0), r.size + Vector2(2, 3)), App.color("panel_lo"), 6.0)
			Draw.box(self, r, c, 5.0)
			draw_rect(Rect2(r.position.x, 0, r.size.x, 6.0), c)
			_decorate(note, r, true, in_scale, lock, key, hints, next_hint, pulse)

	func _decorate(note: int, r: Rect2, black: bool, in_scale: bool, lock: bool, key: int, hints: Array, next_hint: int, pulse: float) -> void:
		var cx := r.position.x + r.size.x * 0.5
		var bottom := r.position.y + r.size.y
		if hints.has(note):
			var h := App.color("hint")
			var strong := note == next_hint or next_hint < 0
			h.a = (0.35 + 0.5 * pulse) if strong else 0.3
			Draw.box(self, r.grow(-3.0), h, 6.0)
		if lock and in_scale:
			var root := posmod(note - key, 12) == 0
			draw_circle(Vector2(cx, bottom - (58.0 if not black else 40.0)), 7.0 if root else 4.5, App.color("in_scale"), true, -1.0, true)
		var text_col := App.color("key_text") if not black else App.color("label_dim")
		if not black and posmod(note, 12) == 0:
			Draw.label(self, Vector2(cx, bottom - 12.0), Theory.note_name(note), 13, text_col, 1)
		if _labels.has(note):
			Draw.label(self, Vector2(cx, bottom - (32.0 if not black else 14.0)), String(_labels[note]), 12, Color(text_col, 0.8), 1)


## Eight drum pads.
class Pads extends Widget:
	var _glow := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
	const KEY_LABELS: PackedStringArray = ["A", "S", "D", "F", "G", "H", "J", "K"]

	func _init() -> void:
		super()
		hint_name = "pads"

	func _rect(d: int) -> Rect2:
		var cw := size.x / 4.0
		var ch := size.y / 2.0
		@warning_ignore("integer_division")
		return Rect2((d % 4) * cw + 5.0, (1 - d / 4) * ch + 5.0, cw - 10.0, ch - 10.0)

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		if phase != DOWN:
			return
		for d in Cfg.DRUMS:
			var r := _rect(d)
			if r.has_point(pos):
				var vel := clampf(0.5 + 0.5 * (pos.y - r.position.y) / r.size.y, 0.4, 1.0)
				App.select_drum(d)
				App.hit_drum(d, vel)

	func _process(_dt: float) -> void:
		var flash: PackedFloat32Array = App.engine.drum_flash
		var dirty := false
		for d in Cfg.DRUMS:
			if flash[d] > 0.0:
				_glow[d] = 1.0
				App.engine.drum_flash[d] = 0.0
			if _glow[d] > 0.01:
				_glow[d] *= 0.86
				dirty = true
		if dirty or not (App.hint.get("pads", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var hints: Array = App.hint.get("pads", [])
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		for d in Cfg.DRUMS:
			var r := _rect(d)
			var accent: Color = App.color(KNOB_KEYS[d % 4])
			var base := App.color("button").lerp(accent, 0.12 + 0.75 * _glow[d])
			Draw.box(self, r.grow(1.0), App.color("panel_lo"), 14.0)
			Draw.box(self, Rect2(r.position, r.size - Vector2(0, 3)), base, 13.0, 3.0 if d == App.sel_drum else 0.0, accent)
			Draw.label(self, r.position + Vector2(r.size.x * 0.5, r.size.y * 0.5 + 4.0), Drums.NAMES[d].to_upper(), 16, App.color("label"), 1)
			if bool(App.settings.get("key_labels", true)):
				Draw.label(self, r.position + Vector2(14, 22), KEY_LABELS[d], 12, App.color("label_dim"))
			if hints.has(d):
				Draw.box(self, r.grow(3.0), Color.TRANSPARENT, 16.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))


## The row of sixteen step buttons.
class Steps extends Widget:
	signal step_hit(index: int)
	var levels := PackedInt32Array()
	var selected := -1
	var playhead := -1

	func _init() -> void:
		super()
		hint_name = "steps"
		levels.resize(Cfg.STEPS)
		levels.fill(0)

	func set_state(p_levels: PackedInt32Array, p_selected: int) -> void:
		levels = p_levels
		selected = p_selected
		queue_redraw()

	func set_playhead(p: int) -> void:
		if p != playhead:
			playhead = p
			queue_redraw()

	func _pointer(_id: int, pos: Vector2, phase: int) -> void:
		if phase == DOWN:
			step_hit.emit(clampi(int(pos.x / (size.x / Cfg.STEPS)), 0, Cfg.STEPS - 1))

	func _process(_dt: float) -> void:
		if not (App.hint.get("steps", []) as Array).is_empty():
			queue_redraw()

	func _draw() -> void:
		var cw := size.x / Cfg.STEPS
		var hints: Array = App.hint.get("steps", [])
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		for i in Cfg.STEPS:
			var r := Rect2(i * cw + 2.0, 0, cw - 4.0, size.y)
			@warning_ignore("integer_division")
			var beat := i / 4
			var base := App.color("button") if beat % 2 == 0 else App.color("button").lightened(0.07)
			var lv := levels[i]
			var fg := App.color("label_dim")
			if lv == 1:
				base = App.color("screen_b")
				fg = App.color("button_text_on")
			elif lv >= 2:
				base = App.color("screen_c")
				fg = App.color("button_text_on")
			if i == playhead:
				base = base.lightened(0.35)
			Draw.box(self, r.grow(-1.0), App.color("panel_lo"), 8.0)
			Draw.box(self, Rect2(r.position + Vector2(1, 0), r.size - Vector2(2, 3)), base, 7.0, 3.0 if i == selected else 0.0, App.color("label"))
			var txt: String = str(beat + 1) if i % 4 == 0 else ["", "e", "&", "a"][i % 4]
			Draw.label(self, r.position + Vector2(r.size.x * 0.5, r.size.y * 0.5 + 4.0), txt, 13 if i % 4 == 0 else 11, fg, 1)
			if hints.has(i):
				Draw.box(self, r.grow(2.0), Color.TRANSPARENT, 9.0, 3.0, Color(App.color("hint"), 0.45 + 0.55 * pulse))
