extends Control
## Lays out the device and keeps every control in step with the App.
##
## One layout for every screen: modes down the left edge, record and play down
## the right edge, and between them the notes strip, the screen, the knobs, a
## row of controls for the current mode, and the keys (or pads, or steps).
## Sizes are worked out from how big the screen really is, so that on a phone
## everything stays wide enough for a finger.

const W = preload("res://ui/widgets.gd")
const Draw = preload("res://ui/draw.gd")
const ScreenView = preload("res://ui/screen_view.gd")
const InfoBar = preload("res://ui/info_bar.gd")
const Panels = preload("res://ui/panels.gd")
const LessonPlayer = preload("res://ui/lesson_player.gd")
const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")
const Song = preload("res://core/song.gd")
const Fx = preload("res://core/audio/fx.gd")
const Fam = preload("res://core/fam.gd")
const Rack = preload("res://core/rack.gd")
const Phone = preload("res://core/phone.gd")
const Shapes = preload("res://core/shapes.gd")
const SongMap = preload("res://ui/song_map.gd")
const Grid = preload("res://ui/grid.gd")
const LinesView = preload("res://ui/lines_view.gd")
const Tricks = preload("res://ui/tricks.gd")
const PatchBay = preload("res://ui/patch_bay.gd")
const WallView = preload("res://ui/wall_view.gd")
const Moves = preload("res://core/moves.gd")
const SongStrip = preload("res://ui/song_strip.gd")
const Faders = preload("res://ui/faders.gd")
const Score = preload("res://ui/score.gd")
const Melody = preload("res://core/music/melody.gd")
const Notation = preload("res://core/music/notation.gd")
const Patterns = preload("res://core/patterns.gd")
const Chain = preload("res://core/chain.gd")

var lessons: LessonPlayer
var info: InfoBar
var screen: ScreenView
var panels: Panels
var knobs: Array[W.Knob] = []
var tabs: W.Tabs
var mode_btns: Dictionary = {}
var btn_rec: W.Btn
var btn_play: W.Btn
var btn_stop: W.Btn
var btn_loop: W.Btn
var btn_click: W.Btn
var btn_menu: W.Btn
var tempo: W.Tempo
var context: Control
var ctx: Dictionary = {}
var keys: W.Keys
var pads: W.Pads
var lanes: W.Lanes
var cables: W.Cables
var ruler: W.Ruler
var dice: W.DiceBox
var fxpads: W.FxPads
var song_map: SongMap
var grid: Grid
var grid_bar: Control
var strip: SongStrip
var faders: Faders
## A sheet of music in place of the screen and the knobs, and the buttons for an answer.
var score: Score
var choices: Control
## The big grid shows the track as sheet music instead of squares, or the
## movements of its knobs.
var paper := false
var lines_on := false
var lines: LinesView
var tricks: Tricks                   # what can be done to the tape afterwards
var bay: PatchBay                    # the patch cables of the sound
var wall: WallView                   # the wall of modules

