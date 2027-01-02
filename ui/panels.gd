extends Control
## Everything behind the MENU button: lessons, projects, export, the sampler,
## mods, set-up and credits, plus the pickers for sounds. Built from ordinary
## Godot controls, big enough for a finger, and scrollable by dragging.

const Practice = preload("res://core/music/practice.gd")
const Cfg = preload("res://core/config.gd")
const Song = preload("res://core/song.gd")
const Phone = preload("res://core/phone.gd")
const Files = preload("res://core/files.gd")
const Draw = preload("res://ui/draw.gd")
const FamSounds = preload("res://core/amo/sounds.gd")
const Mods = preload("res://core/mods.gd")
const Fx = preload("res://core/audio/fx.gd")
const Sounds = preload("res://core/sounds.gd")
const Patterns = preload("res://core/patterns.gd")
const Moves = preload("res://core/moves.gd")
const Chain = preload("res://core/chain.gd")
const Wall = preload("res://core/wall.gd")
const Formula = preload("res://core/formula.gd")

const PAGES := [
	["learn", "Lessons"], ["styles", "Styles"], ["file", "Project"], ["export", "Export"], ["sampler", "Sampler"],
	["mods", "Mods"], ["setup", "Set-up"], ["about", "About"],
]

## A lesson in the list: a ring that becomes a tick once it is done.
class LessonRow extends Button:
	var done := false

	func _draw() -> void:
		var on := button_pressed
		var c := Vector2(size.x - 24.0, size.y * 0.5)
		if done:
			Draw.disc(self, c, 9.0, App.color("in_scale"))
			draw_polyline(PackedVector2Array([c + Vector2(-4.5, 0), c + Vector2(-1, 4), c + Vector2(5, -4)]), App.color("panel_lo"), 2.4, true)
		else:
			draw_circle(c, 8.0, App.color("button_text_on") if on else App.color("label_dim"), false, 1.8, true)


## Something to pick: a name, and under it in a few words what it is.
class Tile extends Button:
	var head := ""
	var words := ""
	var tint := Color.WHITE
	var hint_name := ""
	var _brought := 0                    # pictures since a lesson began to point here

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_PASS
		clip_contents = true

	func _process(_dt: float) -> void:
		if hint_name != "" and (App.hint.get("controls", []) as Array).has(hint_name):
			queue_redraw()
			_brought += 1
			if _brought == 3:                    # (the list has its places by then)
				show_up()
		else:
			_brought = 0

	## Scroll the list until this can be seen.
	func show_up() -> void:
		var up: Node = get_parent()
		while up != null and not (up is ScrollContainer):
			up = up.get_parent()
		if up != null:
			(up as ScrollContainer).ensure_control_visible(self)

	func _draw() -> void:
		if size.x < 40.0:
			return
		draw_rect(Rect2(0, 8, 3.0, size.y - 16.0), tint)
		Draw.fit(self, Vector2(12, 20), head, 15, App.color("button_text"), size.x - 18.0, 0)
		draw_multiline_string(ThemeDB.fallback_font, Vector2(12, 37), words, HORIZONTAL_ALIGNMENT_LEFT, size.x - 18.0, 12, maxi(int((size.y - 26.0) / 15.0), 1), App.color("label_dim").lerp(App.color("label"), 0.25))
		if hint_name != "" and (App.hint.get("controls", []) as Array).has(hint_name):
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
			Draw.box(self, Rect2(Vector2.ZERO, size).grow(-1.0), Color.TRANSPARENT, 9.0, 3.0, Color(App.color("hint"), snappedf(0.45 + 0.55 * pulse, 0.1)))


## Sprocket's sign and its name.
class Logo extends Control:
	func _process(_dt: float) -> void:
		if App.engine.playing:
			queue_redraw()

	func _draw() -> void:
		Draw.logo(self, Vector2(38, 37), 34.0, Time.get_ticks_msec() / 4000.0 if App.engine.playing else 0.0,
			App.color("screen_b"), App.color("screen_bg"), App.color("screen_a"), App.color("screen_c"))
		Draw.label(self, Vector2(90, 34), "%s %s" % [Cfg.APP_NAME, Cfg.VERSION], 20, App.color("label"))
		Draw.label(self, Vector2(90, 57), "A pocket studio you can take apart.", 14, App.color("label_dim").lerp(App.color("label"), 0.3))


var lessons: Node
var screen: Control
var main: Control
var _panel: PanelContainer
var _side: VBoxContainer
var _side_scroll: ScrollContainer
var _title: Label
var _notice: Label
var _notice_until := 0
var _scroll: ScrollContainer
var _body: VBoxContainer
var _which := ""
var _last := "learn"
var _compact := false
var _laps := 4
var _picked := ""
var _course := "play"
var _practice := ""                 # the practice round whose card is open
var _group := "Bass"
var _fresh := true                  # just opened, not rebuilt after a tap
var _style := ""
var _whole_song := true
var _edit_path := ""
var _editor: TextEdit
var _file_dialog: FileDialog
var _head: HBoxContainer
var _area := Rect2()
## How much of the screen the phone's keyboard covers, in our units.
var _keyboard := 0.0


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = _make_theme()
	_panel = PanelContainer.new()
	add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_panel.add_child(row)
	_side_scroll = _new_scroll()
	_side_scroll.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(_side_scroll)
	_side = VBoxContainer.new()
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side.add_theme_constant_override("separation", 5)
	_side_scroll.add_child(_side)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	row.add_child(right)
	var head := HBoxContainer.new()
	_head = head
	right.add_child(head)
	head.add_theme_constant_override("separation", 14)
	_title = Label.new()
	head.add_child(_title)
	# messages appear here while the panel covers the strip that usually has them
	_notice = Label.new()
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.max_lines_visible = 2
	_notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(_notice)
	var close_btn := _button("Close", close)
	close_btn.custom_minimum_size.x = 84
	head.add_child(close_btn)
	_scroll = _new_scroll()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	_scroll.add_child(_body)
	App.changed.connect(_on_changed)
	App.toast.connect(_on_message)


func _on_message(text: String) -> void:
	_notice.text = text
	_notice.add_theme_color_override("font_color", App.ink(App.color("screen_b"), App.color("panel")))
	_notice_until = Time.get_ticks_msec() + 4500


## Something to put right: it stays until the next attempt.
func _on_problem(text: String) -> void:
	_on_message(text)
	_notice.add_theme_color_override("font_color", App.ink(App.color("hint"), App.color("panel")))
	_notice_until = 0


func _new_scroll() -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.scroll_deadzone = 10
	return s


## Called by the layout with the room there is.
func place(area: Rect2, compact: bool) -> void:
	_compact = compact
	_area = area
	var r := area
	if not compact:
		var want := Vector2(minf(area.size.x - 80.0, 980.0), minf(area.size.y - 40.0, 640.0))
		r = Rect2(area.get_center() - want * 0.5, want)
	# while typing, everything moves up above the phone's keyboard
	var typing := _keyboard > 20.0
	if typing:
		r.size.y = maxf(minf(r.end.y, size.y - _keyboard - 4.0) - r.position.y, 120.0)
	_head.visible = not (typing and _editor != null)
	if _editor != null:
		_editor.custom_minimum_size.y = 60.0 if typing else 230.0
	_panel.position = r.position
	_panel.size = r.size
	_side_scroll.custom_minimum_size.x = 104.0 if compact else 150.0
	_title.add_theme_font_size_override("font_size", 18 if compact else 24)
	_notice.add_theme_font_size_override("font_size", 13 if compact else 15)


func _on_changed(what: String) -> void:
	if what == "theme":
		theme = _make_theme()
		queue_redraw()
	if visible and ((_which == "file" and what == "song") or (_which == "sampler" and what == "sample")):
		open(_which)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), App.color("body") if _compact else Color(0, 0, 0, 0.6))


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed:
		close()


