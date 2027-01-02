extends Node
## Plays through every lesson by doing what each step asks, to prove that
## every step can actually be completed. Run with:
##   godot --headless --path . -- --solve
## Prints one line per lesson and "SOLVER OK" or "SOLVER FAILED" at the end.
## With --lazy as well it first waits a moment at each step and names the
## tasks that are done before anyone did anything. With --pictures=<folder>
## (and a screen) every step is photographed as it begins and once it is solved.
## With --words it also compares the texts with the screen: every WORD IN
## CAPITALS has to be written on something that can be seen during the step.
##   godot --headless --path . -- --solve=practice             every kind of practice round, at every level
##   godot --headless --path . -- --solve=practice,notes,echo  only these kinds

const Theory = preload("res://core/music/theory.gd")
const Notation = preload("res://core/music/notation.gd")
const Melody = preload("res://core/music/melody.gd")
const Pictures = preload("res://ui/pictures.gd")
const Styles = preload("res://core/styles.gd")
const Practice = preload("res://core/music/practice.gd")

const STEP_TIMEOUT := 45.0

var main: Control
var arg := ""
var _n := 0
var _album := ""
var _words := false
var _calls := 0
var _seen := {}                     # everything written on the controls during this step


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pictures="):
			_album = a.get_slice("=", 1)
			DirAccess.make_dir_recursive_absolute(_album)
			RenderingServer.render_loop_enabled = false      # only the photographs need drawing
	_words = OS.get_cmdline_user_args().has("--words")
	_run.call_deferred()


## Everything that is written on a control right now.
func _look() -> void:
	if not _words:
		return
	var todo: Array = [main]
	while not todo.is_empty():
		var c = todo.pop_back()
		if c is CanvasItem and not (c as CanvasItem).visible:
			continue
		todo.append_array(c.get_children())
		for key in ["text", "caption", "title"]:
			if key in c and c.get(key) is String:
				_seen[String(c.get(key)).to_upper()] = true
		if c == main.wall:
			for m: Dictionary in App.wall.now()["mods"]:
				_seen[App.Wall.title(m)] = true
		if "names" in c and c.get("names") is PackedStringArray:
			for n in c.get("names"):
				_seen[String(n).to_upper()] = true


func _check_words(lp: Node, where: String) -> void:
	if not _words or not lp.active():
		return
	var also: PackedStringArray = ["BPM", "WAV", "MIDI", "GFAM", "DNA", "OK", "HEAR IT", "NEXT", "SKIP", "USB", "FM", "LFO", "GPU", "II", "III", "IV", "VI", "TB", "PAD", "PADS"]
	for side in (2 if lp.has_ab() else 0):
		also.append(lp.ab_name(side))
	for c in lp.choices():
		also.append(String(c).to_upper())
	var find := RegEx.create_from_string("\\b[A-Z][A-Z&+/-]+(?: [A-Z0-9][A-Z0-9&+/-]*)*\\b")
	var everything := " ".join(_seen.keys())
	for m in find.search_all(lp.words()):
		var w := m.get_string()
		if w.length() < 2 or also.has(w) or everything.contains(w):
			continue
		if Array(w.split(" ")).all(func(part: String) -> bool: return also.has(part) or everything.contains(part)):
			continue                                     # two buttons named one after the other
		print("NOT ON THE SCREEN  %s: %s" % [where, w])


func _photo(title: String) -> void:
	if _album == "":
		return
	RenderingServer.render_loop_enabled = true
	for i in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_album, title])
	RenderingServer.render_loop_enabled = false


func _frames(count: int = 2) -> void:
	for i in count:
		await get_tree().process_frame
	_calls += 1
	if _words and _calls % 6 == 0:
		_look()


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _tap(note: int) -> void:
	_n += 1
	var src := "solver%d" % _n
	App.press(src, note)
	await _frames(2)
	App.release(src)
	await _frames(1)


