extends Node
## Plays through every lesson by doing what each step asks, to prove that
## every step can actually be completed. Run with:
##   godot --headless --path . -- --solve
## Prints one line per lesson and "SOLVER OK" or "SOLVER FAILED" at the end.
## With --lazy as well it first waits a moment at each step and names the
## tasks that are done before anyone did anything.

const STEP_TIMEOUT := 45.0

var main: Control
var arg := ""
var _n := 0


func _ready() -> void:
	_run.call_deferred()


func _frames(count: int = 2) -> void:
	for i in count:
		await get_tree().process_frame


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
			var waited := 0.0
			var tried := 0.0
			if lazy:                              # a task must not solve itself
				var asks = lp.step().get("wait", "next")
				await _secs(1.2)
				if lp.solved and asks is Dictionary:
					easy.append("%s step %d: %s" % [l["id"], idx + 1, JSON.stringify(asks)])
			await _solve(lp)
			while not lp.solved and waited < STEP_TIMEOUT:
				await _frames(1)
				waited += get_process_delta_time()
				tried += get_process_delta_time()
				if tried > 4.0 and not lp.solved:
					tried = 0.0
					await _solve(lp)
			if not lp.solved:
				failures.append("%s step %d: %s" % [l["id"], idx + 1, JSON.stringify(lp.step().get("wait", "next"))])
				stuck = true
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
				App.set_scale(String(v))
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
		var cur := float(App.knob_info()[0]["value"])
		App.set_knob(0, cur + (0.3 if cur < 0.6 else -0.3))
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


## Styles, tracks and songs.
func _solve_studio(w: Dictionary) -> void:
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
		for i in int(w["held"]):
			App.press("held%d" % i, 60 + 3 * i)
		await _frames(4)
		for i in int(w["held"]):
			App.release("held%d" % i)
	if (w.has("song_at") or w.has("any_song_at")) and not App.engine.playing:
		App.toggle_play()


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