func _process(_dt: float) -> void:
	if _notice_until > 0 and Time.get_ticks_msec() > _notice_until:
		_on_message("")
		_notice_until = 0
	if not visible or not Phone.on_phone():
		return
	var now := Phone.keyboard_height() * size.y
	if absf(now - _keyboard) > 1.0:
		_keyboard = now
		place(_area, _compact)


func is_open() -> bool:
	return visible


func close() -> void:
	if _editor != null:
		_keep_edit()
	Phone.hide_keyboard()
	visible = false
	_which = ""


## The phone's back gesture.
func back() -> void:
	if _which == "edit":
		_keep_edit()
		open("mods")
	elif _which == "words":
		open("learn")
	else:
		close()


func open(which: String) -> void:
	if which == "menu":
		which = _last
	var same := which == _which
	var at := _scroll.scroll_vertical
	if not same and _notice_until == 0:
		_notice.text = ""
	_fresh = not same
	if which == "sound" and _fresh:
		_group = ""
	_which = which
	_editor = null
	for box: Control in [_body, _side]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	var in_menu := false
	for p in PAGES:
		if p[0] == which:
			in_menu = true
			_last = which
			_title.text = p[1]
	_side_scroll.visible = in_menu
	if in_menu:
		for p in PAGES:
			var b := _button(p[1], open.bind(p[0]))
			b.toggle_mode = true
			b.button_pressed = p[0] == which
			b.clip_text = true
			_side.add_child(b)
	match which:
		"learn": _build_learn()
		"words": _build_words()
		"file": _build_file()
		"export": _build_export()
		"sampler": _build_sampler()
		"mods": _build_mods()
		"setup": _build_setup()
		"about": _build_about()
		"sound": _build_sounds()
		"effect": _build_effect()
		"kit": _build_kit()
		"pattern": _build_pattern()
		"moves": _build_moves()
		"section": _build_section()
		"styles": _build_styles()
		"famsound": _build_fam_sounds()
		"edit": _build_editor()
		"wall_add": _build_wall_add()
		"walls": _build_walls()
		"wall_code": _build_wall_code()
	visible = true
	place(_area, _compact)
	if same:
		_scroll.set_deferred("scroll_vertical", at)
	else:
		_scroll.scroll_vertical = 0


# --------------------------------------------------------------- helpers

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 15
	var panel := StyleBoxFlat.new()
	panel.bg_color = App.color("panel")
	panel.set_corner_radius_all(14)
	panel.set_border_width_all(2)
	panel.border_color = App.color("edge")
	panel.set_content_margin_all(12)
	t.set_stylebox("panel", "PanelContainer", panel)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = App.color("button")
		if state == "hover":
			sb.bg_color = App.color("button").lightened(0.06)
		elif state == "pressed" or state == "hover_pressed":
			sb.bg_color = App.color("button_on")
		elif state == "disabled":
			sb.bg_color = App.color("panel_lo")
		elif state == "focus":
			sb.bg_color = Color.TRANSPARENT
		sb.set_corner_radius_all(9)
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 9
		sb.content_margin_bottom = 9
		t.set_stylebox(state, "Button", sb)
	t.set_color("font_color", "Button", App.color("button_text"))
	t.set_color("font_hover_color", "Button", App.color("button_text"))
	t.set_color("font_focus_color", "Button", App.color("button_text"))
	t.set_color("font_pressed_color", "Button", App.color("button_text_on"))
	t.set_color("font_hover_pressed_color", "Button", App.color("button_text_on"))
	t.set_color("font_disabled_color", "Button", App.color("label_dim"))
	t.set_color("font_color", "Label", App.color("label"))
	var field := StyleBoxFlat.new()
	field.bg_color = App.color("panel_lo")
	field.set_corner_radius_all(9)
	field.set_content_margin_all(9)
	for kind in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", kind, field)
		t.set_stylebox("focus", kind, field)
		t.set_color("font_color", kind, App.color("label"))
		t.set_color("caret_color", kind, App.color("hint"))
	var bar := StyleBoxFlat.new()
	bar.bg_color = Color(App.color("label_dim"), 0.5)
	bar.set_corner_radius_all(3)
	bar.set_content_margin_all(3)
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		t.set_stylebox(state, "VScrollBar", bar)
	t.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())
	return t


func _label(text: String, dim: bool = false, size_px: int = 15) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", size_px)
	if dim:
		l.add_theme_color_override("font_color", App.color("label_dim"))
	return l


func _heading(text: String) -> Label:
	var l := _label(text.to_upper(), false, 12)
	l.add_theme_color_override("font_color", App.ink(App.color("hint"), App.color("panel")))
	return l


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 40
	b.mouse_filter = Control.MOUSE_FILTER_PASS       # so a drag that starts on a button still scrolls
	if action.is_valid():
		b.pressed.connect(action)
	return b


func _row(items: Array = []) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	for c: Control in items:
		h.add_child(c)
	return h


## Buttons in a grid, one of which may be lit.
func _choices(names: Array, columns: int, lit: int, action: Callable) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	for i in names.size():
		var b := _button(names[i], action.bind(i))
		b.toggle_mode = true
		b.button_pressed = i == lit
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		g.add_child(b)
	return g


func _fill(b: Button) -> Button:
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b


# --------------------------------------------------------- picking sounds

func _build_sounds() -> void:
	_title.text = "Sounds"
	var names: Array = []
	for i in Cfg.SLOTS:
		var on := ""
		for q in Patterns.LANES:
			if int(App.song["tracks"][q]) == i:
				on += Patterns.TRACK_NAMES[q]
		names.append("%d  %s%s" % [i + 1, String(App.song["slots"][i]["name"]), "   (%s)" % on if on != "" and App.engine.FULL else ""])
	_body.add_child(_choices(names, 4, int(App.song["slot"]), func(i: int):
		App.set_slot(i)
		_group = ""
		_hear_sound()
		open("sound")))
	if App.engine.FULL:
		_body.add_child(_heading("Put another sound in place %d" % (int(App.song["slot"]) + 1)))
		var groups := Array(App.library.groups())
		var now := String(App.slot()["name"])
		if not groups.has(_group):              # start where the sound in use is
			_group = App.library.group_of(now)
		_body.add_child(_choices(groups, groups.size(), groups.find(_group), func(i: int):
			_group = groups[i]
			open("sound")))
		var list: Array = App.library.in_group(_group)
		var labels: Array = []
		var lit := -1
		for i in list.size():
			labels.append(list[i]["name"])
			if list[i]["name"] == now:
				lit = i
		var grid := _choices(labels, 4, lit, func(i: int):
			App.library.use_sound(list[i]["name"])
			_hear_sound()
			open("sound")
			if String(list[i]["about"]) != "":
				_on_message("%s: %s." % [list[i]["name"], list[i]["about"]]))
		_body.add_child(grid)
		if lit >= 0 and _fresh:
			_scroll_to(grid.get_child(lit))
	_body.add_child(_heading("Or build one: how the sound is made"))
	var engines: Array = []
	for e in Song.ENGINES:
		if App.engine.FULL or engines.size() < Song.NEW_ENGINES:
			engines.append(e["name"])
	_body.add_child(_choices(engines, 7, Song.engine_index(App.engine_id()), func(i: int):
		App.set_engine(String(Song.ENGINES[i]["id"]))
		_hear_sound()
		open("sound")))
	_body.add_child(_label(String(App.engine_info()["about"]) + ".", true, 14))
	if App.engine_id() == "chopper":
		_body.add_child(_row([
			_fill(_button("Chop the beat of this pattern", func():
				if App.drums_to_sample():
					App.toast.emit("The keys now play slices of your own beat."))),
			_fill(_button("Record or load a sound", open.bind("sampler"))),
		]))
	var keep := LineEdit.new()
	keep.text = String(App.slot()["name"])
	keep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keep.custom_minimum_size.y = 40
	_body.add_child(_heading("Keep this sound"))
	var row := _row([keep, _button("Save to the list", func():
		Phone.hide_keyboard()
		if keep.text.strip_edges() != "":
			App.library.save_sound(keep.text.strip_edges())
			_group = App.library.MINE
			open("sound")), _button("Factory sound", func():
		App.reset_slot(int(App.song["slot"]))
		open("sound"))])
	_body.add_child(row)