func _run() -> void:
	# the silent test audio driver takes sound in big gulps; keep plenty queued
	App.engine.target_fill = 6000
	await _secs(0.5)
	main.panels.close()
	App.new_project()
	App.set_step(3, [62], 1)
	App.project_name = "my-own"
	var lp: Node = main.lessons
	var failures: Array = []
	var total := 0
	var easy: Array = []
	var lazy := OS.get_cmdline_user_args().has("--lazy")
	var only: PackedStringArray = []
	if arg.contains("="):
		only = arg.split("=")[1].split(",")
	if only.has("practice"):
		await _rounds(lp, only)
		return
	for l in lp.lessons:
		if not only.is_empty() and not Array(only).any(func(o: String) -> bool: return String(l["id"]).begins_with(o)):
			continue
		await lp.start(String(l["id"]))
		await _frames(2)
		var stuck := false
		if not lp.active():
			failures.append("%s did not even start" % l["id"])
			stuck = true
		while lp.active() and not lp.completed:
			var idx: int = lp.index
			total += 1
			if OS.get_cmdline_user_args().has("--steps"):
				print("    step %d of %s: %s" % [idx + 1, l["id"], JSON.stringify(lp.step().get("wait", "next"))])
			var waited := 0.0
			var tried := 0.0
			_seen = {}
			if _words:
				await _frames(3)
				_look()
			if lazy:                              # a task must not solve itself
				var asks = lp.step().get("wait", "next")
				await _secs(1.2)
				if lp.solved and asks is Dictionary:
					easy.append("%s step %d: %s" % [l["id"], idx + 1, JSON.stringify(asks)])
			if _album != "":
				await _secs(0.7)
				await _photo("%s_%02da" % [l["id"], idx + 1])
			await _solve(lp)
			while not lp.solved and waited < STEP_TIMEOUT:
				await _frames(1)
				waited += get_process_delta_time()
				tried += get_process_delta_time()
				if tried > 4.0 and not lp.solved:
					tried = 0.0
					await _solve(lp)
			if not lp.solved:
				failures.append("%s step %d: %s (it says: %s)" % [l["id"], idx + 1, JSON.stringify(lp.step().get("wait", "next")), lp.feedback])
				stuck = true
			if OS.get_cmdline_user_args().has("--listen") and String(l["course"]) == "wall":
				print("    %s step %d  wall %s" % [l["id"], idx + 1, await _hear_wall()])
			_look()
			_check_words(lp, "%s step %d" % [l["id"], idx + 1])
			if _album != "" and lp.step().get("wait", "next") is Dictionary:
				await _photo("%s_%02db" % [l["id"], idx + 1])
			if lp.active() and lp.index == idx and not lp.completed:
				lp.next()
			await _frames(1)
			if not lp.active() and idx < (l["steps"] as Array).size() - 1:
				failures.append("%s went away after step %d" % [l["id"], idx + 1])
				stuck = true
		print("%-18s %s (%d steps)" % [l["id"], "stuck" if stuck else "ok", (l["steps"] as Array).size()])
		lp.stop()
		App.stop()
		App.release_all()
	for f in failures:
		print("FAILED ", f)
	for e in easy:
		print("SOLVES ITSELF ", e)
	# lessons must leave the player's own work alone
	var kept: PackedStringArray = App.list_projects()
	if only.is_empty() and not kept.has("my-own"):
		failures.append("the project in progress was not set aside")
	App.delete_project("my-own")
	print("%d steps tried, %d failed" % [total, failures.size()])
	print("SOLVER OK" if failures.is_empty() else "SOLVER FAILED")
	App.shutdown(0 if failures.is_empty() else 1)


## Every kind of practice round at every level, answered wrongly first and then
## rightly. Two rounds in a row must not ask the same things.
func _rounds(lp: Node, only: PackedStringArray) -> void:
	var failures: Array = []
	for kind: Array in Practice.KINDS:
		if only.size() > 1 and not only.has(String(kind[0])):
			continue
		var asked := ""
		for level in range(1, Practice.levels(kind[0]) + 1):
			lp.set_practice_level(kind[0], level)
			await lp.practice(kind[0])
			await _frames(2)
			var questions := JSON.stringify(lp.current["steps"])
			if questions == asked:
				failures.append("%s, level %d asks what the round before asked" % [kind[0], level])
			asked = questions
			var n: int = lp.step_count()
			var done := 0
			while lp.active() and not lp.completed and done < n:
				var idx: int = lp.index
				await _secs(0.1)
				if lp.solved:
					failures.append("%s, level %d, question %d solves itself" % [kind[0], level, idx + 1])
				if _album != "" and idx < 2:
					await _secs(0.6)
					await _photo("%s_%d_%d" % [kind[0], level, idx + 1])
				await _solve(lp)
				var waited := 0.0
				var tried := 0.0
				while lp.active() and lp.index == idx and not lp.completed and waited < STEP_TIMEOUT:
					await _frames(1)
					waited += get_process_delta_time()
					tried += get_process_delta_time()
					if tried > 4.0 and not lp.solved:    # the test machine can stumble, too
						tried = 0.0
						print("  once more: %s %d, %s" % [kind[0], level, lp.feedback])
						await _solve(lp)
				if waited >= STEP_TIMEOUT:
					failures.append("%s, level %d, question %d is stuck: %s (it says: %s)" % [kind[0], level, idx + 1, JSON.stringify(lp.step()), lp.feedback])
					break
				done += 1
			print("%-10s level %d  %d of %d  %s" % [kind[0], level, done, n, lp.verdict])
			if _album != "":
				await _photo("%s_%d_end" % [kind[0], level])
			lp.stop()
			App.stop()
			App.release_all()
	for f in failures:
		print("FAILED ", f)
	App.delete_project("my-own")
	print("SOLVER OK" if failures.is_empty() else "SOLVER FAILED")
	App.shutdown(0 if failures.is_empty() else 1)