## True for the phone layout.
var compact := false
## Room taken by the camera hole and rounded corners: left, top, right, bottom.
var insets := Vector4.ZERO
## Pretend to be a phone (for pictures and tests): --phone=2424x1080@420,130
var _pretend := ""
var _safe := Rect2i()
var _look_again := 0
var _rec_state := -1
var _play_state := -1
var _tray := Rect2()
var _bezel := Rect2()
var _bed := Rect2()                  # where the keys lie in the other modes
var _hall := Rect2()                 # all the room under the strip, for the wall
var _sheet := Rect2()
var _leave_at := 0
var _touched_at := 0
var _awake := true
var _ctx_part := ""
var _pointed := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--phone="):
			_pretend = a.trim_prefix("--phone=")
			Phone.pretend = true
	if OS.get_name() == "Android":
		# touches are looked at 140 times a second, but a picture is drawn only
		# when something on it has changed: that is most of the battery
		OS.low_processor_usage_mode = true
	lessons = LessonPlayer.new()
	lessons.name = "Lessons"
	add_child(lessons)

	info = InfoBar.new()
	info.lessons = lessons
	add_child(info)
	screen = ScreenView.new()
	add_child(screen)
	bay = PatchBay.new()                     # (under the names of the pages, which stay where they are)
	add_child(bay)
	for i in 4:
		var k := W.Knob.new(i)
		k.turned.connect(func(v: float): App.set_knob(i, v))
		k.taken.connect(App.grab_knob.bind(i))
		k.let_go.connect(App.release_knob.bind(i))
		add_child(k)
		knobs.append(k)
	tabs = W.Tabs.new()
	tabs.picked.connect(App.set_page)
	add_child(tabs)

	for m in App.MODES:
		var b := _rail_btn(String(App.MODE_TITLES[m]), m, "mode_" + m)
		b.hit.connect(func(): App.set_mode(m))
		mode_btns[m] = b
	btn_rec = _rail_btn("REC", "rec", "rec")
	btn_rec.accent = "rec"
	btn_rec.hit.connect(App.toggle_record)
	btn_play = _rail_btn("PLAY", "play", "play")
	btn_play.accent = "play"
	btn_play.hit.connect(App.toggle_play)
	btn_stop = _rail_btn("STOP", "stop", "stop")
	btn_stop.hit.connect(App.stop)
	btn_loop = _rail_btn("LOOP", "loop", "loop")
	btn_loop.hit.connect(func():
		if App.mode == "song":
			App.set_song_loop(not bool(App.song.get("song_loop", false)))
		else:
			App.set_loop_on(not bool(App.song["loop_on"])))
	btn_click = _rail_btn("CLICK", "click", "click")
	btn_click.hit.connect(func(): App.set_metronome(not bool(App.song["metronome"])))
	tempo = W.Tempo.new()
	add_child(tempo)
	btn_menu = _rail_btn("MENU", "menu", "menu")
	btn_menu.hit.connect(func(): panels.open("menu"))

	context = Control.new()
	context.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(context)
	keys = W.Keys.new()
	ruler = W.Ruler.new()
	pads = W.Pads.new()
	lanes = W.Lanes.new()
	cables = W.Cables.new()
	dice = W.DiceBox.new()
	fxpads = W.FxPads.new()
	tricks = Tricks.new()
	lines = LinesView.new()
	lines.want_knob.connect(func(): panels.open("moves"))
	grid = Grid.new()
	grid_bar = Control.new()
	grid_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(grid_bar)
	strip = SongStrip.new()
	faders = Faders.new()
	song_map = SongMap.new()
	song_map.section_hit.connect(lessons.map_section)
	song_map.row_hit.connect(lessons.map_row)
	song_map.cell_hit.connect(lessons.map_cell)
	song_map.flip_hit.connect(lessons.map_flip)
	song_map.copy_hit.connect(lessons.map_copy)
	score = Score.new()
	score.staff_hit.connect(lessons.staff_hit)
	score.picture_hit.connect(lessons.picture_hit)
	wall = WallView.new()
	choices = Control.new()
	choices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c: Control in [wall, keys, ruler, pads, lanes, cables, dice, fxpads, strip, faders, tricks, grid, lines, song_map, score, choices]:
		add_child(c)

	panels = Panels.new()
	panels.lessons = lessons
	panels.screen = screen
	panels.main = self
	add_child(panels)

	App.changed.connect(_on_changed)
	App.request_view.connect(screen.set_visual)
	lessons.updated.connect(_on_lesson)
	get_tree().root.size_changed.connect(fit)
	fit()
	_refresh_all()

	var args := OS.get_cmdline_user_args()
	# test helpers: "-- --tour=<folder>" takes screenshots, "-- --solve" plays every lesson
	for a in args:
		var helper := ""
		if a.begins_with("--tour"):
			helper = "res://tests/tour.gd"
		elif a.begins_with("--solve"):
			helper = "res://tests/lesson_solver.gd"
		elif a.begins_with("--selftest"):
			helper = "res://tests/selftest.gd"
		if helper != "":
			App.testing = true
			var node: Node = load(helper).new()
			node.set("main", self)
			node.set("arg", a)
			add_child(node)
	if not App.testing and (App.settings["lessons_done"] as Dictionary).is_empty() and not bool(App.settings.get("welcomed", false)):
		App.settings["welcomed"] = true
		App.save_settings()
		panels.open("learn")


func _rail_btn(text: String, glyph: String, hint: String) -> W.Btn:
	var b := W.Btn.new(text, hint)
	b.glyph = glyph
	b.tall = true
	add_child(b)
	return b


# --------------------------------------------------------------- the layout

## Work out how big one drawing unit is, then place everything.
func fit() -> void:
	var win := get_tree().root
	var px := Vector2(win.size)
	if px.x < 8.0 or px.y < 8.0:
		return
	var dpi := float(DisplayServer.screen_get_dpi())
	var phone := Phone.on_phone()
	var cut := Vector4.ZERO
	if _pretend != "":
		# WxH@dpi,hole : the picture is drawn at whatever size the window has
		var parts := _pretend.replace("x", ",").replace("@", ",").split(",")
		phone = true
		dpi = float(parts[2]) * px.y / float(parts[1])
		cut.x = float(parts[3]) * px.y / float(parts[1]) if parts.size() > 3 else 0.0
	elif phone:
		_safe = DisplayServer.get_display_safe_area()
		if _safe.size.x > 0 and _safe.size.y > 0:
			cut = Vector4(_safe.position.x, _safe.position.y, px.x - _safe.end.x, px.y - _safe.end.y)
	# on a phone one unit is a "dp", 0.16 mm; a big tablet or a computer gets a 720-unit canvas
	var unit := maxf(dpi, 60.0) / 160.0
	compact = phone and px.y / unit < 560.0
	if compact:
		unit = px.y / clampf(px.y / unit, 392.0, 440.0)
	else:
		unit = minf(px.y / 720.0, px.x / 1160.0)
	Shapes.pixels = unit
	win.content_scale_size = Vector2i(roundi(px.x / unit), roundi(px.y / unit))
	var edge := 14.0 if compact else 0.0          # rounded corners eat into the ends
	insets = Vector4(
		maxf(maxf(cut.x, 0.0) / unit, edge), maxf(cut.y, 0.0) / unit,
		maxf(maxf(cut.z, 0.0) / unit, edge), maxf(cut.w, 0.0) / unit)
	arrange(px / unit)


func _put(c: Control, r: Rect2) -> void:
	c.position = r.position
	c.size = r.size
	c.queue_redraw()