## Far down in a long list: go there as soon as the list has been laid out.
func _scroll_to(b: Control) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(b) and b.is_inside_tree():
		_scroll.ensure_control_visible(b)


## A short taste of the sound just chosen, unless music is playing already.
func _hear_sound() -> void:
	if App.engine.playing:
		return
	var home := (int(App.song["octave"]) + 1) * 12 + int(App.song["key"])
	var rise := 0.002 * pow(1500.0, float(App.slot()["env"][0]))           # some take a second to arrive
	App.ping(home if App.engine_id() != "chopper" else 48, 0.5 + minf(rise, 1.5))


func _build_effect() -> void:
	var second: bool = main._second_fx()
	_title.text = "The second effect" if second else "The effect"
	var now := int(App.slot()["fx2" if second else "fx"])
	var names := Array(Fx.NAMES) if App.engine.FULL else Array(Fx.NAMES).slice(0, Fx.PHASER)
	_body.add_child(_choices(names, 5, now, func(i: int):
		App.set_fx(i, second)
		_hear_sound()
		open("effect")))
	_body.add_child(_label(Fx.ABOUT[now] + ".", true, 14))
	if App.engine.FULL:
		_body.add_child(_label("A sound can go through two effects, one after the other: the pages EFFECT and EFFECT 2 above the knobs.", true, 13))


# ------------------------------------------------------------------- drums

func _build_kit() -> void:
	_title.text = "Drums"
	_body.add_child(_heading("Kit"))
	var names: Array = []
	var lit := -1
	for i in App.library.kits.size():
		names.append(App.library.kits[i]["name"])
		if names[i] == String(App.song.get("kit_name", "")):
			lit = i
	_body.add_child(_choices(names, 5, lit, func(i: int):
		App.library.use_kit(names[i])
		if not App.engine.playing:
			App.hit_drum(0)
		open("kit")))
	if lit >= 0:
		_body.add_child(_label(String(App.library.kits[lit]["about"]) + ".", true, 14))
	_body.add_child(_heading("One drum at a time"))
	var pads: Array = []
	for d in Cfg.DRUMS:
		pads.append(App.drum_name(d))
	_body.add_child(_choices(pads, 4, App.sel_drum, func(i: int):
		App.select_drum(i)
		App.hit_drum(i)
		open("kit")))
	var kind := int(App.song["kit"][App.sel_drum][0])
	for group: String in Sounds.KIND_GROUPS:
		var kinds: Array = Sounds.KIND_GROUPS[group]
		var labels: Array = []
		for k in kinds:                             # "Boom Kick" under "Kicks" is just "Boom"
			var short := String(Sounds.KINDS[k])
			for word: String in {"Kicks": ["Kick"], "Snares": ["Snare"], "Claps": ["Clap"], "Hats": ["Hat"]}.get(group, []):
				short = short.trim_suffix(word).strip_edges()
			labels.append(short if short != "" else "Plain")
		var label := _label(group, true, 13)
		label.custom_minimum_size.x = 70
		label.size_flags_horizontal = Control.SIZE_FILL
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var grid := _choices(labels, 8, kinds.find(kind), func(i: int):
			App.set_drum_kind(App.sel_drum, kinds[i])
			App.hit_drum(App.sel_drum)
			open("kit"))
		_body.add_child(_row([label, grid]))
	if Sounds.ABOUT_KINDS.has(kind):
		_body.add_child(_label("%s: %s." % [Sounds.KINDS[kind], Sounds.ABOUT_KINDS[kind]], true, 14))
	var keep := LineEdit.new()
	keep.text = String(App.song.get("kit_name", "Mine"))
	keep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keep.custom_minimum_size.y = 40
	_body.add_child(_row([keep, _button("Save this kit", func():
		Phone.hide_keyboard()
		if keep.text.strip_edges() != "":
			App.library.save_kit(keep.text.strip_edges())
			open("kit"))]))


# ---------------------------------------------------------------- patterns

func _build_pattern() -> void:
	_title.text = "Patterns"
	var names: Array = []
	for i in Cfg.PATTERNS:
		names.append("%d%s" % [i + 1, "" if Patterns.is_empty(App.song["patterns"][i]) else "  *"])
	_body.add_child(_choices(names, 8, int(App.song["pattern"]), func(i: int):
		App.set_pattern(i)
		open("pattern")))
	_body.add_child(_label("A star: something is in there. While music plays, a new pattern waits for the next bar.", true, 13))
	if App.engine.FULL:
		_body.add_child(_heading("How long"))
		var now := Patterns.bars(App.cur_pattern())
		_body.add_child(_choices(["1 bar", "2 bars", "4 bars"], 3, [1, 2, 4].find(now), func(i: int):
			App.set_pattern_bars([1, 2, 4][i])
			open("pattern")))
	_body.add_child(_heading("All of it"))
	_body.add_child(_row([
		_fill(_button("Copy", App.copy_pattern)),
		_fill(_button("Paste", func():
			App.paste_pattern()
			open("pattern"))),
		_fill(_button("Vary the beat", App.vary_pattern)),
		_fill(_button("Clear", func():
			App.clear_pattern("all")
			open("pattern"))),
		_fill(_button("Undo", func():
			App.undo_pattern()
			open("pattern"))),
	]))
	if not App.engine.FULL:
		return
	_body.add_child(_heading("Track %s" % Patterns.TRACK_NAMES[int(App.song["lane"])]))
	_body.add_child(_row([
		_fill(_button("Octave down", _on_track.bind("down"))), _fill(_button("Octave up", _on_track.bind("up"))),
		_fill(_button("One step earlier", _on_track.bind("earlier"))), _fill(_button("One step later", _on_track.bind("later"))),
		_fill(_button("Empty it", _on_track.bind("clear"))),
	]))


## Which knob of the track should get a line to draw?
func _build_moves() -> void:
	var track := int(App.song["lane"])
	_title.text = "A knob that moves by itself"
	_body.add_child(_label("Pick one for track %s, then draw its line. A star: it moves already." % Patterns.TRACK_NAMES[track], true, 14))
	for g: Array in App.movable():
		var ids: Array = g[1]
		var names: Array = []
		for id: int in ids:
			names.append(App.move_name(track, id) + ("  *" if Moves.has(App.cur_pattern(), track, id) else ""))
		_body.add_child(_heading(g[0]))
		_body.add_child(_choices(names, 4, -1, func(i: int):
			if App.add_move(ids[i]):
				main.lines.knob = ids[i]
				close()
				main.lines.queue_redraw()
			else:
				open("moves")))


# ---------------------------------------------------------------- the wall

func _tile(head: String, words: String, tint: Color, hint: String, high: float, action: Callable) -> Tile:
	var t := Tile.new()
	t.head = head
	t.words = words
	t.tint = tint
	t.hint_name = hint
	t.name = hint
	t.custom_minimum_size.y = high
	t.pressed.connect(action)
	return t