func _solve(lp: Node) -> void:
	var st: Dictionary = lp.step()
	var w = st.get("wait", "next")
	if not (w is Dictionary):
		return
	# settings first, so knobs and steps are reachable
	for key in ["mode", "part", "lane", "surface", "ruler", "select_fx", "page", "engine", "slot", "lock", "chord_mode", "key", "scale", "octave", "fx", "loop", "drum_on", "seq_on", "track", "tempo_above", "tempo_below", "visual", "step_selected"]:
		if not w.has(key):
			continue
		var v = w[key]
		match key:
			"mode":
				App.set_mode(String(v))
			"part":
				App.set_part(String(v))
			"lane":
				App.set_lane(String(v))
			"surface":
				App.set_surface(String(v))
			"ruler":
				App.set_ruler(bool(v), false)
			"select_fx":
				App.fx_pad("solver", int(v))
				App.fx_release("solver")
			"page":
				App.set_page(App.pages().find(String(v)))
			"engine":
				App.set_engine(String(v))
			"slot":
				App.set_slot(int(v))
			"lock":
				App.set_lock(bool(v))
			"chord_mode":
				App.set_chord(int(v))
			"key":
				App.set_key(int(v))
			"scale":
				App.set_scale(String(v[0]) if v is Array else String(v))
			"octave":
				App.set_octave(int(v))
			"fx":
				App.set_fx(int(v))
			"loop":
				App.set_loop_on(bool(v))
			"drum_on", "seq_on":
				App.set_pattern_run(key, bool(v))
			"track":
				App.set_track(int(v))
			"tempo_above":
				App.set_tempo(float(v) + 10.0)
			"tempo_below":
				App.set_tempo(float(v) - 10.0)
			"visual":
				main.screen.set_visual(bool(v))
			"step_selected":
				if (App.sel_step >= 0) != bool(v):
					App.select_step(0 if App.sel_step < 0 else App.sel_step)
	await _frames(1)
	await _solve_fam(w)
	await _solve_studio(w)
	await _solve_theory(lp, w)
	await _solve_wall(w)
	if w.has("playing") and App.engine.playing != bool(w["playing"]):
		App.toggle_play()
	if w.has("knob"):
		if App.mode == "seq":
			# the step knobs only exist for a step that holds a note
			var notes: Array = App.cur_notes(true)
			if App.sel_step < 0 or notes[App.sel_step] == null:
				for q in notes.size():
					if notes[q] != null:
						if App.sel_step >= 0:
							App.select_step(App.sel_step)
						App.select_step(q)
						break
		var i := int(w["knob"])
		var cur := float(App.knob_info()[i]["value"])
		var target := cur + (0.3 if cur < 0.6 else -0.3)
		if w.has("above") and w.has("below"):
			target = (float(w["above"]) + float(w["below"])) * 0.5
		elif w.has("above"):
			target = minf(float(w["above"]) + 0.08, 1.0)
		elif w.has("below"):
			target = maxf(float(w["below"]) - 0.08, 0.0)
		App.set_knob(i, target)
	if w.has("any_knob"):
		_turn_any()
	if w.has("note"):
		await _tap(int(w["note"]))
	if w.has("seq"):
		for n in w["seq"]:
			await _tap(int(n))
	if w.has("run"):                     # one finger, without lifting it
		var n := (int(App.song["octave"]) + 1) * 12 + int(App.song["key"])
		App.press("solver_slide", n)
		for i in int(w["run"]):
			await _frames(1)
			var was: int = App.snapped_note(n)
			while App.snapped_note(n) == was:
				n += 1
			App.slide_to("solver_slide", n)
		await _frames(3)
		App.release("solver_slide")
	if w.has("shake"):
		App.press("solver_slide", 60)
		App.set_shake(float(w["shake"]) + 0.1)
		await _frames(3)
		App.release("solver_slide")
		App.set_shake(0.0)
	if w.has("chord"):
		var srcs: Array = []
		for n in w["chord"]:
			_n += 1
			srcs.append("solver%d" % _n)
			App.press(srcs[-1], int(n))
		await _frames(3)
		for s in srcs:
			App.release(s)
	if w.has("notes"):
		for i in int(w["notes"]):
			await _tap(60 + [0, 2, 4, 7, 9][i % 5])
	if w.has("distinct"):
		for i in int(w["distinct"]):
			await _tap(60 + i)
	if w.has("drum"):
		App.hit_drum(int(w["drum"]))
	if w.has("drums"):
		for i in int(w["drums"]):
			App.hit_drum(i % 2)
			await _frames(1)
	for key in ["drum_steps", "drum_accents"]:
		if w.has(key):
			for d in w[key]:
				for s in w[key][d]:
					App.set_drum_step(int(d), int(s), 2 if key == "drum_accents" else 1)
	if w.has("steps_filled"):
		var guard := 0
		while guard < 20:
			guard += 1
			var notes: Array = App.cur_notes(true)
			var filled := 0
			var first_empty := -1
			for i in notes.size():
				if notes[i] != null:
					filled += 1
				elif first_empty < 0:
					first_empty = i
			if filled >= int(w["steps_filled"]):
				break
			if App.big:
				App.toggle_note(first_empty, main.grid.row_note(guard % 5))
				await _frames(1)
				continue
			if App.sel_step < 0 or notes[App.sel_step] != null:
				if App.sel_step >= 0:
					App.select_step(App.sel_step)
				App.select_step(first_empty)
			await _tap(60 + guard)
	if w.has("both") or w.has("pick"):
		lp.hear(1)
		await _frames(6)
		if w.has("pick"):
			# a wrong answer has to be turned down, and the right one found
			lp.hear(1 - lp._order.find(int(w["pick"])))
			lp.pick()
			if lp._s.has("picked"):
				push_error("a wrong pick was accepted")
			lp.hear(lp._order.find(int(w["pick"])))
			lp.pick()
	if w.has("section"):
		for i in (App.song_map["sections"] as Array).size():       # a wrong one first
			if not w["section"].has(float(i)):
				lp.map_section(i)
				if lp._check():
					push_error("a tap on the wrong section was accepted")
				break
		lp.map_section(int(w["section"][0]))
	if w.has("tried"):
		for i in (w["tried"] if w["tried"] is Array else range(int(w["tried"]))):
			lp.map_row(int(i))
			await _frames(2)
	if w.has("leafed"):
		for i in int(w["leafed"]):
			lp.map_flip(1)
			await _frames(2)
	if w.has("shown"):
		for i in 20:
			if w["shown"].has(App.song_map["id"]):
				break
			lp.map_flip(1)
	if w.has("cells"):
		for r: String in w["cells"]:
			var want: Array = w["cells"][r]
			for j in want.size():
				if want[j] != null and int(App.song_map["rows"][int(r)]["on"][j]) != int(want[j]):
					lp.map_cell(int(r), j, int(want[j]))
	if w.has("copied"):
		lp.map_copy()
	if w.has("reach") and App.map_bar() < float(w["reach"]) - 1.0:
		App.map_go(float(w["reach"]) - 0.5)
	if w.has("muted"):
		for t in 4:
			if (int(App.song["mutes"][t]) != 0) != w["muted"].has(float(t)):
				App.toggle_mute(t)
	if w.has("track_empty"):
		App.undo_take()
	if w.has("take"):
		if not App.engine.recording and App.engine.count_in_left <= 0:
			App.toggle_record()
		if w.has("fx_on_tape"):
			while not App.engine.recording and App.engine.count_in_left > 0:
				await _frames(1)
			await _secs(0.3)
			App.fx_pad("solver", 9)
			await _secs(0.4)
			App.fx_release("solver")
		# play along so the take has something in it
		for i in 120:
			if lp.solved or bool(lp._s.get("take", false)):
				break
			if App.engine.recording and i % 3 == 0:
				await _tap(60 + (i % 5) * 2)
			await _secs(0.12)
	if w.has("export"):
		await App.export_wav(OS.get_user_data_dir().path_join("solver_export.wav"), 1)