func arrange(area: Vector2) -> void:
	var gap := 5.0 if compact else 9.0
	var pad := 6.0 if compact else 14.0
	var l := insets.x + (0.0 if compact else pad)
	var r := area.x - insets.z - (0.0 if compact else pad)
	var t := insets.y + pad
	var b := area.y - insets.w - pad
	var rail := 60.0 if compact else 96.0
	var teaching: bool = lessons.active()
	var notes := (66.0 if teaching else 38.0) if compact else (84.0 if teaching else 60.0)
	var row := 42.0 if compact else 48.0
	var bed := clampf((b - t) * 0.315, 116.0, 250.0) if compact else clampf((b - t) * 0.35, 180.0, 300.0)

	# the two edges: the modes, and seven buttons for the music
	var h := (b - t - gap * (App.MODES.size() - 1)) / App.MODES.size()
	var i := 0
	for m in App.MODES:
		_put(mode_btns[m], Rect2(l, t + i * (h + gap), rail, h))
		i += 1
	i = 0
	h = (b - t - gap * 6.0) / 7.0
	for c: Control in [btn_rec, btn_play, btn_stop, btn_loop, btn_click, tempo, btn_menu]:
		_put(c, Rect2(r - rail, t + i * (h + gap), rail, h))
		i += 1

	# the middle, from the bottom up
	var x := l + rail + gap + (3.0 if compact else 6.0)
	var w := r - rail - gap - (3.0 if compact else 6.0) - x
	_bed = Rect2(x, b - bed, w, bed)
	for c: Control in [keys, ruler, pads, lanes, cables, dice, fxpads, strip, faders, tricks]:
		_put(c, _bed)
	_put(context, Rect2(x, b - bed - gap - row, w, row))
	_put(choices, Rect2(x, b - bed - gap - row, w, row))
	_put(song_map, Rect2(x, b - bed - gap - row, w, bed + gap + row))      # needs all the room it can get
	_put(info, Rect2(x, t, w, notes))
	var top := t + notes + gap
	var mid := b - bed - gap - row - gap - top
	_bezel = Rect2(x, top, floorf(w * (0.52 if compact else 0.5)), mid)
	var rim := 4.0 if compact else 9.0
	_put(screen, _bezel.grow(-rim))
	_tray = Rect2(_bezel.end.x + gap + 2.0, top, x + w - _bezel.end.x - gap - 2.0, mid)
	var tab_h := 34.0 if compact else 42.0
	_put(tabs, Rect2(_tray.position.x + 3.0, top + 2.0, _tray.size.x - 6.0, tab_h))
	var kw := (_tray.size.x - 6.0) / 4.0
	for k in 4:
		_put(knobs[k], Rect2(_tray.position.x + 3.0 + k * kw, top + tab_h + 3.0, kw, mid - tab_h - 5.0))
	_sheet = Rect2(x, top, w, mid)
	_put(bay, Rect2(x + 1.0, top + 2.0, knobs[2].position.x - x - 3.0, mid - 4.0))
	bay.head = tab_h + 1.0
	bay.head_width = _tray.position.x - x - 4.0
	_place_score()
	# the big grid takes the place of everything in the middle
	_put(grid_bar, Rect2(x, top, w, row))
	_put(grid, Rect2(x, top + row + gap, w, b - top - row - gap))
	_put(lines, grid.get_rect())
	_hall = Rect2(x, top, w, b - top)
	wall.keys_shown = wall.wants_keys(not compact)       # a big screen has room for both
	_arrange_wall()
	_size_keys()
	_build_context()
	panels.place(Rect2(l, t, r - l, b - t), compact)
	queue_redraw()


## The wall has all the room there is, or leaves some of it to the keys.
func _arrange_wall() -> void:
	var on: bool = App.mode == "wall"
	var with_keys: bool = on and wall.keys_shown
	var gap := 5.0 if compact else 9.0
	# the column of buttons goes all the way down, beside the keys
	wall.below = _bed.size.y + gap if with_keys else 0.0
	_put(wall, _hall)
	wall.fit()
	var under := Rect2(_bed.position, Vector2(_bed.size.x - WallView.TOOLS - 5.0, _bed.size.y)) if with_keys else _bed
	for c: Control in [keys, ruler]:
		_put(c, under)


## KEYS on the wall was pressed.
func wall_keys_changed() -> void:
	_arrange_wall()
	_size_keys()
	_show_surface()


func _place_score() -> void:
	_put(score, _bezel if bool(App.score.get("half", false)) else _sheet)