func _tiles(columns: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	return g


## Everything that can hang on the wall.
func _build_wall_add() -> void:
	_title.text = "Put up a module"
	for g: Array in Wall.GROUPS:
		_body.add_child(_heading(g[0]))
		var grid := _tiles(4)
		for kind: String in g[2]:
			if kind == "out":                      # it is always there
				continue
			grid.add_child(_tile(Wall.KINDS[kind]["name"], Wall.KINDS[kind]["short"], Wall.TINTS[g[1]], "tile_" + kind, 46.0, func():
				var id: String = App.wall.add(kind)
				if id != "":
					close()
					main.wall.show_module(id, true)))
		while grid.get_child_count() % 4 != 0:
			var gap := Control.new()
			gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(gap)
		_body.add_child(grid)


## Ready-made walls, and one's own.
func _build_walls() -> void:
	_title.text = "Walls"
	_body.add_child(_label("Each of them can be taken apart and built further. UNDO brings back the wall you have now.", true, 14))
	var all: Array = App.wall.list()
	for mine: bool in [false, true]:
		var some := all.filter(func(w: Dictionary) -> bool: return w["mine"] == mine)
		if some.is_empty():
			continue
		if mine:
			_body.add_child(_heading("Yours"))
		var grid := _tiles(3)
		for w: Dictionary in some:
			var id := String(w["id"])
			grid.add_child(_tile(w["name"], w["about"], App.color("hint") if mine else App.color("screen_b"), "wall_" + id, 78.0, func():
				var guest: bool = App.holds_music()
				if App.wall.open(id, guest):
					close()
					main.wall.show_start()
					App.toast.emit(("%s, at the tempo and in the key of your piece." % w["name"]) if guest else "%s. %s." % [w["name"], String(w["about"]).get_slice(".", 0)])))
		while grid.get_child_count() % 3 != 0:
			var gap := Control.new()
			gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(gap)
		_body.add_child(grid)
	_body.add_child(_row([
		_fill(_button("An empty wall", func():
			App.wall.clear()
			close()
			main.wall.show_start())),
	]))
	_body.add_child(_heading("Keep the wall you have now"))
	var keep := LineEdit.new()
	keep.text = "My wall" if String(App.wall.now()["name"]) in ["", "Empty wall", String(Wall.FIRST["name"])] else String(App.wall.now()["name"])
	keep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keep.custom_minimum_size.y = 40
	var row := _row([keep, _button("Save to the list", func():
		Phone.hide_keyboard()
		if keep.text.strip_edges() != "":
			App.wall.keep(keep.text.strip_edges())
			open("walls"))])
	_body.add_child(row)
	var own := all.filter(func(w: Dictionary) -> bool: return w["mine"])
	if not own.is_empty():
		_body.add_child(_label("Your walls are text files. MENU, Mods opens them for changing, or sends them to somebody.", true, 13))


## Formulas to begin with.
const FORMULAS := [
	["Bell", "a is a note, k1 how much metal", "m = sin(6.283 * phase(hz(a) * 3.5))\nout = sin(6.283 * (phase(hz(a)) + k1 * m))"],
	["Crusher", "a is a sound, k1 how many steps are left", "n = 1 + floor(k1 * k1 * 30)\nout = floor(a * n + 0.5) / n"],
	["Robot", "a is a sound, k1 how high the robot", "out = a * sin(6.283 * phase(30 + 600 * k1))"],
	["Duller", "a is a sound. y remembers itself: that is all a filter is", "y = y + (a - y) * k1 * k1\nout = y"],
	["Hold", "whenever b goes up, a is kept", "h = b > 0.5 and was < 0.5 ? a : h\nwas = b\nout = h"],
	["Staircase", "eight steps in two beats, for a pitch", "out = floor((beat * 4) % 8) / 12\nout2 = (beat * 4) % 1 < 0.5"],
	["Two in one", "a saw and its echo from below, k2 mixes them", "f = hz(a)\nout = saw(f) * (1 - k2) + saw(f / 2) * k2"],
	["Chopper", "a is a sound, cut up in time, k1 how short", "out = (beat * 4) % 1 < 0.05 + k1 ? a : 0"],
]

## The formula of a CODE module. Whatever makes sense is heard at once.
func _build_wall_code() -> void:
	var id: String = App.wall.sel
	var m: Dictionary = Wall.find(App.wall.now(), id)
	if not m.has("text"):
		close.call_deferred()
		return
	_title.text = "The formula of " + Wall.title(m)
	var field := TextEdit.new()
	field.name = "formula"
	field.text = String(m["text"])
	field.custom_minimum_size.y = 84
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_font_size_override("font_size", 15)
	field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_body.add_child(field)
	var said := _label("", false, 14)
	said.name = "said"
	var tell := func(wrong: String):
		said.text = "That works." if wrong == "" else wrong
		said.add_theme_color_override("font_color", App.ink(App.color("screen_b" if wrong == "" else "hint"), App.color("panel")))
	tell.call(Formula.compile(field.text)["error"])
	field.text_changed.connect(func(): tell.call(App.wall.set_text(id, field.text)))
	_body.add_child(said)
	_body.add_child(_label("a, b, c are the sockets, k1, k2, k3 the knobs, out, out2, out3 what comes out. Any other name is yours and remembers its value. There are + - * / % ^ < > and or not ? :, and sin cos tanh abs floor sqrt exp2 min max clamp noise t beat, hz(a) for the pitch of a note, phase(f) and saw(f) for something that goes round f times a second.", true, 13))
	_body.add_child(_heading("To begin with"))
	var grid := _tiles(3)
	for f: Array in FORMULAS:
		grid.add_child(_tile(f[0], f[1], Wall.TINTS["space"], "formula_" + String(f[0]).to_lower().replace(" ", "_"), 62.0, func():
			field.text = f[2]
			tell.call(App.wall.set_text(id, f[2]))))
	while grid.get_child_count() % 3 != 0:
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(gap)
	_body.add_child(grid)


func _on_track(what: String) -> void:
	App.remember_pattern()
	var pat := App.cur_pattern()
	var lane := int(App.song["lane"])
	match what:
		"down": Patterns.shift(pat, lane, -12)
		"up": Patterns.shift(pat, lane, 12)
		"earlier": Patterns.rotate_lane(pat, lane, -1)
		"later": Patterns.rotate_lane(pat, lane, 1)
		"clear": App.clear_pattern("notes")
	App._pattern_changed()


func _build_section() -> void:
	var s: Dictionary = App.cur_section()
	_title.text = "Section %d of the song" % (App.sel_section + 1)
	var name_edit := LineEdit.new()
	name_edit.text = String(s.get("name", ""))
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.custom_minimum_size.y = 40
	_body.add_child(_heading("What is it called?"))
	_body.add_child(_row([name_edit, _button("OK", func():
		Phone.hide_keyboard()
		App.rename_section(name_edit.text)
		close())]))
	_body.add_child(_choices(Array(Chain.NAMES), 5, Chain.NAMES.find(String(s.get("name", ""))), func(i: int):
		App.rename_section(Chain.NAMES[i])
		close()))
	_body.add_child(_heading("How it ends"))
	var endings: Array = []
	for e in Chain.ENDINGS:
		endings.append(e[0])
	_body.add_child(_choices(endings, 4, int(s.get("end", 0)), func(i: int):
		App.cur_section()["end"] = i
		App._chain_changed()
		open("section")))
	_body.add_child(_label(["It simply stops and the next one starts.", "A drum fill in the last half bar.", "A cymbal on the first beat of the next section.", "A fill, then the cymbal.",
		"The last beat is silent. A held breath.", "A snare that gets faster and faster.", "Noise that climbs.", "The whole works: roll, rise, silence, cymbal."][int(s.get("end", 0))], true, 14))
	_body.add_child(_heading("The filter over everything but the drums"))
	_body.add_child(_choices(["Leave it alone", "Opens bit by bit", "Closes bit by bit"], 3, int(s.get("sweep", 0)), func(i: int):
		App.cur_section()["sweep"] = i
		App._chain_changed()
		open("section")))


# ------------------------------------------------------------------ styles

func _build_styles() -> void:
	if not App.engine.FULL:
		_body.add_child(_label("Styles need the fast sound engine, which could not be loaded on this computer.", true, 14))
		return
	_body.add_child(_label("Small finished pieces to take apart: beat, bass, chords and a whole song, all made with what is in this instrument. Your own project is saved before one opens.", true, 14))
	var families: Array = []
	for s: Dictionary in App.library.styles:
		var family := String(s.get("family", "")) if not bool(s["mine"]) else "Yours"
		if families.is_empty() or families.back()[0] != family:
			families.append([family, []])
		families.back()[1].append(s)
	for f: Array in families:
		_body.add_child(_heading(f[0]))
		var names: Array = []
		var lit := -1
		for i in f[1].size():
			names.append(String(f[1][i]["name"]))
			if f[1][i]["id"] == _style:
				lit = i
		_body.add_child(_choices(names, 4, lit, func(i: int):
			_style = String(f[1][i]["id"])
			open("styles")))
		if lit >= 0:
			var s: Dictionary = f[1][lit]
			var id := String(s["id"])
			var go := _button("Open it", func():
				close()
				App.open_style(id))
			go.custom_minimum_size.x = 96
			_body.add_child(_row([_label("%s  %d beats a minute." % [String(s.get("about", "")), int(s["bpm"])], false, 14), go]))
	_body.add_child(_heading("Your own"))
	_body.add_child(_label("A style is a text file. Your project can be written down as one too, to read, to change by hand or to send to someone. (Recordings and the tape stay behind.)", true, 14))
	_body.add_child(_row([_fill(_button("Write this project down as a style", func(): _edit(App.library.save_style(App.project_name))))]))


func _build_fam_sounds() -> void:
	var voice: bool = App.part == "voice"
	_title.text = "FAM voices" if voice else "FAM kicks"
	var names := Array(App.fam_sound_names(App.part))
	var at := names.find(App.fam_sound_name())
	if voice:
		_body.add_child(_choices(names, 4, at, func(i: int):
			App.set_fam_sound(i)
			App.taste_fam("voice")
			open("famsound")))
	else:
		var n := FamSounds.KICKS.size()
		_body.add_child(_heading("FM-KICK"))
		_body.add_child(_choices(names.slice(0, n), 6, at, func(i: int):
			App.set_fam_sound(i)
			App.taste_fam("kick")
			open("famsound")))
		_body.add_child(_heading("FAM's own drum"))
		_body.add_child(_choices(names.slice(n), 5, at - n if at >= n else -1, func(i: int):
			App.set_fam_sound(n + i)
			App.taste_fam("kick")
			open("famsound")))
	_body.add_child(_label("Factory sounds by David Amo.", true, 12))


# ------------------------------------------------------------------ learn

func _build_learn() -> void:
	var courses: PackedStringArray = ["play", "theory", "wall", "sound", "genres", "road"]
	var row := _choices(["Play", "Music theory", "The wall", "Talk about sound", "The genres", "Jungle to trance"], 6 if size.x > 840.0 else 3, courses.find(_course), func(i: int):
		_course = courses[i]
		_picked = ""
		open("learn")
		_scroll.set_deferred("scroll_vertical", 0))
	if size.x > 840.0:                           # room for every name: let the long ones have more of it
		for b: Button in row.get_children():
			b.clip_text = false
	_body.add_child(row)
	match _course:
		"theory":
			_body.add_child(_label("How music is written down, why some notes get along, what chords do, and how to write a tune of your own. Everything is played, nothing is learned by heart. The first ten or so lessons of Play are a good start.", true, 14))
			_body.add_child(_heading("Practice: short rounds with new questions every time"))
			var names: Array = []
			for kind: Array in Practice.KINDS:
				names.append("%s, level %d" % [kind[1], lessons.practice_level(kind[0])])
			_body.add_child(_choices(names, 3, Practice.index(_practice) if _practice != "" else -1, func(i: int):
				_practice = String(Practice.KINDS[i][0]) if _practice != String(Practice.KINDS[i][0]) else ""
				open("learn")))
			if _practice != "":
				_body.add_child(_practice_card(_practice))
			_body.add_child(_button("Word list", open.bind("words")))
		"wall":
			_body.add_child(_label("Modules and cables: you build the instrument yourself, from the first hum to a wall that plays on its own. It helps to know what a note is; everything else is explained. Headphones are a good idea.", true, 14))
			_body.add_child(_button("Word list: what all of this is called elsewhere", open.bind("words")))
		"sound":
			_body.add_child(_label("Words for what you hear, so you can say what to change. Mostly listening: two versions, one difference. No playing skills needed. Use headphones; a phone's speaker leaves out the bass.", true, 14))
			_body.add_child(_button("Word list", open.bind("words")))
		"genres":
			_body.add_child(_label("How the racer's kind of music is put together: which layers, for how many bars, and what happens in between. Then the styles next door. You get a map of each song and can tap it. Use headphones.", true, 14))
		"road":
			_body.add_child(_label("A walk from jungle through rave, trance, house and acid to techno. Every lesson opens a small finished piece in that style, and you change it with your own hands: beat, bass, sound and song.", true, 14))
		_:
			_body.add_child(_label("Each lesson takes a few minutes. The instrument listens while you play and moves on when you get it. New to all this? Start at the top.", true, 14))
	var shown: Array = lessons.in_course(_course)
	var suggested: String = lessons.suggested(_course)
	if _picked == "" or not shown.any(func(l: Dictionary) -> bool: return l["id"] == _picked):
		_picked = suggested
	var unit := ""
	var number := 0
	var lit: Button = null
	for l in shown:
		if String(l["unit"]) != unit:
			unit = String(l["unit"])
			_body.add_child(_heading(unit))
		number += 1
		var id := String(l["id"])
		var open_now := id == _picked
		var b := LessonRow.new()
		b.done = lessons.is_done(id)
		b.text = "%d.  %s" % [number, String(l["title"])]
		b.custom_minimum_size.y = 40
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		b.pressed.connect(func():
			_picked = id
			open("learn"))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.button_pressed = open_now
		b.clip_text = true
		_body.add_child(b)
		if open_now:
			lit = b
			var start := _button("Start", func():
				close()
				lessons.start(id))
			start.custom_minimum_size.x = 96
			var about := _label("%s  About %d minutes." % [String(l.get("summary", "")), int(l.get("minutes", 3))], false, 14)
			_body.add_child(_row([about, start]))
	if lit != null and _picked != String(shown[0]["id"]):
		await get_tree().process_frame
		await get_tree().process_frame
		if is_instance_valid(lit) and lit.is_inside_tree():
			_scroll.scroll_vertical = maxi(int(lit.position.y) - 60, 0)


## What a practice round is about, its level, and a way in.
func _practice_card(id: String) -> Control:
	var kind: Array = Practice.KINDS[Practice.index(id)]
	var level: int = lessons.practice_level(id)
	var words := _label("%s Level %d of %d: %s." % [kind[2], level, Practice.levels(id), String(kind[3][level - 1]).to_lower()], false, 14)
	var less := _button("Easier", func():
		lessons.set_practice_level(id, level - 1)
		open("learn"))
	less.disabled = level <= 1
	var more := _button("Harder", func():
		lessons.set_practice_level(id, level + 1)
		open("learn"))
	more.disabled = level >= Practice.levels(id)
	var go := _button("Start", func():
		close()
		lessons.practice(id))
	go.custom_minimum_size.x = 96
	return _row([words, less, more, go])


## The words of a course, each with a way back to the lesson that plays it.
func _build_words() -> void:
	_title.text = "Word list"
	var data = Files.read_json("res://lessons/words%s.json" % {"theory": "_theory", "wall": "_wall"}.get(_course, ""))
	_body.add_child(_button("Back to the lessons", open.bind("learn")))
	for group: Dictionary in data["groups"]:
		_body.add_child(_heading(group["name"]))
		for w: Dictionary in group["words"]:
			var name_label := _label(w["word"], false, 15)
			name_label.size_flags_horizontal = Control.SIZE_FILL
			name_label.custom_minimum_size.x = 118
			var line := String(w["means"])
			if w.has("opposite"):
				line += " Opposite: %s." % w["opposite"]
			var row := _row([name_label, _label(line, true, 14)])
			if w.has("lesson"):
				var id := String(w["lesson"])
				var b := _button("Hear", func():
					close()
					lessons.start(id))
				b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				row.add_child(b)
			_body.add_child(row)


# ---------------------------------------------------------------- project

func _build_file() -> void:
	var name_edit := LineEdit.new()
	name_edit.text = App.project_name
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.placeholder_text = "project name"
	name_edit.custom_minimum_size.y = 40
	var new_btn := _button("New", Callable())
	new_btn.pressed.connect(func():
		# starting over wipes the tape, so ask twice
		if new_btn.text == "New":
			new_btn.text = "Erase everything?"
		else:
			App.new_project()
			close())
	_body.add_child(_row([name_edit, _button("Save", func():
		Phone.hide_keyboard()
		await App.save_project(name_edit.text)
		if visible and _which == "file":
			open("file")), new_btn]))
	var projects: PackedStringArray = App.list_projects()
	if not projects.is_empty():
		_body.add_child(_heading("Saved projects"))
		for p in projects:
			var b := _fill(_button(p, func():
				close()
				App.load_project(p)))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var drop := _button("Delete", Callable())
			drop.pressed.connect(func():
				if drop.text == "Delete":
					drop.text = "Sure?"
				else:
					App.delete_project(p)
					open("file"))
			_body.add_child(_row([b, drop]))
	_body.add_child(_heading("Pass it on"))
	_body.add_child(_label("A project file holds everything: sounds, patterns and tape. Send it to another phone and open it there.", true, 13))
	var pass_row := _row()
	_body.add_child(pass_row)
	pass_row.add_child(_fill(_button("Send this project", func(): App.send_project())))
	pass_row.add_child(_fill(_button("Open a project file", func():
		if not Phone.pick("Open a Sprocket project", PackedStringArray(["*.sprocket,*.zip;Sprocket project;application/zip,application/octet-stream"]), func(path: String):
			close()
			App.open_project_file(path)):
			App.toast.emit("This system has no file picker."))))


# ----------------------------------------------------------------- export

func _build_export() -> void:
	var song: bool = App.has_song()
	if song:
		_body.add_child(_choices(["The song from SONG", "Only the loop" if bool(App.song["loop_on"]) else "Only the tape"], 2, 0 if _whole_song else 1, func(i: int):
			_whole_song = i == 0
			open("export")))
	song = song and _whole_song
	var looped := bool(App.song["loop_on"]) and not song
	var what := "the whole song" if song else ("the loop, played %d times" % _laps if looped else "the whole tape")
	_body.add_child(_label("Makes a finished stereo WAV file of %s (%.0f seconds), with every effect and echo." % [what, App.export_length(_laps, song) / float(Cfg.SR)], true, 14))
	if looped:
		_body.add_child(_heading("How many times round the loop"))
		var laps := [1, 2, 4, 8, 16]
		_body.add_child(_choices(["1", "2", "4", "8", "16"], 5, laps.find(_laps), func(i: int):
			_laps = laps[i]
			open("export")))
	_body.add_child(_row([_fill(_button("Export WAV", func():
		close()
		if await App.export_wav("", _laps, song) != "" and not visible:
			open("export")))]))
	if App.engine.FULL:
		_body.add_child(_heading("For other music programs"))
		_body.add_child(_row([
			_fill(_button("Every part as its own WAV", func():
				close()
				if await App.export_parts(_laps, song) != "" and not visible:
					open("export"))),
			_fill(_button("The notes as a MIDI file", func():
				if App.export_midi(song, _laps * int(App.song["loop_bars"])) != "":
					open("export"))),
		]))
	if App.last_export == "" or not FileAccess.file_exists(App.last_export):
		return
	_body.add_child(_heading("Last export"))
	_body.add_child(_label(App.last_export.get_file(), false, 15))
	var row := _row()
	_body.add_child(row)
	if Phone.on_phone():
		if Phone.can_share():
			row.add_child(_fill(_button("Share", func():
				if not Phone.share(App.last_export, _mime(App.last_export), App.last_export.get_file()):
					App.toast.emit("Sharing did not work. Try Save a copy."))))
		row.add_child(_fill(_button("Save a copy", func():
			Phone.save_copy(App.last_export, App.last_export.get_file(), PackedStringArray(["*.%s;%s" % [App.last_export.get_extension(), {"wav": "WAV audio;audio/x-wav", "zip": "Zip file;application/zip", "mid": "MIDI file;audio/midi"}.get(App.last_export.get_extension(), "File;application/octet-stream")]]), func(ok: bool):
				App.toast.emit("Saved." if ok else "Could not save it there.")))))
	else:
		_body.add_child(_label(App.last_export, true, 12))
		row.add_child(_fill(_button("Show in folder", func(): App.show_outside(App.last_export, true))))


static func _mime(path: String) -> String:
	return {"wav": "audio/wav", "zip": "application/zip", "mid": "audio/midi"}.get(path.get_extension(), "application/octet-stream")


# ---------------------------------------------------------------- sampler

func _build_sampler() -> void:
	var seconds: float = App.sample_snapshot().size() / float(Cfg.SR)
	var chosen := "%d, %s" % [int(App.song["slot"]) + 1, String(App.slot()["name"])]
	if App.engine_id() in ["sampler", "chopper"]:
		_body.add_child(_label("The Sampler plays any recorded sound on the keys, the Chopper cuts it into slices. The recording in sound %s is %.1f seconds long." % [chosen, seconds], true, 14))
	else:
		_body.add_child(_label("The Sampler plays any recorded sound on the keys, the Chopper cuts it into slices. A recording goes into the chosen sound (%s), which then becomes a Sampler." % chosen, true, 14))
	var row := _row()
	_body.add_child(row)
	row.add_child(_fill(_button("Stop recording" if App.mic_recording else "Record a sound", func():
		if App.mic_recording:
			App.mic_stop()
		else:
			App.mic_start()
		open("sampler"))))
	row.add_child(_fill(_button("Load a WAV file", _pick_sample)))
	row.add_child(_fill(_button("Play it on the keys", func():
		App.set_mode("synth")
		if not App.engine_id() in ["sampler", "chopper"]:
			App.set_slot(7)
			App.set_engine("sampler")
		close())))
	if App.engine.FULL:
		row = _row()
		_body.add_child(row)
		row.add_child(_fill(_button("Chop it up", func():
			App.set_mode("synth")
			App.set_engine("chopper")
			App.set_octave(3)
			close())))
		row.add_child(_fill(_button("Chop the beat of this pattern", func():
			App.set_engine("chopper")
			if App.drums_to_sample():
				App.set_mode("synth")
				App.set_octave(3)
				close()
				App.toast.emit("The keys now play slices of your own beat."))))
	if App.mic_recording:
		_body.add_child(_label("Listening. Sing, clap, tap a glass (10 seconds at most), then stop.", false, 15))


func _pick_sample() -> void:
	if Phone.pick("Choose a WAV file", PackedStringArray(["*.wav;WAV audio;audio/x-wav,audio/wav"]), _load_sample):
		return
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.deleting_enabled = false            # this is for choosing, not for tidying up
		_file_dialog.folder_creation_enabled = false
		var music := OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
		if DirAccess.dir_exists_absolute(music):
			_file_dialog.current_dir = music
		_file_dialog.filters = PackedStringArray(["*.wav ; WAV audio"])
		_file_dialog.size = Vector2i(760, 520)
		_file_dialog.file_selected.connect(_load_sample)
		add_child(_file_dialog)
	_file_dialog.popup_centered()


func _load_sample(path: String) -> void:
	App.load_sample_file(path)
	if visible:
		open("sampler")


# ------------------------------------------------------------------- mods

func _build_mods() -> void:
	_body.add_child(_label("Every screen on this device is a small script, and you can write your own. Tap the device's screen to flip between the working screen and the visual chosen here.", true, 14))
	var ids: PackedStringArray = App.mods.visuals()
	var names: Array = []
	for id in ids:
		names.append(String(App.mods.screens[id]["title"]) + (" *" if App.mods.screens[id]["user"] else ""))
	_body.add_child(_heading("Visual"))
	_body.add_child(_choices(names, 3, ids.find(screen.current_visual()), func(i: int):
		App.settings["visual"] = ids[i]
		App.save_settings()
		screen.set_visual(true)
		open("mods")))
	_body.add_child(_heading("Colors"))
	var theme_ids: Array = App.mods.themes.keys()
	var theme_names: Array = []
	for id in theme_ids:
		theme_names.append(String(App.mods.themes[id].get("name", id)))
	_body.add_child(_choices(theme_names, 3, theme_ids.find(String(App.settings["theme"])), func(i: int):
		App.set_theme(String(theme_ids[i]))
		App.save_settings()
		open("mods")))
	_body.add_child(_heading("Your own files"))
	for f: Array in App.mods.user_files():
		var path := "%s/%s/%s" % [App.mods.USER_DIR, f[0], f[1]]
		var b := _fill(_button("%s   (%s)" % [f[1], String(f[0]).trim_suffix("s")], _edit.bind(path)))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var line := _row([b])
		if Phone.can_share():
			line.add_child(_button("Send", func(): Phone.share(path, "text/plain", f[1])))
		var drop := _button("Delete", Callable())
		drop.pressed.connect(func():
			if drop.text == "Delete":
				drop.text = "Sure?"
			else:
				DirAccess.remove_absolute(path)
				_reload_mods())
		line.add_child(drop)
		_body.add_child(line)
	var add := _row()
	_body.add_child(add)
	add.add_child(_fill(_button("New screen", func(): _new_file("screens", "my_screen", ".gd", App.mods.STARTER.replace("My First Screen", "My Screen")))))
	add.add_child(_fill(_button("New colors", func(): _new_file("themes", "my_colors", ".json", App.mods.STARTER_THEME))))
	if App.engine.FULL:
		add.add_child(_fill(_button("This project as a style", func(): _edit(App.library.save_style(App.project_name)))))
	add.add_child(_fill(_button("Add a file", func():
		Phone.pick("Add a screen, colors, lesson, style, sound, kit or wall", PackedStringArray(["*.gd,*.json;Sprocket mods;text/plain,application/json,application/octet-stream,text/*"]), _import_mod))))
	var more := _row()
	_body.add_child(more)
	if not Phone.on_phone():
		more.add_child(_fill(_button("Open folder", func(): App.show_outside(App.mods.user_path()))))
	more.add_child(_fill(_button("Reload all", _reload_mods)))
	var replaced: PackedStringArray = []
	for id in App.mods.screens:
		var e: Dictionary = App.mods.screens[id]
		if e["user"] and e["kind"] != "visual":
			replaced.append("%s replaces the %s screen" % [e["title"], e["kind"]])
	if not replaced.is_empty():
		_body.add_child(_label("\n".join(replaced), true, 13))
	var wrong: PackedStringArray = App.mods.errors + App.library.errors
	if not wrong.is_empty():
		var err := _label("\n".join(wrong), false, 13)
		err.add_theme_color_override("font_color", App.color("rec"))
		_body.add_child(err)


func _reload_mods() -> void:
	App.mods.scan()
	App.library.scan()
	lessons.load_all()
	App.set_theme(String(App.settings["theme"]))
	App.changed.emit("mods")
	App.toast.emit("Mods reloaded.")
	open("mods")


func _new_file(folder: String, base: String, ext: String, text: String) -> void:
	var path := ""
	var i := 1
	while path == "" or FileAccess.file_exists(path):
		path = "%s/%s/%s%s%s" % [App.mods.USER_DIR, folder, base, "" if i == 1 else "_%d" % i, ext]
		i += 1
	Files.write_text(path, text)
	_edit(path)


func _import_mod(from: String) -> void:
	var file := from.uri_decode().get_file()
	if file.contains(":"):
		file = file.get_slice(":", file.get_slice_count(":") - 1).get_file()
	var text := FileAccess.get_file_as_string(from)
	if text == "":
		App.toast.emit("Could not read that file.")
		return
	var folder: String = Mods.folder_for(text)
	if folder == "":
		App.toast.emit("That is not a screen, colors, a lesson, a style, a sound, a kit or a wall.")
		return
	var ext := ".gd" if folder == "screens" else ".json"
	Files.write_text("%s/%s/%s%s" % [App.mods.USER_DIR, folder, Files.safe_name(file.get_basename()).replace(" ", "_"), ext], text)
	_reload_mods()


func _edit(path: String) -> void:
	_edit_path = path
	open("edit")


func _build_editor() -> void:
	_title.text = _edit_path.get_file()
	var tools := _row()
	_body.add_child(tools)
	tools.add_child(_fill(_button("Save and run", _save_and_run)))
	for mark: String in ["Tab", "(", ")", ":", "\"", "="]:
		var b := _button(mark, func():
			if _editor != null:
				_editor.insert_text_at_caret("\t" if mark == "Tab" else mark)
				_editor.grab_focus())
		b.focus_mode = Control.FOCUS_NONE
		tools.add_child(b)
	_editor = TextEdit.new()
	_editor.text = FileAccess.get_file_as_string(_edit_path)
	_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_editor.custom_minimum_size.y = 230
	_editor.add_theme_font_size_override("font_size", 13)
	_editor.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	_editor.scroll_smooth = true
	_body.add_child(_editor)


func _keep_edit() -> void:
	if _editor != null and _edit_path != "":
		Files.write_text(_edit_path, _editor.text)


func _save_and_run() -> void:
	Phone.hide_keyboard()
	_keep_edit()
	var text := _editor.text
	_on_message("")
	if _edit_path.ends_with(".gd"):
		var problem: String = Mods.check_script(text)
		if problem != "":
			_on_problem(problem)
			return
	elif not (JSON.parse_string(text) is Dictionary):
		_on_problem("This is not valid JSON yet. Look for a missing comma or quote.")
		return
	App.mods.scan()
	App.library.scan()
	lessons.load_all()
	var id := _edit_path.get_file().get_basename()
	if _edit_path.contains("/screens/") and App.mods.screens.has(id):
		if App.mods.screens[id]["kind"] == "visual":
			App.settings["visual"] = id
			App.save_settings()
			App.changed.emit("mods")
			screen.set_visual(true)
		else:
			App.changed.emit("mods")
			screen.set_visual(false)
		close()
		App.toast.emit("%s is running. MENU, Mods brings you back to it." % App.mods.screens[id]["title"])
	elif _edit_path.contains("/themes/"):
		App.set_theme(id)
		App.save_settings()
		close()
	elif _edit_path.contains("/styles/"):
		for w in App.library.errors:
			if w.begins_with(id):
				_on_problem(w)
				return
		var mine: Array = App.library.styles.filter(func(s: Dictionary) -> bool: return s["mine"] and s["id"] in [id, "my_" + id])
		if not mine.is_empty():
			close()
			App.open_style(String(mine[0]["id"]))
	elif _edit_path.contains("/sounds/") or _edit_path.contains("/kits/"):
		var name := String((JSON.parse_string(text) as Dictionary).get("name", id))
		if App.library.use_sound(name) if _edit_path.contains("/sounds/") else App.library.use_kit(name):
			close()
			App.toast.emit("\"%s\" is loaded." % name)
	elif _edit_path.contains("/walls/"):
		var wrong: Array = []
		Wall.from_file(JSON.parse_string(text), wrong)
		if not wrong.is_empty():
			_on_problem(wrong[0])
			return
		close()
		App.set_mode("wall")
		App.wall.open("my:" + id, App.holds_music())
		main.wall.show_start()
	else:
		App.changed.emit("mods")
		open("learn")


# ----------------------------------------------------------------- set-up

func _build_setup() -> void:
	_body.add_child(_heading("Keys"))
	var widths := [0, 8, 10, 12, 15]
	_body.add_child(_choices(["Automatic", "Widest", "Wide", "Medium", "Two octaves"], 5, widths.find(int(App.settings.get("keys_wide", 0))), func(i: int):
		App.settings["keys_wide"] = widths[i]
		App.save_settings()
		main.fit()
		open("setup")))
	var toggles := _row()
	_body.add_child(toggles)
	if Phone.on_phone():
		toggles.add_child(_fill(_toggle("Buzz when touched", "buzz")))
	else:
		toggles.add_child(_fill(_toggle("Letters on the keys", "key_labels")))
	_body.add_child(_heading("Sound"))
	var e = App.engine
	var report := ""
	if App.fast_output:
		report = "Using this phone's low-delay sound%s. From touch to sound: about %d milliseconds." % [
			"" if e.fast_output_info(7) != 0.0 else " (the phone did not grant its fastest path)", int(round(App.sound_delay() * 1000.0))]
	elif e.FULL:
		report = "From key to sound: about %d milliseconds. The engine uses %.1f%% of one processor core." % [int(round(App.sound_delay() * 1000.0)), float(e.cpu_load) * 100.0]
	else:
		report = "The fast sound engine could not be loaded on this computer, so the original one is playing. FAM and the FX pads need the fast one."
	_body.add_child(_label(report, true, 13))
	if not e.FULL:
		var buffer := int(App.settings["buffer"])
		var sizes := [768, 1280, 2048, 3072]
		_body.add_child(_label("A bigger buffer cures crackling but makes keys feel slower.", true, 13))
		_body.add_child(_choices(["17 ms", "29 ms", "46 ms", "70 ms"], 4, sizes.find(buffer), func(i: int):
			App.settings["buffer"] = sizes[i]
			e.target_fill = sizes[i]
			App.update_latency()
			App.save_settings()
			open("setup")))
	if App.engine.FULL:
		_body.add_child(_heading("Home-made controllers"))
		_body.add_child(_row([_fill(_button("Listen for controllers on the Wi-Fi: %s" % ("on" if App.box.on else "off"), func():
			App.box.set_on(not App.box.on)
			App.save_settings()
			open("setup")))]))
		if App.box.on:
			var who: PackedStringArray = App.box.friends()
			_body.add_child(_label("Send lines of text to %s, UDP port %d, for example: knob 1 0.5. %s" % [
				App.box.address() if App.box.address() != "" else "this device (it is not on a Wi-Fi network now)", App.box.PORT,
				"Plugged in: %s." % ", ".join(who) if not who.is_empty() else "Nobody is there yet."], false, 14))
		else:
			_body.add_child(_label(App.box.problem if App.box.problem != "" else "An ESP32 with a few knobs, or wires in a row of bananas, can play Sprocket. The hardware folder of the project has the sketches. While this is on, anything on the same Wi-Fi can play notes, turn knobs and press PLAY. It cannot reach files or settings.", true, 13))
	if not Phone.on_phone():
		_body.add_child(_heading("MIDI"))
		var midi: PackedStringArray = App.midi.devices
		_body.add_child(_label(("Found: %s. " % ", ".join(midi) if not midi.is_empty() else "No MIDI keyboard was plugged in when Sprocket started. ") + "Channel 10 plays the drums. The first four knobs you turn become the four on the screen.", true, 13))
		if not (App.settings.get("midi_knobs", []) as Array).is_empty():
			_body.add_child(_row([_button("Forget those knobs", func():
				App.midi.forget_knobs()
				App.save_settings()
				open("setup"))]))
	_body.add_child(_heading("Do your recordings land off the beat?"))
	var trims := [-30.0, -15.0, 0.0, 15.0, 30.0, 60.0]
	_body.add_child(_choices(["30 later", "15 later", "Just right", "15 earlier", "30 earlier", "60 earlier"], 6, trims.find(float(App.settings["latency_trim_ms"])), func(i: int):
		App.settings["latency_trim_ms"] = trims[i]
		App.update_latency()
		App.save_settings()
		open("setup")))
	_body.add_child(_label("Milliseconds to shift what you play by hand on tape. Bluetooth headphones add a delay no app can remove; use the speaker or a cable to play, and Bluetooth to listen.", true, 13))


func _toggle(text: String, key: String) -> Button:
	var b := _button("%s: %s" % [text, "on" if bool(App.settings.get(key, true)) else "off"], func():
		App.settings[key] = not bool(App.settings.get(key, true))
		App.save_settings()
		App.changed.emit("scale")
		open("setup"))
	return b


# ------------------------------------------------------------------ about

func _build_about() -> void:
	var head := Logo.new()
	head.custom_minimum_size.y = 74
	_body.add_child(head)
	_body.add_child(_heading("David Amo"))
	_body.add_child(_label("FAM's voice and drum, its factory sounds and its dice come from MY-FAM. The kicks, the rhythm makers and all the FX pads come from FM-KICK. Both are instruments by David Amo, free under the Mozilla Public License 2.0, and Sprocket keeps his files under that license. He used fast math by Charles Vestal.", false, 14))
	_body.add_child(_row([
		_fill(_button("MY-FAM", func(): App.show_outside("https://github.com/davidamomusic/my-fam"))),
		_fill(_button("FM-KICK", func(): App.show_outside("https://github.com/davidamomusic/fm-kick"))),
	]))
	_body.add_child(_heading("Godot Engine, and the signs on the sheet music"))
	_body.add_child(_label("Made with Godot, free under the MIT license. Clefs, notes and rests are a selection from Leland, the music font of MuseScore, free under the SIL Open Font License. They go by another name here because that license asks for it.", false, 14))
	_body.add_child(_row([
		_button("License of David Amo's parts", _show_text.bind("res://core/amo/LICENSE", "Mozilla Public License 2.0")),
		_button("License of the signs", _show_text.bind("res://ui/notes.license.txt", "SIL Open Font License 1.1")),
		_button("Godot's licenses", _show_text.bind("", "Godot Engine")),
	]))


func _show_text(path: String, heading: String) -> void:
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	_title.text = heading
	var text := FileAccess.get_file_as_string(path) if path != "" else ""
	if path == "":
		text = Engine.get_license_text() + "\n\n"
		for part in Engine.get_copyright_info():
			text += String(part["name"]) + "\n"
			for p in part["parts"]:
				text += "  " + ", ".join(p["copyright"]) + "  (" + String(p["license"]) + ")\n"
	_body.add_child(_label(text, true, 12))
	_scroll.scroll_vertical = 0