func _strike(notes: Array, frames: int = 3) -> void:
	var srcs: Array = []
	for n in notes:
		_n += 1
		srcs.append("solver%d" % _n)
		App.press(srcs[-1], int(n))
	await _frames(frames)
	for s in srcs:
		App.release(s)
	await _frames(1)


## The keys of a chord by its name, "Dm7" or "C/E", as close to the last one as possible.
func _keys_of(name: String, last: Array) -> Array:
	if int(App.song["chord"]) > 0:                               # one key is enough
		return [60 + Styles.note(name.left(2 if name.length() > 1 and name[1] in ["#", "b"] else 1) + "4") % 12]
	var root_name := name.get_slice("/", 0)
	var letter := root_name.left(2) if root_name.length() > 1 and root_name[1] in ["#", "b"] else root_name.left(1)
	var quality := root_name.substr(letter.length()).replace("(add9)", " add9").replace("(maj7)", " maj7")
	var root := 60 + Styles.note(letter + "4") % 12
	var notes: Array = Theory.chord_shape(quality).map(func(iv) -> int: return root + int(iv))
	if name.contains("/"):
		var bass: int = Styles.note(name.get_slice("/", 1) + "4") % 12
		while int(notes[0]) % 12 != bass:
			notes.append(int(notes.pop_front()) + 12)
		return notes
	if last.is_empty():
		return notes
	var best := notes
	var far := 999
	for turn in notes.size():
		for shift in [-12, 0]:
			var form: Array = []
			for k in notes.size():
				form.append(int(notes[k]) + (12 if k < turn else 0) + shift)
			if Pictures.distance(last, form) < far:
				far = Pictures.distance(last, form)
				best = form
	return best