## Buttons for an answer, in place of the row under the screen.
func _build_choices() -> void:
	for c in choices.get_children():
		choices.remove_child(c)
		c.queue_free()
	var names: Array = lessons.choices()
	var items: Array = []
	for i in names.size():
		var b := _btn(String(names[i]), "choice%d" % i, func(): lessons.choose(i))
		b.font_size = 15 if compact else 17
		items.append([b, 22.0 + ThemeDB.fallback_font.get_string_size(String(names[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x])
	var before := ctx
	_row(items, choices)
	ctx = before


## How many white keys: as many as fit while each stays wide enough, unless a
## lesson needs notes further up.
func _size_keys() -> void:
	var want := int(App.settings.get("keys_wide", 0))
	if want == 0:
		want = 10 if compact else 15
	if lessons.active():
		want = maxi(want, lessons.keys_needed())
	keys.WHITES = clampi(want, 7, 22)
	keys.refresh()
	ruler.refresh()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), App.color("body"))
	if App.mode == "wall":
		return
	if App.big or (score.visible and not bool(App.score.get("half", false))):
		return                                  # the sheet covers both
	if bay.visible:
		Draw.box(self, _sheet, App.color("panel"), 10.0 if compact else 14.0)
		return
	# the screen sits in a bezel; the knobs in a shallow tray
	Draw.box(self, _bezel, App.color("panel_lo"), 10.0 if compact else 14.0, 2.0, App.color("edge"))
	Draw.box(self, _tray, App.color("panel"), 10.0 if compact else 14.0)


# ------------------------------------------------- the row under the screen

## Spread controls over the row: [control, share of the width, name in ctx].
func _row(items: Array, context: Control = self.context) -> void:
	var gap := 5.0 if compact else 8.0
	var total := 0.0
	for it in items:
		total += float(it[1])
	var room := context.size.x - gap * (items.size() - 1)
	var x := 0.0
	for it in items:
		var c: Control = it[0]
		var w := room * float(it[1]) / total
		c.position = Vector2(x, 0)
		c.size = Vector2(w, context.size.y)
		context.add_child(c)
		x += w + gap
		if it.size() > 2:
			ctx[it[2]] = c


func _btn(text: String, hint: String, action: Callable) -> W.Btn:
	var b := W.Btn.new(text, hint)
	b.font_size = 13 if compact else 15
	b.hit.connect(action)
	return b


func _sel(caption: String, hint: String, step: Callable, open: Callable = Callable()) -> W.Selector:
	var s := W.Selector.new(caption, hint)
	s.step.connect(step)
	if open.is_valid():
		s.opens = true
		s.open.connect(open)
	return s


func _build_context() -> void:
	for box in [context, grid_bar]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	ctx = {}
	if App.big:
		_build_grid_bar()
	match App.mode:
		"synth":
			_row([
				[_sel("SOUND", "sound", func(dir: int): App.set_slot(posmod(int(App.song["slot"]) + dir, Cfg.SLOTS)), func(): panels.open("sound")), 150, "sound"],
				[_sel("EFFECT", "fx", func(dir: int): App.set_fx(int(App.slot()["fx2" if _second_fx() else "fx"]) + dir, _second_fx()), func(): panels.open("effect")), 102, "fx"],
				[_sel("OCTAVE", "octave", func(dir: int): App.set_octave(int(App.song["octave"]) + dir)), 72, "octave"],
				[_btn("LOCK", "lock", func(): App.set_lock(not bool(App.song["lock"]))), 48, "lock"],
				[_sel("KEY", "key", func(dir: int): App.set_key(int(App.song["key"]) + dir)), 72, "key"],
				[_sel("SCALE", "scale", App.step_scale), 124, "scale"],
				[_btn("CHORD", "chord", func(): App.set_chord(int(App.song["chord"]) + 1)), 68, "chord"],
				[_btn("RULER", "ruler", func(): App.set_ruler(not App.ruler)), 52, "ruler"],
			])
		"drum", "seq":
			var steps := W.Steps.new()
			steps.step_hit.connect(_on_step_hit)
			var items: Array = []
			if App.engine.FULL:
				if App.mode == "drum":
					items.append([_btn("KIT", "kit", func(): panels.open("kit")), 46, "kit"])
				else:
					items.append([_btn("A", "lane", func(): App.set_note_track(posmod(int(App.song["lane"]) + 1, Patterns.LANES))), 62, "lane"])
				items.append([_btn("GRID", "grid_open", func(): _set_big(true)), 50, "big"])
				if Patterns.bars(App.cur_pattern()) > 1:
					items.append([_btn("BAR 1", "bar", func(): App.set_bar(App.bar + 1)), 50, "bar"])
			var left := 735.0
			for it in items:
				left -= float(it[1]) + 5.0
			items.append([steps, left, "steps"])
			_row(items)
		"song":
			var items: Array = []
			for i in Chain.SECTION_PARTS:
				var part: String = Chain.PARTS[i]
				items.append([_btn(Chain.PART_NAMES[i], "rest_" + part, func(): App.toggle_section_part(part)), 58 if Chain.PART_NAMES[i].length() > 2 else 38, "rest_" + part])
			items.append([_btn("ADD", "section_add", func(): App.add_section()), 46])
			items.append([_btn("COPY", "section_copy", func(): App.add_section(true)), 50])
			items.append([_btn("NAME", "section_name", func(): panels.open("section")), 50])
			items.append([_btn("DELETE", "section_delete", App.remove_section), 60])
			var back := _btn("", "section_left", func(): App.move_section(-1))
			back.glyph = "left"
			var forth := _btn("", "section_right", func(): App.move_section(1))
			forth.glyph = "right"
			items.append([back, 38])
			items.append([forth, 38])
			_row(items)
		"fam":
			_ctx_part = App.part
			var items: Array = [
				[_btn("VOICE", "part_voice", func(): App.set_part("voice")), 54, "voice"],
				[_btn("KICK", "part_kick", func(): App.set_part("kick")), 48, "kick"],
				[_sel("SOUND", "fam_sound", App.step_fam_sound, func(): panels.open("famsound")), 128, "sound"],
			]
			for l: String in App.fam_lane_names():
				items.append([_btn(l.to_upper(), "lane_" + l, func(): App.set_lane(l)), 56, "lane_" + l])
			items.append([_btn("KEYS", "surface_keys", func(): App.set_surface("keys")), 48, "keys"])
			items.append([_btn("CABLES", "surface_cables", func(): App.set_surface("cables")), 60, "cables"])
			items.append([_btn("DICE", "surface_dice", func(): App.set_surface("dice")), 48, "dice"])
			_row(items)
		"fx":
			var items: Array = []
			for i in Rack.NAMES.size() - Rack.LIVE:
				items.append([_btn(Rack.NAMES[Rack.LIVE + i].to_upper(), "finish%d" % (i + 1), func(): App.toggle_finisher(i)), 74, "finish%d" % i])
			if App.engine.FULL:
				items.append([_btn("PADS 1", "fx_bank", func(): App.set_fx_bank(App.fx_bank + 1)), 66, "bank"])
			items.append([_btn("STAY ON", "latch", func(): App.set_fx_latch(not App.fx_latch)), 84, "latch"])
			items.append([_btn("CLEAR TAPE", "clear_fx", App.clear_fx_lane), 96, "clear_fx"])
			_row(items)
		"tape", "mix":
			var items: Array = []
			for t in Cfg.TRACKS:
				items.append([_btn("TRACK %d" % (t + 1), "track%d" % (t + 1), func(): App.set_track(t)), 70, "track%d" % t])
			items.append([_btn("MUTE", "mute", func(): App.toggle_mute(int(App.song["track"]))), 54, "mute"])
			items.append([_btn("UNDO", "undo", App.undo_take), 54])
			items.append([_btn("ERASE", "erase", func(): App.erase_track(int(App.song["track"]))), 58])
			if App.mode == "tape" and App.engine.FULL:
				items.append([_btn("TRICKS", "tricks", func(): App.set_tricks(not App.tricks_open)), 62, "tricks"])
			items.append([_btn("COUNT-IN", "count_in", func(): App.set_count_in(not bool(App.song["count_in"]))), 78, "count"])
			var rew := _btn("", "rewind", func():
				App.engine.rewind()
				App.changed.emit("transport"))
			rew.glyph = "rewind"
			items.append([rew, 44])
			items.append([_btn("EXPORT", "export", func(): panels.open("export")), 68])
			_row(items)
	_refresh_context()


func _second_fx() -> bool:
	return App.page_name() == "EFFECT 2"


## The row above the big grid.
func _build_grid_bar() -> void:
	var items: Array = [[_btn("DONE", "grid_close", func(): _set_big(false)), 60, "done"]]
	if App.mode == "seq":
		for i in Patterns.LANES:
			items.append([_btn(Patterns.TRACK_NAMES[i], "lane_%s" % Patterns.TRACK_NAMES[i].to_lower(), func(): App.set_note_track(i)), 40, "lane%d" % i])
	else:
		items.append([_btn("KIT", "kit", func(): panels.open("kit")), 60])
	items.append([_btn("1 BAR", "bars", func():
		var n := Patterns.bars(App.cur_pattern())
		App.set_pattern_bars({1: 2, 2: 4, 4: 1}[n])), 58, "bars"])
	if Patterns.bars(App.cur_pattern()) > 1:
		for i in Patterns.bars(App.cur_pattern()):
			items.append([_btn(str(i + 1), "bar%d" % (i + 1), func(): App.set_bar(i)), 34, "bar%d" % i])
	if App.mode == "seq":
		if lines_on:
			items.append([_btn("ERASE", "move_erase", func():
				if lines.knob >= 0:
					App.erase_move(lines.knob)), 54])
		else:
			items.append([_btn("LOWER", "lower", func(): App.set_octave(int(App.song["octave"]) - 1)), 56])
			items.append([_btn("HIGHER", "higher", func(): App.set_octave(int(App.song["octave"]) + 1)), 58])
			items.append([_btn("SCORE", "paper", func(): set_paper(not paper)), 54, "paper"])
		if App.engine.FULL:
			items.append([_btn("MOVES", "moves", func(): set_lines(not lines_on)), 56, "moves"])
	else:
		items.append([_btn("VARY", "vary", App.vary_pattern), 50])
	items.append([_btn("UNDO", "pat_undo", App.undo_pattern), 50])
	if not compact or App.mode != "seq":             # on a phone the one at the edge has to do
		items.append([_btn("PLAY", "play", App.toggle_play), 50, "play"])
	_row(items, grid_bar)


func set_paper(on: bool) -> void:
	if on and lines_on:
		set_lines(false)
	paper = on
	_show_surface()
	_refresh_context()


## The movements of the track's knobs in place of its notes.
func set_lines(on: bool) -> void:
	lines_on = on
	if on:
		paper = false
		lines.find_bar()
	_build_context()
	_show_surface()
	_refresh_context()


## The chosen track of the pattern as it would be printed.
func _print_pattern() -> void:
	var pat := App.cur_pattern()
	var lane := int(App.song["lane"])
	var above: Array = []
	var under := Melody.harmony(pat, lane)
	for h in under.size():
		var word := String((under[h] as Dictionary).get("name", ""))
		if word != "" and (above.is_empty() or above[-1][1] != word):
			above.append([h * 24, word])
	var bars := Patterns.bars(pat)
	var events := Notation.from_pattern(pat, lane)
	for ev: Dictionary in events:
		@warning_ignore("integer_division")
		ev["chord"] = under[mini(int(ev["at"]) / 24, under.size() - 1)]
	score.own = {"kind": "notes", "events": events, "lines": 2 if bars > 2 else 1,
		"names": true, "above": above, "line": true, "pattern": true}
	_put(score, grid.get_rect())
	score.refresh()


func _set_big(on: bool) -> void:
	App.big = on
	if not on:
		paper = false
		lines_on = false
	if on and App.mode == "seq":
		_find_octave()
	_build_context()
	_refresh_all()
	queue_redraw()


## Show the octave the notes of this track are in.
func _find_octave() -> void:
	var low := 200
	for st in App.cur_notes():
		if st != null:
			for n in st["n"]:
				low = mini(low, int(n))
	if low < 200:
		var root := posmod(low - int(App.song["key"]), 12)
		@warning_ignore("integer_division")
		var octave := (low - root) / 12 - 1
		if octave != int(App.song["octave"]):
			App.set_octave(octave)


func _on_step_hit(i: int) -> void:
	i += App.bar * Cfg.STEPS
	if App.mode == "drum":
		App.toggle_drum_step(i)
	else:
		App.select_step(i)


# -------------------------------------------------------------- refresh

func _on_lesson() -> void:
	# the lesson text needs more room than the notes strip
	var tall := info.size.y > (52.0 if compact else 72.0)
	if tall != lessons.active():
		fit()
		_refresh_all()
	elif lessons.active():
		var before := keys.WHITES
		_size_keys()
		if keys.WHITES != before:
			keys.queue_redraw()
	# the rings around the last things pointed at have to go
	var now := str(App.hint)
	if now != _pointed:
		_pointed = now
		for w in find_children("*", "Control", true, false):
			if "hint_name" in w and w.is_visible_in_tree():
				w.queue_redraw()


func _on_changed(what: String) -> void:
	if lines.visible:
		lines.queue_redraw()
	if bay.visible:
		bay.queue_redraw()
	match what:
		"moves":
			pass
		"mode":
			_build_context()
			_refresh_all()
		"song", "theme", "mods":
			_build_context()
			_refresh_all()
			queue_redraw()
		"page", "knobs":
			if what == "page":
				_show_surface()                  # one page has a patch bay instead of knobs
			_refresh_knobs()
			if App.mode == "synth":
				_refresh_context()               # the effect button follows the page
			elif App.mode == "mix":
				faders.queue_redraw()
		"transport", "tape":
			_refresh_transport()
			_refresh_context()
			_refresh_knobs()
		"map":
			_show_surface()
			song_map.queue_redraw()
		"score":
			_place_score()
			_show_surface()
			score.refresh()
			queue_redraw()
		"choices":
			_build_choices()
			_show_surface()
		"chain":
			_refresh_context()
			strip.queue_redraw()
		"steps", "pattern", "kit":
			if _bars_shown != _bars_now():
				_build_context()               # a button for each bar
			_refresh_context()
			grid.queue_redraw()
			if score.visible:
				score.refresh()                # a tune is looked at while it is written
		"layout", "ruler":
			_show_surface()
			_refresh_context()
			ruler.refresh()
		"fam":
			if App.mode == "fam" and _ctx_part != App.part:
				_build_context()               # the kick has other lanes than the voice
			_show_surface()
			_refresh_context()
			lanes.queue_redraw()
			cables.queue_redraw()
		_:
			_refresh_context()
			grid.queue_redraw()
			if what == "mix":
				faders.queue_redraw()
			if what == "fx":
				fxpads.queue_redraw()
			if what == "scale" or what == "slot":
				keys.refresh()
				ruler.refresh()
				lanes.queue_redraw()
				_refresh_knobs()
				if score.visible:
					score.refresh()
			if what == "tape" or what == "mix" or what == "select":
				_refresh_knobs()


var _bars_shown := ""

func _bars_now() -> String:
	return "%s%d%s" % [App.mode, Patterns.bars(App.cur_pattern()), App.big]


## What lies under the fingers in this mode.
func _show_surface() -> void:
	var m: String = App.mode
	_bars_shown = _bars_now()
	var small: bool = not App.big
	var on_wall := m == "wall"
	if on_wall != wall.visible:
		queue_redraw()
		wall.visible = on_wall
		_arrange_wall()
	var sheet: bool = small and not App.score.is_empty() and m != "song" and not on_wall
	var whole: bool = sheet and not bool(App.score.get("half", false))
	if sheet != score.visible:
		queue_redraw()
	var printed: bool = App.big and paper and m == "seq"
	score.visible = sheet or printed
	var patching: bool = small and not sheet and m == "synth" and App.page_name() == "CABLES"
	if patching != bay.visible:
		queue_redraw()
	bay.visible = patching
	screen.visible = small and not sheet and not patching and not on_wall
	for c: Control in [tabs, knobs[0], knobs[1], knobs[2], knobs[3]]:
		c.visible = small and not whole and not on_wall and not (patching and (c == knobs[0] or c == knobs[1]))
	choices.visible = small and lessons.active() and not lessons.choices().is_empty()
	lines.visible = App.big and lines_on and m == "seq"
	grid.visible = App.big and not printed and not lines.visible
	if printed:
		_print_pattern()
	elif not score.own.is_empty():
		score.own = {}
		_place_score()
	grid_bar.visible = App.big
	var s: String = App.surface if m == "fam" else ""
	pads.visible = m == "drum" and small
	strip.visible = m == "song"
	faders.visible = m == "mix"
	tricks.visible = m == "tape" and App.tricks_open and App.engine.FULL and App.song_map.is_empty()
	fxpads.visible = m == "fx"
	lanes.visible = s == "steps"
	cables.visible = s == "cables"
	dice.visible = s == "dice"
	song_map.visible = m == "tape" and not App.song_map.is_empty()
	context.visible = not song_map.visible and small and not choices.visible and not on_wall
	keys.visible = small and not (pads.visible or fxpads.visible or lanes.visible or cables.visible or dice.visible or song_map.visible or strip.visible or faders.visible or tricks.visible)
	if on_wall and not wall.keys_shown:
		keys.visible = false
	ruler.visible = keys.visible and App.ruler and m != "fam"
	keys.visible = keys.visible and not ruler.visible


func _refresh_all() -> void:
	for m in mode_btns:
		(mode_btns[m] as W.Btn).set_lit(m == App.mode)
	_show_surface()
	keys.refresh()
	ruler.refresh()
	_refresh_knobs()
	_refresh_transport()
	_refresh_context()
	info.queue_redraw()
	for c in get_children():
		if c is W.Widget:
			c.queue_redraw()


func _refresh_knobs() -> void:
	var infos: Array = App.knob_info()
	for i in 4:
		infos[i]["moves"] = Moves.has(App.cur_pattern(), maxi(App.knob_track(), 0), App.knob_move(i))
		knobs[i].set_info(infos[i], i == App.sel_knob)
	tabs.set_pages(App.pages(), App.page)


func _refresh_transport() -> void:
	btn_loop.set_lit(bool(App.song.get("song_loop", false)) if App.mode == "song" else bool(App.song["loop_on"]))
	btn_click.set_lit(bool(App.song["metronome"]))
	tempo.queue_redraw()
	_rec_state = -1
	_play_state = -1


func _refresh_context() -> void:
	match App.mode:
		"synth":
			if not ctx.has("sound") or not ctx.has("fx"):      # (a project is being opened: still the row of another mode)
				return
			(ctx["sound"] as W.Selector).set_text("%d  %s" % [int(App.song["slot"]) + 1, String(App.slot()["name"])])
			var second := _second_fx()
			(ctx["fx"] as W.Selector).set_text(Fx.NAMES[int(App.slot()["fx2" if second else "fx"])])
			(ctx["fx"] as W.Selector).set_caption("EFFECT 2" if second else "EFFECT")
			(ctx["sound"] as W.Selector).set_caption("SOUND" if int(App.song["lane"]) == 0 else "SOUND OF TRACK " + Patterns.TRACK_NAMES[int(App.song["lane"])])
			(ctx["octave"] as W.Selector).set_text(str(int(App.song["octave"])))
			(ctx["lock"] as W.Btn).set_lit(bool(App.song["lock"]))
			(ctx["ruler"] as W.Btn).set_lit(App.ruler)
			(ctx["key"] as W.Selector).set_text(Theory.key_name(int(App.song["key"]), String(App.song["scale"])))
			(ctx["scale"] as W.Selector).set_text(String(App.song["scale"]))
			var ch := int(App.song["chord"])
			(ctx["chord"] as W.Btn).set_text(["CHORD", "CHORD 3", "CHORD 4"][ch])
			(ctx["chord"] as W.Btn).set_lit(ch > 0)
		"drum", "seq":
			if not ctx.has("steps"):
				return
			var levels := PackedInt32Array()
			levels.resize(Cfg.STEPS)
			levels.fill(0)
			var pat := App.cur_pattern()
			var first: int = App.bar * Cfg.STEPS
			var bars := Patterns.bars(pat)
			if App.mode == "drum":
				for i in Cfg.STEPS:
					levels[i] = int(pat["drums"][App.sel_drum][first + i])
				(ctx["steps"] as W.Steps).set_state(levels, -1)
			else:
				var notes := App.cur_notes()
				for i in Cfg.STEPS:
					levels[i] = 0 if first + i >= notes.size() or notes[first + i] == null else (2 if int(notes[first + i].get("accent", 0)) else 1)
				(ctx["steps"] as W.Steps).set_state(levels, App.sel_step - first if App.sel_step >= first and App.sel_step < first + Cfg.STEPS else -1)
			if ctx.has("lane"):
				(ctx["lane"] as W.Btn).set_text("TRACK " + Patterns.TRACK_NAMES[int(App.song["lane"])])
			if ctx.has("bar"):
				(ctx["bar"] as W.Btn).set_text("BAR %d" % (App.bar + 1))
			if App.big and ctx.has("bars"):
				(ctx["bars"] as W.Btn).set_text("%d BAR%s" % [bars, "" if bars == 1 else "S"])
				for i in 4:
					if ctx.has("bar%d" % i):
						(ctx["bar%d" % i] as W.Btn).set_lit(App.bar == i)
					if ctx.has("lane%d" % i):
						(ctx["lane%d" % i] as W.Btn).set_lit(int(App.song["lane"]) == i)
				if ctx.has("paper"):
					(ctx["paper"] as W.Btn).set_lit(paper)
			if ctx.has("moves"):
				(ctx["moves"] as W.Btn).set_lit(lines_on)
			if App.big and paper and App.mode == "seq":
				_print_pattern()
		"song":
			if not ctx.has("rest_drums"):
				return
			var off: Array = App.cur_section().get("off", [])
			for i in Chain.SECTION_PARTS:
				(ctx["rest_" + Chain.PARTS[i]] as W.Btn).set_lit(not off.has(Chain.PARTS[i]))
		"fam":
			if not ctx.has("sound"):
				return
			(ctx["voice"] as W.Btn).set_lit(App.part == "voice")
			(ctx["kick"] as W.Btn).set_lit(App.part == "kick")
			(ctx["sound"] as W.Selector).set_text(App.fam_sound_name())
			for l in App.fam_lane_names():
				if ctx.has("lane_" + l):
					(ctx["lane_" + l] as W.Btn).set_lit(App.surface == "steps" and App.lane == l)
			for s in ["keys", "cables", "dice"]:
				(ctx[s] as W.Btn).set_lit(App.surface == s)
		"fx":
			if not ctx.has("latch"):
				return
			for i in Rack.NAMES.size() - Rack.LIVE:
				(ctx["finish%d" % i] as W.Btn).set_lit(int(App.song["rack"]["on"][i]) != 0)
			(ctx["latch"] as W.Btn).set_lit(App.fx_latch)
			if ctx.has("bank"):
				(ctx["bank"] as W.Btn).set_text("PADS %d" % (App.fx_bank + 1))
				(ctx["bank"] as W.Btn).set_lit(App.fx_bank == 1)
		"tape", "mix":
			if not ctx.has("track0"):
				return
			var t_sel := int(App.song["track"])
			for t in Cfg.TRACKS:
				(ctx["track%d" % t] as W.Btn).set_lit(t == t_sel)
			(ctx["mute"] as W.Btn).set_lit(int(App.song["mutes"][t_sel]) != 0)
			if ctx.has("tricks"):
				(ctx["tricks"] as W.Btn).set_lit(App.tricks_open)
				tricks.queue_redraw()                # one tile names the chosen track
			(ctx["count"] as W.Btn).set_lit(bool(App.song["count_in"]))
	info.refresh_tools()


func _process(_dt: float) -> void:
	# things the audio thread changes on its own
	var e = App.engine
	var playing: bool = e.playing
	var rec := 2 if e.recording else (1 if e.count_in_left > 0 else 0)
	if rec == 1:
		rec = 1 + (int(Time.get_ticks_msec() / 250.0) % 2) * 10
	if rec != _rec_state:
		_rec_state = rec
		btn_rec.set_lit(rec == 2 or rec == 11)
	var play := 1 if playing else 0
	if play != _play_state:
		_play_state = play
		btn_play.set_lit(playing)
	if ctx.has("steps"):
		var at := -1
		if playing:
			at = int(e.steps_now()[1 + int(App.song["lane"])]) if App.mode == "seq" and int(App.cur_pattern()["lens"][int(App.song["lane"])]) > 0 else int(e.pat_step)
			at = at - App.bar * Cfg.STEPS
			if at < 0 or at >= Cfg.STEPS:
				at = -1
		(ctx["steps"] as W.Steps).set_playhead(at)
		if App.big:
			grid.set_playhead(at)
			lines.set_playhead(at)
	# knobs that the pattern moves turn on the screen as well
	var live: bool = not App.moving.is_empty() and knobs[0].visible
	for i in 4:
		var id := App.knob_move(i) if live else -1
		knobs[i].show_moving(App.moving[id] if id >= 0 else -1.0)
	if ctx.has("play"):
		(ctx["play"] as W.Btn).set_lit(playing)
	if lanes.visible:
		lanes.set_playhead((e.fam_step if App.part == "voice" else e.kick_step) if playing else -1)
	# turning the phone round moves the camera hole to the other side
	if Phone.on_phone() and _pretend == "":
		var now := Time.get_ticks_msec()
		if now > _look_again:
			_look_again = now + 700
			# music keeps the screen on; a phone put down goes to sleep as usual
			var busy: bool = playing or e.recording or App.mic_recording or App.busy != "" or now - _touched_at < 180000
			if busy != _awake:
				_awake = busy
				DisplayServer.screen_set_keep_on(busy)
			if DisplayServer.get_display_safe_area() != _safe:
				fit()


func _input(_ev: InputEvent) -> void:
	_touched_at = Time.get_ticks_msec()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


## The phone's back gesture: close what is open. It is easily made by accident
## while playing near the edge, so leaving takes two.
func _go_back() -> void:
	if panels.is_open():
		panels.back()
	elif App.big:
		_set_big(false)
	elif screen.show_visual:
		screen.set_visual(false)
	elif Time.get_ticks_msec() < _leave_at:
		_leave_at = 0
		if lessons.active():
			lessons.stop()
		else:
			App.shutdown()
	else:
		_leave_at = Time.get_ticks_msec() + 2500
		App.toast.emit("Go back once more to leave %s" % ("the lesson." if lessons.active() else "Sprocket. Everything is saved."))


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and ev.physical_keycode == KEY_F11:
		var mode := DisplayServer.window_get_mode()
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if mode == DisplayServer.WINDOW_MODE_FULLSCREEN else DisplayServer.WINDOW_MODE_FULLSCREEN)