## Reading, tapping, answering, leading chords and writing tunes.
func _solve_theory(lp: Node, w: Dictionary) -> void:
	if w.has("choose"):
		if w["choose"] is bool:
			lp.choose(0)
		else:
			var right := int(w["choose"])
			lp.choose((right + 1) % lp.choices().size())         # a wrong answer first
			if lp._s.has("chosen"):
				push_error("a wrong answer was accepted")
			await _frames(1)
			lp.choose(right)
	if w.has("read"):
		await _tap(61)                                           # a mistake must not get through
		for q: Dictionary in Notation.played(App.score["events"]):
			await _strike(q["notes"])
	if w.has("tap") or w.has("perform"):
		if not App.engine.playing:
			App.toggle_play()
		var want := Notation.played(App.score["events"])
		var total: float = App.score_length()
		var was: float = App.score_tick()
		var next := 0                                            # start with a fresh round
		var waited := 0.0
		while App.score_tick() >= was - total * 0.5 and waited < 20.0:
			was = App.score_tick()
			waited += get_process_delta_time()
			await get_tree().process_frame
		while next < want.size() and waited < 40.0:
			var now: float = App.score_tick()
			if now >= float(want[next]["at"]) - 0.1 and now < total - 0.01:
				if w.has("perform"):
					for n in want[next]["notes"]:
						App.press("solver_p%d" % next, int(n))
				elif App.mode == "drum":
					App.hit_drum(1)
				else:
					App.press("solver_p%d" % next, 72)
				App.release("solver_p%d" % next)
				next += 1
			waited += get_process_delta_time()
			await get_tree().process_frame
		while not lp.solved and waited < 44.0:
			waited += get_process_delta_time()
			await get_tree().process_frame
	if w.has("place"):
		for n in w["place"]:
			lp.staff_hit(int(n) + 2)                             # beside it first
			lp.staff_hit(int(n))
			await _frames(1)
	if w.has("walk"):
		for pc in w["walk"]:
			await _tap(60 + int(pc) % 12)
	if w.has("chord_is"):
		await _strike(_keys_of(String(w["chord_is"]) if w["chord_is"] is String else String(w["chord_is"][0]), []), 4)
	if w.has("chords"):
		var last: Array = []
		for name in w["chords"]:
			last = _keys_of(String(name), last)
			await _strike(last, 4)
	if w.has("path"):
		for i in int(w["path"]) - 1:
			await _strike(_keys_of(["C", "F", "G", "Am"][i % 4], []), 4)
		await _strike(_keys_of("Dm", []), 4)
		if lp.solved:
			push_error("the path was accepted without its end")
		await _strike(_keys_of(String(w.get("end", "C")), []), 4)
	if w.has("pairs"):
		for i in int(w["pairs"]):
			await _strike([60, 62 + i], 4)
	if w.has("paper"):
		if not App.big:
			main._set_big(true)
		main.set_paper(bool(w["paper"]))
	if w.has("melody") or w.has("ticks"):
		_write_tune(w.get("melody", ["lands", "steps", "peak", "returns", "breathes", "home"]), int(w.get("least", 16 if w.has("ticks") else 0)))


## A tune that keeps every rule: notes of the chord where it counts, steps in
## between. Only as many notes as the step asks for.
func _write_tune(rules: Array, least: int) -> void:
	var pat: Dictionary = App.cur_pattern()
	var lane := int(App.song["lane"])
	var steps: int = App.Patterns.steps(pat)
	var under := Melody.harmony(pat, lane)
	var bass: bool = rules.has("roots") or rules.has("walks")
	for i in steps:
		var st = App.Patterns.note_at(pat, lane, i)
		if st != null:
			for n in (st["n"] as Array).duplicate():
				App.toggle_note(i, int(n))
	var key := int(App.song["key"])
	var scale := String(App.song["scale"])
	@warning_ignore("integer_division")
	var bars := steps / 16
	var at := (36 if bass else 64) + key
	for b in bars:
		var c: Dictionary = under[b * 2]
		var places: Array = [0, 4, 8, 10] if not bass else [0, 8, 12]
		if least == 0 and rules.size() == 1 and rules[0] in ["lands", "roots"]:
			places = [0]
		elif least == 0 and bass:
			places = [0, 12]
		for q in places.size():
			var step: int = b * 16 + int(places[q])
			var n := at
			if bass:
				var nxt: Dictionary = under[((b + 1) % bars) * 2]
				n = 36 + int(c["root"]) if int(places[q]) < 12 else 36 + int(nxt["root"]) - 1
				if int(places[q]) == 12 and not Theory.in_scale(n, key, scale):
					n -= 1
			elif int(places[q]) % 8 == 0:
				var best := 99
				for m in range(at - 7, at + 8):
					if Melody.fits(m, under[b * 2 + int(places[q]) / 8]) and Theory.in_scale(m, key, scale) and absi(m - at) < best:
						best = absi(m - at)
						n = m
			else:
				var way := 1 if at < 68 + key else -1    # not too high: there is one summit only
				n = at + way
				while not Theory.in_scale(n, key, scale):
					n += way
			if b == 1 and q == 1 and not bass:
				n = 76 + key
			if b == bars - 1 and q == places.size() - 1 and places.size() > 1 and not bass:
				n = 60 + key if rules.has("home") or not rules.has("open") else 62 + key
			App.toggle_note(step, n)
			at = n if not (b == 1 and q == 1) else 67 + key


## Styles, tracks and songs.
## Turn a knob while CATCH is on and the music plays, or draw its line.
func _move_a_knob(key: String) -> void:
	var id: int = App.Moves.KEYS.find(key)
	var track := int(App.song["lane"])
	if App.catching and App.engine.playing:
		App.grab_move(track, id)
		for i in 30:
			App.set_knob_home(track, id, 0.2 + 0.6 * i / 29.0)
			await get_tree().create_timer(0.03).timeout
		App.release_move(track, id)
		return
	if not App.add_move(id):
		push_error("no room for another movement")
		return
	main.lines.knob = id
	await _frames(2)
	var view: Control = main.lines
	var side: float = view._side()
	for i in 33:                             # a finger from the bottom left to the top right
		var at := Vector2(side + 2.0 + (view.size.x - side - 4.0) * i / 32.0, view.size.y * (0.9 - 0.8 * i / 32.0))
		view._pointer(7, at, 0 if i == 0 else 1)
		await _frames(1)
	view._pointer(7, Vector2(view.size.x - 2.0, view.size.y * 0.1), 2)


func _solve_studio(w: Dictionary) -> void:
	if w.has("plug"):                    # a finger pulls the cable from one to the other
		var bay: Control = main.bay
		var from: Vector2 = bay._source_pos(App.Plugs.source_index(String(w["plug"][1])))
		var to: Vector2 = bay._socket_pos(bay._sockets().find(String(w["plug"][0])))
		bay._pointer(7, from, 0)
		bay._pointer(7, to, 1)
		await _frames(1)
		bay._pointer(7, to, 2)
	if w.has("tricks"):
		App.set_tricks(bool(w["tricks"]))
	if w.has("trick"):
		for i in int(w.get("times", 1)):
			App.tape_trick(String(w["trick"][0] if w["trick"] is Array else w["trick"]))
			await _frames(1)
	if w.has("catching") and App.catching != bool(w["catching"]):
		App.set_catch(bool(w["catching"]))
	if w.has("moves_view"):
		main._set_big(true)
		main.set_lines(bool(w["moves_view"]))
	if w.has("moves"):
		await _move_a_knob(String(w["moves"]))
	if w.has("overruled"):
		App.grab_knob(0)
		for i in 10:
			var v := float(App.knob_info()[0]["value"])
			App.set_knob(0, v + (0.06 if v < 0.5 else -0.06) if i == 0 else v + (0.06 if v < 0.5 else -0.06))
			await _frames(1)
		App.release_knob(0)
	for key in ["hear", "silent"]:
		if w.has(key):
			for part in String(w[key]).split(" ", false):
				var i: int = App.Chain.PARTS.find(part)
				if (int(App.song["parts"][part]["mute"]) != 0) != (key == "silent"):
					App.toggle_part_mute(i)
	if w.has("grid"):
		main._set_big(bool(w["grid"]))
	if w.has("note_track"):
		App.set_note_track(["a", "b", "c", "d"].find(String(w["note_track"])))
	if w.has("no_drum_steps"):
		for d in w["no_drum_steps"]:
			for s in w["no_drum_steps"][d]:
				App.set_drum_step(int(d), int(s), 0)
	if w.has("note_steps"):
		for s in w["note_steps"]:
			if App.big:                              # tap the square the lesson points at
				App.toggle_note(int(s), int(App.hint["cells"][0][0]))
			else:
				if App.sel_step != int(s):
					App.select_step(int(s))
				await _tap(int(App.hint["keys"][0]))
			await _frames(1)
	for mark in [["note_accents", "accent"], ["slides", "slide"]]:
		if w.has(mark[0]):
			var left := int(w[mark[0]])
			var notes: Array = App.cur_notes()
			for s in notes.size():
				if notes[s] != null and left > 0 and int(notes[s].get(mark[1], 0)) == 0:
					App.toggle_mark(s, mark[1])
					left -= 1
	if w.has("sound"):
		App.library.use_sound(String(w["sound"]) if w["sound"] is String else String(w["sound"][0]))
	if w.has("sound_changed"):
		App.library.use_sound("Rubber Bass")
	if w.has("kit"):
		App.library.use_kit(String(w["kit"]))
	if w.has("kit_changed"):
		App.library.use_kit("Punch Box")
	if w.has("bank"):
		App.set_fx_bank(int(w["bank"]) - 1)
	if w.has("hits"):
		for i in int(w["hits"]):
			App.set_drum_step(i % 4, i * 2 % 16, 1)
	if w.has("sections"):
		while (App.song["chain"] as Array).size() < int(w["sections"]):
			App.add_section()
			await _frames(1)
	if w.has("arranged"):
		App.select_section(0)
		App.toggle_section_part("drums")
		App.select_section(2)
		App.set_knob(3, 1.0)
	if w.has("chosen"):
		App.select_section(int(w["chosen"]) - 1)
	if w.has("sweep"):
		App.set_knob(2, int(w["sweep"]) / 2.0)
	if w.has("ending"):
		for i in App.Chain.ENDINGS.size():
			if App.Chain.ENDINGS[i][0] == String(w["ending"][0]):
				App.set_knob(3, i / float(App.Chain.ENDINGS.size() - 1))
	if w.has("arp_on"):
		App.set_knob(0, 1.0 / 6.0)
	if w.has("held"):
		if w.has("any_knob"):
			_turn_any()
		for i in int(w["held"]):
			App.press("held%d" % i, 60 + 3 * i)
		await _frames(4)
		for i in int(w["held"]):
			App.release("held%d" % i)
	if (w.has("song_at") or w.has("any_song_at")) and not App.engine.playing:
		App.toggle_play()


## Where a socket or a knob of the wall is, once it has been brought into view:
## "out:wave.saw", "in:filter.in", "knob:filter.cutoff", "mod:filter", "screen:steps".
func _on_wall(what: String, along: Vector2 = Vector2(0.5, 0.5)) -> Vector2:
	var v: Control = main.wall
	var id := what.get_slice(":", 1).get_slice(".", 0)
	var name := what.get_slice(":", 1).get_slice(".", 1)
	if not v.in_view(id):
		v.show_module(id)
		for i in 400:
			await _frames(1)
			if v._want_x < 0.0:
				break
	match what.get_slice(":", 0):
		"out": return v.socket_pos(id, "o", name)
		"in": return v.socket_pos(id, "i", name)
		"knob": return v.knob_pos(id, name)
		"mod": return v.title_pos(id)
	var r: Rect2 = v.screen_rect(id)
	return r.position + r.size * along


func _wall_finger(from: Vector2, to: Vector2, steps: int = 6) -> void:
	main.wall._pointer(7, from, 0)
	for i in steps:
		main.wall._pointer(7, from.lerp(to, (i + 1.0) / steps), 1)
		await _frames(1)
	main.wall._pointer(7, to, 2)
	await _frames(1)


## The wall: cables are pulled, knobs turned and buttons pressed as a finger would.
func _solve_wall(w: Dictionary) -> void:
	var v: Control = main.wall
	var wall = App.wall
	for id: String in w.get("wall_mods", []):
		if App.Wall.index_of(wall.now(), id) < 0:
			main.panels.open("wall_add")
			await _frames(2)
			wall.add(App.Wall.kind_of(id))
			main.panels.close()
			await _frames(1)
	if w.has("wall_mods"):
		return                               # (whatever else the step asks for comes with the next round)
	var cables: Array = w.get("wall_cable", []) if w.get("wall_cable", []) is Array else [w["wall_cable"]]
	if int(w.get("wall_more", 0)) > cables.size():                  # "first this one, then that one"
		cables = (App.hint.get("controls", []) as Array).filter(func(h: String) -> bool: return h.begins_with("out:")).map(func(h: String) -> String:
			return h.trim_prefix("out:") + " > " + String(w["wall_cable"]).get_slice(" > ", 1))
	if w.has("wall_mods") or cables.any(func(c: String) -> bool: return c.begins_with("tide2") and App.Wall.index_of(wall.now(), "tide2") < 0):
		v._pointer(7, await _on_wall("mod:tide"), 0)
		v._pointer(7, await _on_wall("mod:tide"), 2)
		await _frames(1)
		v._bubble.copy_btn.hit.emit()
		await _frames(2)
	for c: String in cables:
		var from := c.get_slice(" > ", 0).replace("wave.*", "wave.saw").replace("clock.*", "clock.beat")
		var to := c.get_slice(" > ", 1).replace("out.*", "out.left").replace("envelope.*", "envelope.gate")
		if wall.has_cable(c):
			continue
		if v.in_view(from.get_slice(".", 0)) and v.in_view(to.get_slice(".", 0)):
			var a := await _on_wall("out:" + from)
			var b := await _on_wall("in:" + to)
			await _wall_finger(a, b)
		else:                                  # too far apart: a tap at each end
			for end: String in ["out:" + from, "in:" + to]:
				var at := await _on_wall(end)
				v._pointer(7, at, 0)
				v._pointer(7, at, 2)
				await _frames(1)
	for c: String in (w.get("wall_no_cable", []) if w.get("wall_no_cable", []) is Array else [w["wall_no_cable"]]):
		var at := await _on_wall("in:" + c.get_slice(" > ", 1))
		await _wall_finger(at, await _on_wall("mod:" + c.get_slice(" > ", 1).get_slice(".", 0)))
	for k: String in w.get("wall_knobs", {}):
		wall.set_knob(k.get_slice(".", 0), App.Wall.place_in(App.Wall.kind_of(k.get_slice(".", 0)), "knobs", k.get_slice(".", 1)), (float(w["wall_knobs"][k][0]) + float(w["wall_knobs"][k][1])) * 0.5)
	if w.has("wall_knob"):
		var k := String(w["wall_knob"][0] if w["wall_knob"] is Array else w["wall_knob"])
		var at := await _on_wall("knob:" + k)
		var down: bool = w.has("below") or (not w.has("above") and wall.knob(k) > 0.5)
		for i in 12:                            # a little at a time, as far as it has to go
			await _wall_finger(at, at + Vector2(0, 40.0 if down else -40.0))
			if main.lessons.solved or main.lessons._knob_is(wall.knob(k), main.lessons._knob_then(k), w):
				break
	if w.has("wall_amount"):
		var a := String(w["wall_amount"])
		var at := await _on_wall("in:" + a)
		if wall.sel_plug.is_empty():
			v._pointer(7, at, 0)
			v._pointer(7, at, 2)
			await _frames(1)
		var now: float = wall.amount(a.get_slice(".", 0), a.get_slice(".", 1))
		if float(w.get("below", 0.0)) < 0.0:
			v._bubble.turn_btn.hit.emit()
		elif w.has("above") and w.has("below"):
			wall.set_amount(a.get_slice(".", 0), a.get_slice(".", 1), (float(w["above"]) + float(w["below"])) * 0.5)
		elif w.has("above"):
			wall.set_amount(a.get_slice(".", 0), a.get_slice(".", 1), float(w["above"]) + 0.1)
		else:
			wall.set_amount(a.get_slice(".", 0), a.get_slice(".", 1), now + (0.25 if now < 0.5 else -0.25))
	if w.has("wall_bars"):
		await _wall_finger(await _on_wall("screen:steps", Vector2(0.06, 0.75)), await _on_wall("screen:steps", Vector2(0.94, 0.1)), 12)
	for i in int(w.get("wall_lamps", 0)):
		var at := await _on_wall("screen:steps", Vector2((i * 3 + 0.5) / 8.0, 0.93))
		v._pointer(7, at, 0)
		v._pointer(7, at, 2)
	if w.has("wall_finger"):
		v._pointer(7, await _on_wall("screen:finger", Vector2(0.3, 0.8)), 0)
		for i in 60:
			v._pointer(7, await _on_wall("screen:finger", Vector2(0.3 + 0.006 * i, 0.5 + 0.4 * sin(i * 0.2))), 1)
			await get_tree().create_timer(0.03).timeout
		v._pointer(7, await _on_wall("screen:finger"), 2)
	if w.has("wall_check"):
		v.tools["check"].hit.emit()
	if w.has("wall_told"):
		v._pointer(7, await _on_wall("mod:" + String(w["wall_told"])), 0)
		v._pointer(7, await _on_wall("mod:" + String(w["wall_told"])), 2)
	if w.has("wall_open"):
		wall.open("dice")
	if w.has("wall_on") and wall.is_on() != bool(w["wall_on"]):
		await _secs(0.3)
		App.stop()


## How loud the wall is, and how bright, for a moment.
func _hear_wall() -> String:
	await _secs(0.4)
	var high := 0.0
	var until := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		high = maxf(high, App.engine.part_now[App.WALL_PART])
	return "%.3f" % high


## The first knob that does something here.
func _turn_any() -> void:
	for i in 4:
		if not App.knob_info()[i].get("off", false):
			var cur := float(App.knob_info()[i]["value"])
			App.set_knob(i, cur + (0.3 if cur < 0.6 else -0.3))
			return


## FAM and the FX pads.
func _solve_fam(w: Dictionary) -> void:
	if w.has("fam_steps"):
		for i in int(w["fam_steps"]):
			App.set_lane_value("note", i, [0.2, 0.4, 0.6, 0.8, 0.5][i % 5])
	for key in ["voice_steps", "voice_accents", "kick_steps"]:
		if w.has(key):
			for i in w[key]:
				App.set_fam_step(int(i), 2 if key == "voice_accents" else 1, "kick" if key == "kick_steps" else "voice")
	if w.has("lane_used"):
		var on: Array = App.fam_lanes()["on"]
		for i in on.size():
			if int(on[i]) > 0:
				App.set_lane_value(String(w["lane_used"]), i, 0.2 if w["lane_used"] == "loud" else 1.0)
				break
	if w.has("rules"):
		var on: Array = App.fam_lanes()["on"]
		var left := int(w["rules"])
		for i in on.size():
			if int(on[i]) > 0 and left > 0:
				left -= 1
				App.set_lane_value("chance", i, 0.1 + 0.1 * left)
	if w.has("new_sound"):
		App.step_fam_sound(1)
	if w.has("roll"):
		App.roll(String(w["roll"]))
	if w.has("maker"):
		App.set_knob(0, int(w["maker"]) / 9.0)
	if w.has("length"):
		App.set_knob(2, (int(w["length"]) - 1) / 15.0)
	if w.has("kick_hits"):
		for i in 128:
			App.set_knob(1, i / 127.0)
			var n := 0
			for x in (App.fam()["k"]["on"] as Array).slice(0, int(App.fam()["k"]["len"])):
				n += 1 if int(x) > 0 else 0
			if n == int(w["kick_hits"]):
				break
	if w.has("locks"):
		var on: Array = App.fam_lanes()["on"]
		var i := 0
		while int(on[i]) == 0:
			i += 1
		App.hold_fam_step(i, true)
		App.set_knob(2, 0.9)
		App.hold_fam_step(i, false)
	if w.has("cable"):
		App.set_cable(int(w["cable"][0]), int(w["cable"][1]))
	if w.has("unplugged"):
		for j in 8:
			if int(App.fam()["cables"]["c"][j][0]) > 0:
				App.set_cable(j, 0)
				break
	if w.has("pads_tried"):
		for i in w["pads_tried"]:
			@warning_ignore("integer_division")
			if App.fx_bank != int(i) / 12:
				App.set_fx_bank(int(i) / 12)
			App.fx_pad("solver", int(i) % 12)
			await _frames(3)
			App.fx_release("solver")
	if w.has("pads_together"):
		for i in int(w["pads_together"]):
			App.fx_pad("solver%d" % i, i)
		await _frames(3)
		for i in int(w["pads_together"]):
			App.fx_release("solver%d" % i)
	if w.has("finisher") and int(App.song["rack"]["on"][int(w["finisher"])]) == 0:
		App.toggle_finisher(int(w["finisher"]))
