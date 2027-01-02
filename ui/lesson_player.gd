extends Node
## Runs the interactive lessons.
##
## A lesson is a JSON file with a list of steps. Each step says something,
## may set the instrument up ("do"), may light up keys or controls, and
## waits for you to do something ("wait"). See docs/MODDING.md for the
## format; you can write your own.

const Files = preload("res://core/files.gd")
const Theory = preload("res://core/music/theory.gd")
const Cfg = preload("res://core/config.gd")
const Phone = preload("res://core/phone.gd")
const Clips = preload("res://core/clips.gd")
const Songs = preload("res://core/songs.gd")
const Patterns = preload("res://core/patterns.gd")
const Moves = preload("res://core/moves.gd")
const Chain = preload("res://core/chain.gd")
const Styles = preload("res://core/styles.gd")
const Notation = preload("res://core/music/notation.gd")
const Judge = preload("res://core/music/judge.gd")
const Melody = preload("res://core/music/melody.gd")
const Pictures = preload("res://ui/pictures.gd")
const Practice = preload("res://core/music/practice.gd")

signal updated

var lessons: Array = []
var current: Dictionary = {}
var index := -1
## True once the current step's task is complete.
var solved := false
## A short reaction to the last thing played ("Yes!", "That was D ...").
var feedback := ""
var feedback_good := true
var said_at := 0                 # when the last remark was made
var completed := false

var _s: Dictionary = {}
var _advance_at := 0
var _looks := 0                  # how often the step has been looked at since it began
var _demo_run := 0
## Two versions to switch between, for steps that have an "ab": which one is on,
## and in which order they sit on the A and B buttons (a question mixes them).
var side := 0
var _order: Array = [0, 1]
var _ease := {}                  # tape track -> the level it is gliding to
var _on_tape := ""               # which song from lessons/songs.json the tape holds
var _judge: Judge                # listens when a rhythm is to be played in time
var _tuned := ""                 # the last thing said about a tune
var _clean := 0                  # questions of a practice round answered at the first try
## What to say after a practice round.
var verdict := ""
var dice := RandomNumberGenerator.new()
var _walls := {}                 # step -> how the wall looked when it began, for BACK


func _ready() -> void:
	App.note_played.connect(_on_note)
	App.drum_played.connect(_on_drum)
	App.notice.connect(_on_notice)
	App.step_reached.connect(_on_step)
	App.kick_played.connect(func(_v: float):
		if not App.engine.playing:
			_s["kicked"] = true)
	App.dice_rolled.connect(func(what: String):
		_s["roll"] = what)
	App.trick_done.connect(func(what: String):
		if _s.has("tricks"):
			_s["tricks"][what] = int(_s["tricks"].get(what, 0)) + 1)
	App.changed.connect(func(what: String):
		if what == "song" and active() and not App.in_lesson_project():
			stop()                               # another project was opened: hands off it
		if what == "fx" and active():
			var bits: int = App.held_fx_bits()
			_s["pads_held"] = int(_s.get("pads_held", 0)) | bits
			_s["most_pads"] = maxi(int(_s.get("most_pads", 0)), _bits_on(bits)))
	load_all()


func load_all() -> void:
	lessons.clear()
	for path in App.mods.lesson_paths():
		var data = Files.read_json(path)
		if data is Dictionary and data.has("steps") and (data["steps"] as Array).size() > 0:
			data["path"] = path
			if not data.has("id"):
				data["id"] = path.get_file().get_basename()
			if not data.has("title"):
				data["title"] = String(data["id"]).capitalize()
			if not data.has("unit"):
				data["unit"] = "My lessons"
			if not data.has("course"):
				data["course"] = "play"
			lessons.append(data)
		elif FileAccess.file_exists(path):
			App.mods.errors.append("%s is not a valid lesson file." % path.get_file())


func is_done(id: String) -> bool:
	return bool((App.settings["lessons_done"] as Dictionary).get(id, false))


func active() -> bool:
	return index >= 0 and not current.is_empty()


func step() -> Dictionary:
	if not active():
		return {}
	return current["steps"][index]


func step_count() -> int:
	return (current["steps"] as Array).size() if active() else 0


func lesson_index(id: String) -> int:
	for i in lessons.size():
		if lessons[i]["id"] == id:
			return i
	return -1


func next_lesson_id() -> String:
	if current.is_empty():
		return ""
	var i := lesson_index(String(current["id"]))
	if i >= 0 and i + 1 < lessons.size() and lessons[i + 1]["course"] == current["course"]:
		return String(lessons[i + 1]["id"])
	return ""


## The lessons of one course: "play" (the instrument), "sound" (talking about it)
## or "genres" (how a style's songs are put together).
func in_course(course: String) -> Array:
	return lessons.filter(func(l: Dictionary) -> bool: return l["course"] == course)


## The first lesson of a course not yet completed (or its first one).
func suggested(course: String = "play") -> String:
	var list := in_course(course)
	for l in list:
		if not is_done(String(l["id"])):
			return String(l["id"])
	return String(list[0]["id"]) if list.size() > 0 else ""


## Begin a lesson. Lessons change sounds, patterns and tape as they go, so
## whatever the player was working on is saved and set aside first.
func start(id: String) -> void:
	var i := lesson_index(id)
	if i < 0:
		return
	if not App.in_lesson_project():
		await App.set_aside()
	_put_clips_away()
	_walls.clear()
	current = lessons[i]
	index = 0
	completed = false
	if App.big:
		get_parent()._set_big(false)
	App.set_ruler(false, false)                  # lessons talk about the keys, except one
	if App.catching:
		App.set_catch(false)
	App.show_score({})
	_enter(0)
	if not App.engine.FULL:
		var all := JSON.stringify(current["steps"])
		if ['"fam"', '"song"', '"moves"', '"trick"', '"plug"', '"wall"'].any(func(x: String) -> bool: return all.contains(x)):
			App.toast.emit("This lesson needs the fast sound engine, which could not be loaded on this computer.")


## Begin a practice round: questions that are made up on the spot.
func practice(kind: String) -> void:
	if not App.in_lesson_project():
		await App.set_aside()
	_put_clips_away()
	current = Practice.make(kind, practice_level(kind), dice)
	index = 0
	completed = false
	_clean = 0
	verdict = ""
	if App.big:
		get_parent()._set_big(false)
	App.set_ruler(false, false)
	if App.catching:
		App.set_catch(false)
	App.show_score({})
	_enter(0)


func is_practice() -> bool:
	return current.has("practice")


func practice_level(kind: String) -> int:
	return clampi(int((App.settings["practice"] as Dictionary).get(kind, 1)), 1, Practice.levels(kind))


func set_practice_level(kind: String, level: int) -> void:
	(App.settings["practice"] as Dictionary)[kind] = clampi(level, 1, Practice.levels(kind))
	App.save_settings()


## The end of a round: up a level, down a level, or once more.
func _judge_round() -> void:
	var kind := String(current["practice"])
	var n := step_count()
	var level := int(current["level"])
	verdict = "%d of %d at the first try." % [_clean, n]
	if _clean >= n - 1 and level < Practice.levels(kind):
		set_practice_level(kind, level + 1)
		verdict += " Level %d from now on: %s." % [level + 1, String(Practice.KINDS[Practice.index(kind)][3][level]).to_lower()]
	elif _clean * 2 < n and level > 1:
		set_practice_level(kind, level - 1)
		verdict += " Back to level %d for a while." % (level - 1)
	elif _clean == n:
		verdict += " There is nothing harder here."


## How many white keys this lesson needs, counted from the C on the left.
func keys_needed() -> int:
	var top := 0
	var base := (int(App.song["octave"]) + 1) * 12
	for st in current.get("steps", []):
		var w = st.get("wait", {})
		var all := _ints(st.get("keys", []))
		if w is Dictionary and (w.has("read") or w.has("perform")) and st.has("score") and String(st["score"].get("text", "")) != "":
			for ev: Dictionary in Notation.read(String(st["score"]["text"])):
				all.append_array(ev["notes"])
		if w is Dictionary:
			for key in ["seq", "chord"]:
				if w.has(key):
					all.append_array(_ints(w[key]))
			if w.has("note"):
				all.append(int(w["note"]))
		for n in all:
			top = maxi(top, int(n) - base)
	if top <= 0:
		return 0
	@warning_ignore("integer_division")
	return (top / 12) * 7 + [1, 2, 2, 3, 3, 4, 5, 5, 6, 6, 7, 7][top % 12]


## The listening lessons fill the tape and move the mixer. Whatever comes next
## starts with both as they were.
func _put_clips_away() -> void:
	_ease.clear()
	_on_tape = ""
	Clips.forget()
	if not App.song_map.is_empty():
		App.show_map({})
	if App.song.has("style") and App.in_lesson_project():
		App.new_project(true)
		App.song["lesson"] = true
		return
	if not App.song.has("track_names"):
		return
	App.stop(true)
	App.engine.tape_clear()
	App.song.erase("track_names")
	var fresh := App.Song.new_song()
	for key in ["levels", "pans", "mutes", "space", "room", "loop_start", "loop_bars"]:
		App.song[key] = fresh[key]
	App.apply_mix()
	App.set_loop_on(true)
	App.set_tempo(100.0)
	App.set_metronome(true)
	for run in ["drum_on", "seq_on", "fam_on", "kick_on"]:
		App.set_pattern_run(run, true)


func stop() -> void:
	if not App.song_map.is_empty():
		if App.in_lesson_project():              # a whole song is a lot of tape; the short loops may stay
			_put_clips_away()
		else:                                    # it was saved as a project: only the map goes
			App.show_map({})
	if App.song.has("track_names"):
		App.stop(true)
	if String(current.get("course", "")) == "wall" and App.in_lesson_project():
		App.stop()                               # a hum would go on for ever
	Clips.forget()
	current = {}
	index = -1
	completed = false
	solved = false
	feedback = ""
	App.set_ruler(bool(App.settings.get("ruler", false)), false)
	get_parent().wall.force_keys(-1)
	if App.catching:
		App.set_catch(false)
	_demo_run += 1
	_judge = null
	App.hint = {}
	App.show_score({})
	App.changed.emit("choices")
	updated.emit()


func next() -> void:
	if not active():
		return
	if completed:
		var nid := next_lesson_id()
		if is_practice():
			practice(String(current["practice"]))
		elif nid != "":
			start(nid)
		else:
			stop()
		return
	if _wait().get("choose") is bool and not bool(_s.get("chosen", false)):
		choose(0)                                # skipped: the first one will do
	if not solved:
		_hang_for_them()
	if index + 1 >= step_count():
		_complete()
	else:
		_enter(index + 1)


func back() -> void:
	if active() and index > 0:
		completed = false
		var hung: Dictionary = _walls.get(index - 1, {})      # (_enter() is going to note it anew)
		_enter(index - 1)
		if not hung.is_empty() and str(hung) != str(App.wall.now()):
			App.wall.put(hung.duplicate(true))
			_note_wall()


func _complete() -> void:
	completed = true
	solved = true
	if is_practice():
		_judge_round()
	else:
		(App.settings["lessons_done"] as Dictionary)[String(current["id"])] = true
	App.save_settings()
	App.hint = {}
	feedback = ""
	App.changed.emit("choices")
	updated.emit()


func _enter(i: int) -> void:
	index = i
	solved = false
	if String(current.get("course", "")) == "wall":      # wherever somebody has wandered off to
		App.set_mode("wall")
		if not App.wall.is_on():
			App.wall.power(true)
		get_parent().wall._say_nothing()
	App.forget_runs()
	feedback = ""
	_advance_at = 0
	_looks = 0
	_demo_run += 1
	_tuned = ""
	var st := step()
	_s = {"i": 0, "count": 0, "set": {}, "bars": -1, "take": false, "export": App.exports_done, "knob0": {}, "tapped": {}, "leafed": {}, "tricks": {}}
	App.song_map.erase("mark")
	for action in st.get("do", []):
		_do(action)
	if st.has("score"):
		_put_score(st["score"])
	_start_reading()
	App.changed.emit("choices")
	_s["sound0"] = App.fam_sound_name()
	_s["cables0"] = _cables_in()
	_note_wall()
	var info: Array = App.knob_info()
	for k in 4:
		_s["knob0"][k] = float(info[k]["value"])
	_set_hint()
	if st.has("demo"):
		_play_demo(st["demo"], 0.5)
	_order = [0, 1]
	if has_ab():
		if is_question() and randf() < 0.5:
			_order = [1, 0]
		hear(0, 0.5)
	if _wait_is_next():
		solved = true
	updated.emit()


## The words of the current step; some differ on a phone.
func words() -> String:
	var st := step()
	if Phone.on_phone() and st.has("say_phone"):
		return String(st["say_phone"])
	return String(st.get("say", ""))


# ------------------------------------------------------ listening to two things

func has_ab() -> bool:
	return active() and not completed and step().has("ab")


## True when the step asks which of the two is which.
func is_question() -> bool:
	return _wait().has("pick")


## A question for the ear doesn't show its answer on the keys.
func _blind() -> bool:
	return not solved and (is_question() or bool(step().get("ear", false)))


## What the two buttons say. A question keeps the answer to itself.
func ab_name(i: int) -> String:
	if is_question() and not solved:
		return ["A", "B"][i]
	return String(step()["ab"][_order[i]].get("name", ["A", "B"][i])).to_upper()


## Switch to one of the two versions. The music runs on, so only the difference changes.
func hear(i: int, delay: float = 0.0) -> void:
	if not has_ab():
		return
	side = i
	var it: Dictionary = step()["ab"][_order[i]]
	for action in it.get("do", []):
		_do(action)
	_demo_run += 1
	if it.has("demo"):
		_play_demo(it["demo"], delay)
	_s["heard"] = int(_s.get("heard", 0)) | (1 << i)
	updated.emit()


## The answer to a question: the version that is on right now.
func pick() -> void:
	if not has_ab() or solved:
		return
	if int(_s.get("heard", 0)) != 3:
		_say("Listen to the other one first.", false)
	elif _order[side] == int(_wait()["pick"]):
		_s["picked"] = true
	else:
		_say(String(step().get("wrong", "It's the other one. Switch back and forth.")), false)


func _glide(dt: float) -> void:
	if _ease.is_empty():
		return
	for t: int in _ease.keys():
		var now := move_toward(float(App.song["levels"][t]), float(_ease[t]), dt * 10.0)
		App.song["levels"][t] = now
		if is_equal_approx(now, float(_ease[t])):
			_ease.erase(t)
	App.apply_mix()
	if _ease.is_empty():
		App.changed.emit("knobs")


func _cables_in() -> int:
	var n := 0
	for c in App.fam()["cables"]["c"]:
		if int(c[0]) > 0:
			n += 1
	return n


## Remember how the wall looks now, to see what is done to it from here on.
func _note_wall() -> void:
	_walls[index] = App.wall.now().duplicate(true)
	_s["wall0"] = _walls[index]
	_s["plugged0"] = App.wall.plugged
	_s["asked0"] = App.wall.asked


## NEXT without having done it: the cables and modules that the step asks for are there
## all the same, because the rest of the lesson needs them. "otherwise" says what it is
## when the step leaves a choice.
func _hang_for_them() -> void:
	var w := _wait()
	if step().has("otherwise"):
		App.wall.ensure(step()["otherwise"])
	var cables: Array = []
	var modules: Array = []
	if w.has("wall_cable"):
		for c: String in (w["wall_cable"] if w["wall_cable"] is Array else [w["wall_cable"]]):
			if not c.contains("*"):
				cables.append(c)
	if w.has("wall_mods"):
		modules = w["wall_mods"]
	if not cables.is_empty() or not modules.is_empty():
		App.wall.ensure({"rows": [[], modules], "cables": cables})


func _wait_is_next() -> bool:
	var w = step().get("wait", "next")
	return (w is String) or (w is Dictionary and (w as Dictionary).is_empty())


func _wait() -> Dictionary:
	var w = step().get("wait", "next")
	return w if w is Dictionary else {}


func _ints(a) -> Array:
	var out: Array = []
	if a is Array:
		for x in a:
			out.append(int(x))
	return out


func _set_hint() -> void:
	var st := step()
	var w := _wait()
	var keys := _ints(st.get("keys", []))
	var nxt := -1
	if keys.is_empty():
		if w.has("note"):
			keys = [int(w["note"])]
		elif w.has("seq"):
			keys = _ints(w["seq"])
		elif w.has("chord"):
			keys = _ints(w["chord"])
	if bool(st.get("hide_keys", false)):
		keys = []
	if w.has("seq") and not bool(st.get("hide_keys", false)):
		var seq := _ints(w["seq"])
		var i := int(_s.get("i", 0))
		if i < seq.size():
			nxt = seq[i]
	App.hint = {
		"keys": keys, "next": nxt,
		"controls": st.get("controls", []),
		"pads": _ints(st.get("pads", [])),
		"fx": _ints(st.get("fx", [])),
		"steps": _ints(st.get("steps", [])),
		"cells": st.get("cells", []),
	}


## Carry out one set-up instruction from a lesson, e.g. ["mode", "drum"].
func _do(action) -> void:
	if not (action is Array) or (action as Array).is_empty():
		return
	var a: Array = action
	var v = a[1] if a.size() > 1 else null
	match String(a[0]):
		"mode":
			App.set_mode(String(v))
		"page":
			var p := App.pages().find(String(v))
			if p >= 0:
				App.set_page(p)
		"slot":
			App.set_slot(int(v))
		"engine":
			App.set_engine(String(v))
		"lock":
			App.set_lock(bool(v))
		"chord":
			App.set_chord(int(v))
		"key":
			App.set_key(int(v))
		"scale":
			App.set_scale(String(v))
		"octave":
			App.set_octave(int(v))
		"tempo":                # a number, or "clips" for the one the racer's loops need
			App.set_tempo(Clips.tempo() if v is String else float(v))
		"tape":                 # ["tape", track, [[clip, bar, bars, from bar], ...]]
			App.engine.set_tape_samples(int(v), Clips.compose(a[2]))
			App.changed.emit("tape")
		"tricks":               # the tiles for tape tricks instead of the keys
			if bool(v) and App.mode != "tape":
				App.set_mode("tape")
			App.set_tricks(bool(v))
		"names":                # what is on each track; also empties the tape
			_on_tape = ""
			if not App.song_map.is_empty():
				App.show_map({})
			App.engine.tape_clear()
			App.song["track_names"] = v
			App.changed.emit("tape")
		"song":                 # ["song", name]: a song from lessons/songs.json, on tape and as a map
			_put_song(String(v))
		"excerpt":              # ["excerpt", name, first bar, bars]: only these, looped, and no map
			if not App.song_map.is_empty():
				App.show_map({})
			_put_excerpt(String(v), int(a[2]), int(a[3]))
		"map":                  # ["map", name, [names to leaf through]]: only the map
			_put_map(String(v), a[2] if a.size() > 2 else [])
		"stay":                 # ["stay", first bar, bars]: loop these bars of the song
			_stay(int(v), int(a[2]))
		"run":                  # ["run", bar]: play on from here to the end
			_run_from(float(v))
		"mark":                 # ["mark", first bar, bars] points at them, ["mark"] stops
			if v == null:
				App.song_map.erase("mark")
			else:
				App.song_map["mark"] = [float(v), float(a[2])]
			App.changed.emit("map")
		"level":                # glides, so that switching never clicks
			_ease[int(v)] = float(a[2])
			if not App.engine.playing:
				_glide(1.0)
		"pan":
			App.song["pans"][int(v)] = float(a[2])
			App.apply_mix()
			App.changed.emit("knobs")
		"mutes":                # the tracks to mute; the others are heard
			for t in Cfg.TRACKS:
				App.song["mutes"][t] = 1 if _ints(v).has(t) else 0
			App.apply_mix()
			App.changed.emit("mix")
		"space":
			App.song["space"] = float(v)
			App.apply_mix()
			App.changed.emit("knobs")
		"pattern":
			App.set_pattern(int(v))
		"clear":
			App.clear_pattern(String(v) if v != null else "all")
		"drum_step":
			App.set_drum_step(int(a[1]), int(a[2]), int(a[3]) if a.size() > 3 else 1)
		"set_step":
			App.set_step(int(a[1]), _ints(a[2]), int(a[3]) if a.size() > 3 else 1)
		"select_drum":
			App.select_drum(int(v))
		"drum_on":
			App.set_pattern_run("drum_on", bool(v))
		"seq_on":
			App.set_pattern_run("seq_on", bool(v))
		"loop":
			App.song["loop_start"] = int(a[2]) if a.size() > 2 else 0
			App.song["loop_bars"] = int(a[3]) if a.size() > 3 else 4
			App.set_loop_on(bool(v))
		"track":
			App.set_track(int(v))
		"metronome":
			App.set_metronome(bool(v))
		"fx":
			App.set_fx(int(v))
		"knob":
			App.set_knob(int(a[1]), float(a[2]))
		"reset_slot":
			App.reset_slot(int(v))
		"play":
			if not App.engine.playing:
				App.toggle_play()
		"stop":
			App.stop(true)
		"rewind":
			App.engine.rewind()
		"visual":
			App.request_view.emit(bool(v))
		"part":
			App.set_part(String(v))
		"lane":
			App.set_lane(String(v))
		"surface":
			App.set_surface(String(v))
		"beat_ready":           # the beat of lesson 15 plays by itself, unless it is on tape already
			if not App.engine.tape_has(0):
				_do(["pattern", 7])
				_do(["clear", "all"])
				for hit in [[0, 0, 2], [0, 8, 1], [1, 4, 1], [1, 12, 1], [2, 0, 1], [2, 2, 1], [2, 4, 1], [2, 6, 1], [2, 8, 1], [2, 10, 1], [2, 12, 1], [2, 14, 1]]:
					_do(["drum_step", hit[0], hit[1], hit[2]])
				_do(["drum_on", true])
				_do(["seq_on", false])
		"keep":                 # ["keep", "my-tune"]: a copy of this work among the projects
			App.keep_copy(String(v))
		"score":                # ["score", {...}]: a sheet of music, ["score"] puts it away
			_put_score(v if v is Dictionary else {})
		"track_len":            # ["track_len", "a", 12]: this track goes round after 12 steps
			App.cur_pattern()["lens"][["a", "b", "c", "d"].find(String(v))] = int(a[2])
			App._pattern_changed()
		"paper":                # the big grid shows the track as sheet music
			get_parent().set_paper(bool(v))
		"ruler":                # ["ruler", true]: the slide rule in place of the keys
			App.set_ruler(bool(v), false)
		"fam_on":
			App.set_pattern_run("fam_on", bool(v))
		"kick_on":
			App.set_pattern_run("kick_on", bool(v))
		"fam_sound":            # ["fam_sound", "voice" or "kick", number]
			App.set_part(String(v))
			App.set_fam_sound(int(a[2]))
		"fam_steps":            # ["fam_steps", "voice" or "kick", [16 x 0, 1 or 2]]
			var on: Array = a[2]
			for i in mini(on.size(), Cfg.STEPS):
				App.set_fam_step(i, int(on[i]), String(v))
		"fam_notes":            # scale steps for the voice, 0 is the lowest
			for i in mini((v as Array).size(), Cfg.STEPS):
				App.fam()["v"]["deg"][i] = int(v[i])
			App.apply_fam()
			App.changed.emit("fam")
		"fam_len":              # ["fam_len", "voice" or "kick", steps]
			App.fam()["v" if String(v) == "voice" else "k"]["len"] = clampi(int(a[2]), 1, Cfg.STEPS)
			App.apply_fam()
			App.changed.emit("fam")
		"cable":                # ["cable", input, source, amount]
			App.set_cable(int(v), int(a[2]), int(a[3]) if a.size() > 3 else 100)
		"unplug":
			for j in 8:
				App.set_cable(j, 0)
		"clear_fx":
			App.engine.clear_fx()
			App.changed.emit("tape")
		"fx_latch":
			App.set_fx_latch(bool(v))
		"finishers_off":
			for i in (App.song["rack"]["on"] as Array).size():
				App.song["rack"]["on"][i] = 0
			App.apply_rack()
			App.changed.emit("fx")
		"dice_seed":
			App.dice = App.Dice.new(int(v))
		"select_fx":
			App.select_fx(int(v))
		# ---- styles, tracks and songs
		"style":                # ["style", id, pattern (1 is the first), "the parts to hear"]
			_put_style(String(v), int(a[2]) if a.size() > 2 else 1, String(a[3]) if a.size() > 3 else "")
		"parts":                # ["parts", "drums a c"]: only these are heard, "" for all
			_only_parts(String(v))
		"section":              # ["section", number]: go to this section of the song and choose it
			App.set_mode("song")
			App.select_section(int(v) - 1)
			App.engine.seek(int(Chain.start_of(App.song["chain"], int(v) - 1) * Cfg.STEPS * App.engine.samples_per_step()))
		"go":                   # ["go", bar]: to this bar of the song, the first is 1
			App.stop(true)                                   # whatever loops now is not the song
			App.set_mode("song")
			var chain: Array = App.song["chain"]
			App.select_section(Chain.at_bar(chain, int(v) - 1))
			App.engine.seek(int((int(v) - 1) * Cfg.STEPS * App.engine.samples_per_step()))
		"ending":               # ["ending", section, how it ends]
			for i in Chain.ENDINGS.size():
				if Chain.ENDINGS[i][0] == String(a[2]):
					App.song["chain"][int(v) - 1]["end"] = i
			App._chain_changed()
		"filter":               # ["filter", section, 0 nothing, 1 opens, 2 closes]
			App.song["chain"][int(v) - 1]["sweep"] = int(a[2])
			App._chain_changed()
		"fresh":                # an empty instrument
			App.new_project(true)
			App.song["lesson"] = true
			App.song["style"] = ""
			App.clear_pattern("all")
		"song_loop":            # stay in the chosen section
			App.set_song_loop(bool(v))
		"sound":                # ["sound", name from the list]: into the chosen place
			App.library.use_sound(String(v), a.size() < 3)
		"note_track":           # "a", "b", "c" or "d"
			App.set_note_track(["a", "b", "c", "d"].find(String(v)))
		"notes":                # ["notes", "a", "E2 . E2~ G2"]: a new line for this track, in words as in styles/
			var lane_i := ["a", "b", "c", "d"].find(String(v))
			var empty := Patterns.empty(Patterns.bars(App.cur_pattern()))
			if lane_i == 0:
				App.cur_pattern()["notes"] = empty["notes"]
			else:
				App.cur_pattern()["more"][lane_i - 1] = []
			Styles.read_notes(App.cur_pattern(), lane_i, String(a[2]))
			App._pattern_changed()
		"move":                 # ["move", "a", "k2", "0:20 32:90"]: this knob moves by itself, without the last one not any more
			var t := ["a", "b", "c", "d"].find(String(v))
			Moves.erase(App.cur_pattern(), t, Moves.KEYS.find(String(a[2])))
			if a.size() > 3:
				Moves.lane(App.cur_pattern(), t)[String(a[2])] = Moves.from_text(String(a[3]), Patterns.steps(App.cur_pattern()))
			get_parent().lines.knob = Moves.KEYS.find(String(a[2]))
			App.send_moves(t)
			App.changed.emit("knobs")
		"moves_view":           # the movements in the big grid
			if bool(v) and not (App.big and App.mode == "seq"):
				_do(["grid", true])
			if bool(get_parent().lines_on) != bool(v):
				get_parent().set_lines(bool(v))
		"catch":
			if App.catching != bool(v):
				App.set_catch(bool(v))
		"beat":                 # ["beat", "kick", "x...x...x...x..."]
			var d: int = Styles.DRUM_ROWS[String(v)]
			(App.cur_pattern()["drums"][d] as Array).fill(0)
			for key: String in App.cur_pattern()["dx"].keys():
				if key.begins_with("%d," % d):
					App.cur_pattern()["dx"].erase(key)
			Styles.read_drums(App.cur_pattern(), d, String(a[2]))
			App._pattern_changed()
		"bars":
			Patterns.set_bars(App.cur_pattern(), int(v))
			App._in_range()
			App._pattern_changed()
		"kit":
			App.library.use_kit(String(v))
		"pump":                 # ["pump", how deep, how long in beats, "kick" or "beat"]
			App.song["pump"] = {"amount": float(v), "time": float(a[2]) if a.size() > 2 else 0.6, "source": 1 if a.size() > 3 and String(a[3]) == "beat" else 0}
			App.apply_parts()
			App.changed.emit("knobs")
		"part_level":           # ["part_level", "b", 0.5]
			App.set_part_level(Chain.PARTS.find(String(v)), float(a[2]))
		"width":
			App.song["parts"][String(v)]["width"] = float(a[2])
			App.apply_parts()
			App.changed.emit("mix")
		"select_part":
			App.select_part(Chain.PARTS.find(String(v)))
		"turn":                 # ["turn", number, value]: a knob of the chosen sound, wherever the page is
			App.slot()["k"][int(v)] = float(a[2])
			App.apply_patch()
			App.changed.emit("knobs")
		"shape":                # ["shape", "env" or "mot" or "fxp", number, value]
			App.slot()[String(v)][int(a[2])] = float(a[3])
			App.apply_patch()
			App.changed.emit("knobs")
		"plug":                 # ["plug", "k2", "wobble", 0.4]: a cable of the chosen sound, ["plug"] takes all out
			if v == null:
				App.slot()["cables"] = {}
				App.apply_patch()
				App.changed.emit("plugs")
				App.changed.emit("knobs")
			else:
				App.set_plug(String(v), String(a[2]) if a.size() > 2 else "", float(a[3]) if a.size() > 3 else 9.0)
		"wall":                 # ["wall", name in walls/ or {...} as in such a file]: put it up and open WALL
			App.set_mode("wall")
			if v is Dictionary:
				App.wall.hang(v)
			else:
				App.wall.open(String(v))
			get_parent().wall.show_start()
		"wall_has":             # ["wall_has", {"cables": [...], "set": {...}}]: see to it that these are there
			App.set_mode("wall")
			App.wall.ensure(v)
		"wall_keys":            # ["wall_keys", true]: the keys below the wall, or not
			get_parent().wall.force_keys(1 if bool(v) else 0)
		"mono":                 # ["mono", 1]: 0 many notes, 1 one at a time, 2 one and tied
			App.slot()["mono"] = clampi(int(v), 0, 2)
			App.apply_patch()
			App.changed.emit("knobs")
		"grid":
			if bool(v) and not App.mode in ["drum", "seq"]:
				App.set_mode("seq")
			get_parent()._set_big(bool(v))
		"bank":
			App.set_fx_bank(int(v) - 1)
		"arp":                  # ["arp", how, speed, octaves, length], see Song.ARP_MODES
			App.slot()["arp"] = [int(v), int(a[2]), int(a[3]), float(a[4])]
			App.apply_patch()
			App.changed.emit("knobs")
		"swing":
			App.song["swing"] = float(v) * 0.66
			App.engine.swing = float(App.song["swing"])
			App.changed.emit("knobs")


# ------------------------------------------------------ styles and their parts

## Load a style into the lesson's project, or go back to it if it is there.
func _put_style(id: String, pattern: int, parts: String) -> void:
	var style: Dictionary = App.library.find_style(id)
	if style.is_empty():
		push_error("There is no style called %s" % id)
		return
	var on: bool = App.engine.playing and String(App.song.get("style", "")) == String(style["name"]) and not App.engine.song_on
	if on:                                       # let the music run, and only put things back
		var fresh := Styles.to_song(style, App.library)
		for key in ["slots", "tracks", "kit", "patterns", "parts", "pump", "chain", "space", "room", "swing"]:
			App.song[key] = fresh[key]
		App.apply_parts()
		for i in Cfg.PATTERNS:
			App.apply_pattern(i)
		for d in Cfg.DRUMS:
			App.apply_drum(d)
		for q in 4:
			App.apply_track(q)
		App.engine.swing = float(App.song["swing"])
		App.set_note_track(int(App.song["lane"]))
		App.apply_mix()
		App.apply_chain()
		App.set_tempo(float(style["bpm"]))
	else:
		App.library.apply_style(style)
		App.song["lesson"] = true
	App._forget_patterns()
	if int(App.song["pattern"]) != pattern - 1:
		App.set_pattern(pattern - 1)
	App.song["loop_start"] = 0
	App.song["loop_bars"] = 4
	App.set_loop_on(true)
	_only_parts(parts)


func _only_parts(parts: String) -> void:
	var list := parts.to_lower().split(" ", false)
	for i in Chain.PARTS.size() - 1:
		App.song["parts"][Chain.PARTS[i]]["mute"] = 0 if list.is_empty() or list.has(Chain.PARTS[i]) else 1
	App.apply_parts()
	App.changed.emit("mix")


## The parts that can be heard now.
func _heard_parts() -> PackedStringArray:
	var out: PackedStringArray = []
	for i in Chain.PARTS.size() - 1:
		if int(App.song["parts"][Chain.PARTS[i]]["mute"]) == 0:
			out.append(Chain.PARTS[i])
	return out


func _count_marks(what: String) -> int:
	var n := 0
	for st in App.cur_notes():
		if st != null and int(st.get(what, 0)) != 0:
			n += 1
	return n


# ------------------------------------------------------------ songs and maps

## Put a whole song on the tape and show its map. Twice the same one is quick.
func _put_song(id: String) -> void:
	if _on_tape == id and App.song_map.get("id", "") == id:
		return
	var m := Songs.find(id)
	if m.is_empty():
		push_error("There is no song called %s" % id)
		return
	App.stop(true)
	var names: Array = []
	for r: Dictionary in m["rows"]:
		names.append(r["name"])
	App.engine.tape_clear()
	Clips.forget()
	_plain_mix()
	App.set_tempo(Clips.tempo(int(m["bar"])))
	App.set_loop_on(false)
	App.song["track_names"] = names
	_on_tape = id
	App.show_map(m)
	if m["kind"] == "build":
		for t in names.size():
			_lay_row(t)
	else:
		for t in names.size():
			App.engine.set_tape_samples(t, Clips.compose(m["rows"][t]["parts"], int(m["bar"])))
	App.engine.seek(0)
	App.changed.emit("tape")


## Every track heard, equally loud and in the middle.
func _plain_mix() -> void:
	_ease.clear()
	for t in Cfg.TRACKS:
		App.song["levels"][t] = 0.8
		App.song["pans"][t] = 0.0
		App.song["mutes"][t] = 0
	App.apply_mix()


## Some bars of a song, moved to the start of the tape and looped there.
func _put_excerpt(id: String, from: int, bars: int) -> void:
	var here := "%s %d %d" % [id, from, bars]
	App.engine.rewind()
	if _on_tape == here:
		return
	var m := Songs.find(id)
	if m.is_empty():
		push_error("There is no song called %s" % id)
		return
	App.stop(true)
	App.engine.tape_clear()
	_plain_mix()
	App.set_tempo(Clips.tempo(int(m["bar"])))
	# the names of the layers would give away which style this is
	App.song["track_names"] = ["DRUMS", "BASS", "PADS", "MORE"].slice(0, (m["rows"] as Array).size())
	for t in (m["rows"] as Array).size():
		var pieces: Array = []
		for p: Array in m["rows"][t]["parts"]:
			var a := maxi(int(p[1]), from)
			var b := mini(int(p[1]) + int(p[2]), from + bars)
			if b > a:
				pieces.append([p[0], a - from, b - a, (int(p[3]) + a - int(p[1])) % Clips.BARS])
		App.engine.set_tape_samples(t, Clips.compose(pieces, int(m["bar"])))
	_on_tape = here
	App.song["loop_start"] = 0
	App.song["loop_bars"] = bars
	App.set_loop_on(true)
	App.engine.rewind()


## Only a map. The sound comes from somewhere else, or there is none.
func _put_map(id: String, list: Array) -> void:
	var m := Songs.find(id)
	if m.is_empty():
		push_error("There is no map called %s" % id)
		return
	if not list.is_empty():
		m["list"] = list
	App.stop(true)
	_on_tape = ""
	App.engine.tape_clear()
	_plain_mix()
	if not App.song.has("track_names"):
		App.song["track_names"] = []
	App.set_loop_on(false)
	if m["kind"] == "real":
		App.set_tempo(Songs.bpm(m))
	App.engine.seek(0)
	App.show_map(m)


func _stay(from: int, bars: int) -> void:
	if App.engine.loop_on and int(App.song["loop_start"]) == from and int(App.song["loop_bars"]) == bars:
		return                                   # already there: let it play on
	App.song["loop_start"] = from
	App.song["loop_bars"] = clampi(bars, 1, 64)
	App.set_loop_on(true)
	App.map_go(from)
	App.changed.emit("map")


func _run_from(bar: float) -> void:
	App.set_loop_on(false)
	App.map_go(bar)
	App.changed.emit("map")


## A section of the map was tapped: go there and play.
func map_section(i: int) -> void:
	var m: Dictionary = App.song_map
	var bar := Songs.start_of(m, i)
	App.song["loop_start"] = int(bar)            # what the LOOP button would then repeat
	App.song["loop_bars"] = clampi(int(m["sections"][i][1]), 1, 64)
	_run_from(bar)
	if not App.engine.playing:
		App.toggle_play()
	_tapped(i)


func _tapped(i: int) -> void:
	if not active() or solved:
		return
	(_s["tapped"] as Dictionary)[i] = true
	_s["last_tap"] = i
	if _wait().has("section") and not _ints(_wait()["section"]).has(i):
		_say(String(step().get("wrong", "Not that one.")), false)


## The name of a layer: mute it, or on a chart play its example.
func map_row(i: int) -> void:
	var m: Dictionary = App.song_map
	if m["kind"] == "chart":
		var play: Array = m["rows"][i].get("play", [])
		if play.is_empty():
			return
		m["playing"] = i
		_put_excerpt(play[0], int(play[1]), int(play[2]))
		if not App.engine.playing:
			App.toggle_play()
		App.show_map(m)
		_tapped(i)
	elif m["kind"] != "real" and i < Cfg.TRACKS:
		App.toggle_mute(i)
		App.changed.emit("map")


## Leaf through the maps.
func map_flip(dir: int) -> void:
	var list: Array = App.song_map.get("list", [])
	if list.is_empty():
		return
	_put_map(list[posmod(list.find(App.song_map["id"]) + dir, list.size())], list)
	(_s["leafed"] as Dictionary)[App.song_map["id"]] = true


## A square of an empty map: this layer on or off for this column.
func map_cell(row: int, column: int, on: int) -> void:
	var m: Dictionary = App.song_map
	m["rows"][row]["on"][column] = on
	_lay_row(row)
	App.changed.emit("map")


## Turn the squares of one layer into tape. The last bar before the layer
## stops is played by its "fill" clip, if it has one.
func _lay_row(t: int) -> void:
	var m: Dictionary = App.song_map
	var row: Dictionary = m["rows"][t]
	var on := _ints(row["on"])
	var pieces: Array = []
	var blocks: Array = []
	var at := 0
	for j in on.size():
		var n := int(m["sections"][j][1])
		if on[j] != 0:
			var last: bool = row.has("fill") and j + 1 < on.size() and on[j + 1] == 0
			pieces.append([row["clip"], at, n - (1 if last else 0), 0])
			if last:
				pieces.append([row["fill"][0], at + n - 1, 1, int(row["fill"][1])])
			blocks.append([at, n, ""])
		at += n
	row["blocks"] = blocks
	App.engine.set_tape_samples(t, Clips.compose(pieces, int(m["bar"])))
	App.changed.emit("tape")


## The map as a sentence, for whoever makes the music.
func map_words() -> String:
	var m: Dictionary = App.song_map
	var lines: PackedStringArray = []
	for row: Dictionary in m["rows"]:
		var spans: Array = []
		for b: Array in row["blocks"]:
			if not spans.is_empty() and spans[-1][1] == int(b[0]):
				spans[-1][1] += int(b[1])
			else:
				spans.append([int(b[0]), int(b[0]) + int(b[1])])
		var words := ", ".join(spans.map(func(s: Array) -> String: return "%d-%d" % [s[0] + 1, s[1]]))
		lines.append("%s: %s" % [row["name"], "bars " + words if words != "" else "never"])
	return "My map, %d bars at %d bpm. %s." % [roundi(Songs.length(m)), roundi(Songs.bpm(m)), "; ".join(lines)]


func map_copy() -> void:
	DisplayServer.clipboard_set(map_words())
	_s["copied"] = true
	App.toast.emit("Copied. Paste it into a chat with Claude.")


func _play_demo(demo, delay: float) -> void:
	var run := _demo_run
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	if run == _demo_run and demo is String:          # "score": what is on the sheet
		_play_sheet(run)
		return
	for item in demo:
		if run != _demo_run or not (item is Array):
			return
		var length := float(item[1]) if (item as Array).size() > 1 else 0.4
		var hold := float(item[2]) if (item as Array).size() > 2 else length * 0.92
		var what = item[0]
		if what is Array:
			for n in what:
				App.ping(int(n), hold, 0.8, not _blind())
		elif what != null and int(what) >= 0:
			App.ping(int(what), hold, 0.8, not _blind())
		await get_tree().create_timer(length).timeout


## Play what is on the sheet, and point at each note as it sounds.
func _play_sheet(run: int) -> void:
	var events: Array = App.score.get("events", [])
	var tick := 60.0 / float(App.song["bpm"]) / Notation.QUARTER
	var at := 0.0
	var was := int(App.score.get("at", -1))
	for q: Dictionary in Notation.played(events):
		if float(q["at"]) > at:
			await get_tree().create_timer((float(q["at"]) - at) * tick).timeout
		if run != _demo_run:
			return
		at = float(q["at"])
		App.score["at"] = q["first"]
		App.changed.emit("score")
		for n in (q["notes"] if not (q["notes"] as Array).is_empty() else [72]):
			App.ping(int(n), float(q["len"]) * tick * 0.9)
	await get_tree().create_timer(0.5).timeout
	if run == _demo_run:
		App.score["at"] = was
		App.changed.emit("score")


func replay_demo() -> void:
	if active() and step().has("demo"):
		_demo_run += 1
		if _judge != null and App.engine.playing:    # it has a beginning of its own
			App.stop(true)
		_play_demo(step()["demo"], 0.0)


func has_demo() -> bool:
	return active() and step().has("demo") and not completed


# ------------------------------------------------------------- listening

func _say(text: String, good: bool) -> void:
	feedback = text
	feedback_good = good
	said_at = Time.get_ticks_msec()
	updated.emit()


func _match(n: int, target: int, any_octave: bool) -> bool:
	return n == target or (any_octave and posmod(n - target, 12) == 0)


## The names on the buttons of a question, or nothing.
func choices() -> Array:
	return step().get("choices", []) if active() and not completed else []


func choose(i: int) -> void:
	if not active() or solved or not _wait().has("choose"):
		return
	if _wait()["choose"] is bool:                # any answer will do: it says how to go on
		for action in step().get("picks", [])[i]:
			_do(action)
		_s["chosen"] = true
	elif i == int(_wait()["choose"]):
		_s["chosen"] = true
	else:
		_s["misses"] = int(_s.get("misses", 0)) + 1
		var w = step().get("wrong", "Not quite. Listen again.")
		_say(String(w[i]) if w is Array else String(w), false)


# ------------------------------------------------------------ sheets of music

## A copy with whole numbers where a file has them: JSON only knows 3.0, and
## only text as a key.
func _whole(v):
	if v is float and v == floorf(v):
		return int(v)
	if v is Array:
		return (v as Array).map(func(x): return _whole(x))
	if v is Dictionary:
		var out := {}
		for k in v:
			out[int(k) if k is String and (k as String).is_valid_int() else k] = _whole(v[k])
		return out
	return v


## Put up a sheet: {"text": "C4:q E4 G4:h"} or a picture, see ui/score.gd.
func _put_score(spec: Dictionary) -> void:
	if spec.is_empty():
		App.show_score({})
		return
	var s: Dictionary = _whole(spec)
	if s.has("track"):                           # a track of the pattern, as it would be printed
		var lane := ["a", "b", "c", "d"].find(String(s["track"]))
		s["events"] = Notation.from_pattern(App.cur_pattern(), lane)
	if s.has("text"):
		var errors: PackedStringArray = []
		s["events"] = Notation.read(String(s["text"]), errors)
		for e in errors:
			push_error("%s: %s" % [current.get("id", ""), e])
	App.show_score(s)


## Get ready for a step that wants the sheet to be played.
func _start_reading() -> void:
	var w := _wait()
	_judge = null
	App.score.erase("marks")
	App.score["at"] = -1
	if App.score.size() == 1:
		App.score.clear()
		return
	App.score.erase("ghost")
	App.score.erase("placed")
	if w.has("read"):
		_s["read"] = Notation.played(App.score.get("events", []))
		_s["r"] = 0
		App.score["at"] = int(_s["read"][0]["first"]) if not (_s["read"] as Array).is_empty() else -1
	elif w.has("tap") or w.has("perform"):
		App.score["line"] = true
		_judge = Judge.new(App.score.get("events", []), App.score_length(), float(w.get("loose", 1.7)), w.has("perform"))
	App.changed.emit("score")


## The next written note was due, and `n` was played.
func _read_note(n: int) -> void:
	var list: Array = _s["read"]
	var i := int(_s["r"])
	if i >= list.size():
		return
	var want := _ints(list[i]["notes"])
	var have: Array = App.sounding_notes()
	var loose := bool(_wait().get("any_octave", false))
	if want.any(func(t: int) -> bool: return _match(n, t, loose)):
		if not want.all(func(t: int) -> bool: return have.any(func(h) -> bool: return _match(int(h), t, loose))):
			return                                         # the rest of a chord is still to come
		_s["r"] = i + 1
		_s["slips"] = 0
		var marks: Dictionary = App.score.get("marks", {})
		marks[int(list[i]["first"])] = "good"
		App.score["marks"] = marks
		App.score["at"] = int(list[i + 1]["first"]) if i + 1 < list.size() else -1
		App.hint["keys"] = []
		App.hint["next"] = -1
		feedback = ""
		updated.emit()
	else:
		_s["slips"] = int(_s.get("slips", 0)) + 1
		_s["slipped"] = 1
		var words := "That was %s. " % Theory.note_name(n, false)
		if int(_s["slips"]) >= 3:
			App.hint["keys"] = want
			words += "It is %s, the glowing key." % Theory.note_name(want[0], false)
		elif want[0] > n:
			words += "The written one is higher." if absi(want[0] - n) > 2 else "The written one is just above."
		else:
			words += "The written one is lower." if absi(want[0] - n) > 2 else "The written one is just below."
		_say(words, false)
	App.changed.emit("score")


## Something was struck while a rhythm is running.
func _beat(notes: Array) -> void:
	if _judge == null or not App.engine.playing:
		return
	_follow_rhythm()                                       # a new round may have begun this very moment
	_judge.hit(App.score_tick(), notes)
	App.score["marks"] = _judge.marks
	App.changed.emit("score")


func _follow_rhythm() -> void:
	if _judge == null or solved or not App.engine.playing:
		return
	var v := _judge.follow(App.score_tick())
	if v.is_empty():
		return
	App.score["marks"] = _judge.marks
	App.changed.emit("score")
	if bool(v["ok"]) and _judge.rounds >= int(_wait().get("rounds", 1)):
		_s["in_time"] = true
	else:
		if not bool(v["ok"]):
			_s["misses"] = int(_s.get("misses", 0)) + 1
		_say(String(v["text"]) if not bool(v["ok"]) else String(v["text"]) + " Once more.", bool(v["ok"]))


## A finger put a note on the staff.
func staff_hit(n: int) -> void:
	App.ping(n, 0.5)
	if not active() or solved or not _wait().has("place"):
		return
	var want := _ints(_wait()["place"])
	var i := int(_s.get("p", 0))
	if i < want.size() and n == want[i]:
		_s["p"] = i + 1
		App.score["ghost_mark"] = "good"
		var placed: Array = App.score.get("placed", [])
		placed.append([n, App.score.get("ghost_x", 200.0 + 90.0 * i)])
		App.score["placed"] = placed
		if i + 1 < want.size():
			_say("Yes, %s. Now %s." % [Theory.note_name(n, false), Theory.note_name(want[i + 1], false)], true)
	elif i < want.size():
		App.score["ghost_mark"] = "bad"
		_say("That is %s. Go %s." % [Theory.note_name(n, false), "up" if want[i] > n else "down"], false)
	App.changed.emit("score")


## A finger on a picture: a note of the circle, or a chord of the family.
func picture_hit(what: int) -> void:
	if String(App.score.get("kind", "")) == "family":
		_ring(what)
		return
	var n := 60 + what if what < 8 else 48 + what
	if bool(App.score.get("tap_key", false)):
		App.set_key(what)
		App.changed.emit("score")
	App.ping(n, 0.7)
	if not active() or solved:
		return
	_s["picked_pc"] = what
	if _wait().has("walk"):
		_walk(what)


## Step from note to note on the circle.
func _walk(pc: int) -> void:
	var want := _ints(_wait()["walk"])
	var i := int(_s.get("w", 0))
	if i < want.size() and posmod(want[i], 12) == posmod(pc, 12):
		_s["w"] = i + 1
		var seen: Dictionary = App.score.get("seen", {})
		seen[posmod(pc, 12)] = true
		App.score["seen"] = seen
		if i > 0:
			var path: Array = App.score.get("path", [])
			var from := posmod(want[i - 1] * 7, 12)
			path.append([from, (from + 1) % 12])
			App.score["path"] = path
		feedback = ""
		updated.emit()
	elif i < want.size():
		_say("That was %s. Next is %s." % [Theory.pitch_class_name(pc), Theory.pitch_class_name(want[i])], false)
	App.changed.emit("score")


## Play a chord of the family, as close to the last one as it goes.
func _ring(degree: int) -> void:
	var key := int(App.song["key"])
	var scale := Theory.chord_scale(String(App.song["scale"]))
	var root := 60 + key + int(Theory.scale_intervals(scale)[degree])
	var notes := Array(Theory.diatonic_chord(root, key, scale))
	var near: Array = _s.get("rang", [])
	if not near.is_empty():
		var best := INF
		var pick := notes
		for turn in 3:
			for shift in [-12, 0, 12]:
				var form: Array = []
				for k in 3:
					form.append(int(notes[k]) + (12 if k < turn else 0) + shift)
				var d := Pictures.distance(near, form) + absf((int(form.min()) + int(form.max())) * 0.5 - 65.0) * 0.3
				if d < best:
					best = d
					pick = form
		notes = pick
	_s["rang"] = notes
	for n in notes:
		App.ping(int(n), 0.9)
	App.ping(root - 12 if root - 12 >= 48 else root, 0.9)
	_hear_chord(notes)


## A chord has sounded, by hand or from the picture: does it go on with the row?
func _hear_chord(notes: Array) -> void:
	if not active() or solved:
		return
	var c := Theory.detect_chord(notes)
	if c.is_empty() or String(c["quality"]) == "interval":
		return
	var w := _wait()
	if w.has("path"):                            # any chords, but the last one is given
		var way: Array = _s.get("way", [])
		var name := String(c["name"]).get_slice("/", 0)
		if way.is_empty() or way[-1] != name:
			way.append(name)
			_s["way"] = way
			if way.size() < int(w["path"]):
				_say("%s, %d of %d." % [" ".join(way.slice(-6)), way.size(), int(w["path"])], true)
			elif name != String(w.get("end", name)):
				_say("%d chords. Now bring it home to %s." % [way.size(), w["end"]], true)
	if w.has("chords"):
		var want: Array = w["chords"]
		var i := int(_s.get("c", 0))
		if i < want.size() and String(c["name"]).get_slice("/", 0) == String(want[i]):
			var made: Array = _s.get("made", [])
			if i > 0 and w.has("travel"):
				var far := Pictures.distance(made[-1], notes)
				if far > int(w["travel"]):
					_say("%s is right, but you moved %d half steps. %d or fewer." % [want[i], far, int(w["travel"])], false)
					return
			_s["c"] = i + 1
			made.append(notes.duplicate())
			_s["made"] = made
			if String(App.score.get("kind", "")) == "voices":
				App.score["chords"] = made
				App.changed.emit("score")
			if i + 1 < want.size():
				_say("%s. Now %s." % [want[i], want[i + 1]], true)
		elif i < want.size() and notes.size() >= 3 and (i == 0 or String(c["name"]).get_slice("/", 0) != String(want[i - 1])):
			_say("That was %s. Now %s." % [String(c["name"]), want[i]], false)


func _on_note(n: int, _vel: float) -> void:
	if not active() or solved or App.auto_note:
		return
	var w := _wait()
	if App.emit_index == 0:
		if _judge != null:
			_beat([n])
		if w.has("read"):
			_read_note(n)
			return
		if w.has("walk"):
			_walk(posmod(n, 12))
	if w.has("chords") or w.has("path"):
		# one key can make a whole chord: then it alone counts, even while the
		# one before is still held
		if App.last_notes.size() >= 3:
			if App.emit_index == 0:
				_hear_chord(Array(App.last_notes))
		elif App.sounding_notes().size() >= 3:
			_hear_chord(App.sounding_notes())
	if w.has("pairs") and App.sounding_notes().size() == 2:
		var two: Array = App.sounding_notes()
		(_s["tapped"] as Dictionary)[absi(int(two[0]) - int(two[1]))] = true
	var loose := bool(w.get("any_octave", false))
	if w.has("chord"):
		var want := _ints(w["chord"])
		var have: Array = App.sounding_notes()
		var all := true
		for t in want:
			var found := false
			for h in have:
				if _match(int(h), t, loose):
					found = true
			if not found:
				all = false
		if all:
			_s["chord"] = true
	# in chord mode only the key that was pressed counts, not the notes added on top
	if App.emit_index > 0:
		return
	if w.has("note"):
		if _match(n, int(w["note"]), loose):
			_s["note"] = true
		else:
			_say("That was %s. Look for the glowing key." % Theory.note_name(n), false)
	if w.has("seq"):
		var seq := _ints(w["seq"])
		var i := int(_s["i"])
		if i < seq.size():
			if bool(step().get("ear", false)) and not _match(n, seq[i], loose):
				_s["misses"] = int(_s.get("misses", 0)) + 1
				_say("Higher." if seq[i] > n else "Lower.", false)
			elif _match(n, seq[i], loose):
				_s["i"] = i + 1
				feedback = ""
				_set_hint()
				updated.emit()
			else:
				_say("That was %s. Next is %s." % [Theory.note_name(n, false), Theory.note_name(seq[i], false)], false)
	_s["count"] = int(_s["count"]) + 1
	(_s["set"] as Dictionary)[posmod(n, 12)] = true


func _on_drum(d: int) -> void:
	if not active() or solved:
		return
	var w := _wait()
	if _judge != null:
		_beat([])
	if w.has("drum"):
		if d == int(w["drum"]):
			_s["drum"] = true
	_s["count"] = int(_s["count"]) + 1


func _on_notice(kind: String) -> void:
	if kind == "take_done":
		_s["take"] = true


func _on_step(step_i: int) -> void:
	if step_i == 0 and active():
		_s["bars"] = int(_s.get("bars", -1)) + 1


func _process(dt: float) -> void:
	_glide(dt)
	_follow_rhythm()
	if App.engine.playing and not App.engine.loop_on and not App.song_map.is_empty() and App.song_map["kind"] != "chart":
		if App.map_bar() >= Songs.length(App.song_map):
			App.stop(true)                           # the song is over
			App.engine.seek(0)
	if not active() or completed:
		return
	if solved:
		if _advance_at > 0 and Time.get_ticks_msec() >= _advance_at:
			_advance_at = 0
			next()
		return
	_looks += 1
	if _check():
		solved = true
		if int(_s.get("misses", 0)) == 0 and int(_s.get("slipped", 0)) == 0:
			_clean += 1
		var praise: PackedStringArray = ["Yes.", "That's it.", "Nice.", "Got it.", "Exactly."]
		var word := String(step().get("after", praise[index % praise.size()]))
		if has_ab() and not step().has("after"):
			word = "Go back and forth as often as you like, then NEXT."
		_say(word, true)
		App.hint = {}
		if has_ab():                           # stay, to listen again now that the answer is known
			return
		if is_practice():
			_advance_at = Time.get_ticks_msec() + 900
			return
		if _looks <= 2:
			# done before it could be read: whoever went ahead decides when to go on
			if not step().has("after"):
				_say("Already done. NEXT when you have read it.", true)
			return
		# leave time to read what there is to say; NEXT is there for the impatient
		_advance_at = Time.get_ticks_msec() + clampi(700 + word.length() * 60, 900, 12000)


## Is the current step's task done?
func _check() -> bool:
	var w := _wait()
	if w.is_empty():
		return false
	for key in w:
		var v = w[key]
		var ok := true
		match String(key):
			"any_octave":
				ok = true
			"choose":
				ok = bool(_s.get("chosen", false))
			"read":                      # the sheet has been played, in order
				ok = int(_s.get("r", 0)) >= (_s.get("read", []) as Array).size()
			"tap", "perform":            # a round without a mistake
				ok = bool(_s.get("in_time", false))
			"loose", "rounds", "travel", "need", "least", "end":
				ok = true
			"path":
				var way: Array = _s.get("way", [])
				ok = way.size() >= int(v) and way[-1] == String(w.get("end", way[-1]))
			"pairs":                     # so many different intervals have been held
				ok = (_s["tapped"] as Dictionary).size() >= int(v)
			"paper":
				ok = App.big and bool(get_parent().paper) == bool(v)
			"ticks":                     # so many of the coach's six points
				var said := Melody.review(App.cur_pattern(), int(App.song["lane"]))
				var done := 0
				for rule in ["lands", "steps", "peak", "returns", "breathes", "home"]:
					done += 1 if bool(said[rule][0]) else 0
				ok = done >= int(v)
			"place":
				ok = int(_s.get("p", 0)) >= (v as Array).size()
			"walk":
				ok = int(_s.get("w", 0)) >= (v as Array).size()
			"chords":
				ok = int(_s.get("c", 0)) >= (v as Array).size()
			"chord_is":                  # this chord sounds: "G7", "C/E"
				var c := Theory.detect_chord(App.sounding_notes())
				ok = not c.is_empty() and (v as Array if v is Array else [v]).has(String(c["name"]))
			"melody":                    # the chosen track is a tune with these qualities
				ok = _check_tune(v)
			"note":
				ok = bool(_s.get("note", false))
			"seq":
				ok = int(_s["i"]) >= (v as Array).size()
			"chord":
				ok = bool(_s.get("chord", false))
			"notes":
				ok = int(_s["count"]) >= int(v)
			"distinct":
				ok = (_s["set"] as Dictionary).size() >= int(v)
			"drum":
				ok = bool(_s.get("drum", false))
			"drums":
				ok = int(_s["count"]) >= int(v)
			"mode":
				ok = App.mode == String(v)
			"page":
				ok = App.page_name() == String(v)
			"engine":
				ok = App.engine_id() == String(v)
			"engine_changed":
				ok = App.engine_id() != String(v)
			"slot":
				ok = int(App.song["slot"]) == int(v)
			"lock":
				ok = bool(App.song["lock"]) == bool(v)
			"chord_mode":
				ok = int(App.song["chord"]) == int(v)
			"key":
				ok = int(App.song["key"]) == int(v)
			"scale":
				ok = (v as Array).has(String(App.song["scale"])) if v is Array else String(App.song["scale"]) == String(v)
			"octave":
				ok = int(App.song["octave"]) == int(v)
			"playing":
				ok = App.engine.playing == bool(v)
			"recording":
				ok = App.engine.recording == bool(v)
			"take":
				ok = bool(_s["take"])
			"track_audio":
				ok = App.engine.tape_has(int(v))
			"knob":
				ok = _check_knob(int(v), w)
			"above", "below", "moved":
				ok = true
			"any_knob":
				ok = false
				var infos: Array = App.knob_info()
				for i in 4:
					if absf(float(infos[i].get("value", 0.0)) - float((_s["knob0"] as Dictionary).get(i, 0.0))) >= 0.1:
						ok = true
			"track":
				ok = int(App.song["track"]) == int(v)
			"track_empty":
				ok = not App.engine.tape_has(int(v))
			"drum_steps":
				ok = _check_drum_steps(v, 1)
			"drum_accents":
				ok = _check_drum_steps(v, 2)
			"steps_filled":
				var filled := 0
				for st in App.cur_notes():
					if st != null:
						filled += 1
				ok = filled >= int(v)
			"step_selected":
				ok = (App.sel_step >= 0) == bool(v)
			"tempo_above":
				ok = float(App.song["bpm"]) > float(v)
			"tempo_below":
				ok = float(App.song["bpm"]) < float(v)
			"bars":
				ok = int(_s.get("bars", -1)) >= int(v)
			"export":
				ok = App.exports_done > int(_s["export"])
			"visual":
				ok = App.view_visual == bool(v)
			"both":                      # both versions of an "ab" have been on
				ok = int(_s.get("heard", 0)) == 3
			"pick":
				ok = bool(_s.get("picked", false))
			"muted":                     # exactly these tracks are muted
				ok = true
				for t in Cfg.TRACKS:
					ok = ok and (int(App.song["mutes"][t]) != 0) == _ints(v).has(t)
			"reach":                     # the music has come to this bar of the map
				ok = App.engine.playing and App.map_bar() >= float(v)
			"section":                   # one of these sections was tapped
				ok = _ints(v).has(int(_s.get("last_tap", -1)))
			"tried":                     # this many different sections or names were tapped, or all of these
				if v is Array:
					ok = _ints(v).all(func(i: int) -> bool: return (_s["tapped"] as Dictionary).has(i))
				else:
					ok = (_s["tapped"] as Dictionary).size() >= int(v)
			"leafed":                    # this many other maps were looked at
				ok = (_s["leafed"] as Dictionary).size() >= int(v)
			"shown":                     # one of these maps is on show
				ok = (v as Array).has(App.song_map.get("id", ""))
			"cells":                     # squares of an empty map: 1 on, 0 off, null either
				ok = true
				for r: String in v:
					var on: Array = App.song_map["rows"][int(r)]["on"]
					for j in (v[r] as Array).size():
						ok = ok and (v[r][j] == null or int(v[r][j]) == int(on[j]))
			"copied":
				ok = bool(_s.get("copied", false))
			"loop":
				ok = bool(App.song["loop_on"]) == bool(v)
			"fx":
				ok = int(App.slot()["fx"]) == int(v)
			"fx_on":
				ok = (int(App.slot()["fx"]) != 0) == bool(v)
			"part":
				ok = App.part == String(v)
			"lane":
				ok = App.surface == "steps" and App.lane == String(v)
			"surface":
				ok = App.surface == String(v)
			"ruler":
				ok = App.ruler == bool(v)
			"run":                       # one finger has passed this many keys without lifting
				ok = App.longest_run() >= int(v)
			"shake":                     # the finger is this far up on the slide rule
				ok = App.shake() >= float(v)
			"fam_steps":                 # at least this many steps switched on
				ok = _count_on(App.fam()["v"]["on"], 1) >= int(v)
			"kick_steps":
				ok = _has_steps(App.fam()["k"]["on"], v, 1)
			"kick_count":
				ok = _count_on(App.fam()["k"]["on"], 1) >= int(v)
			"accents":
				ok = _count_on(App.fam_lanes()["on"], 2) >= int(v)
			"locks":
				var locked := 0
				for l in App.fam_lanes()["locks"]:
					if not (l as Dictionary).is_empty():
						locked += 1
				ok = locked >= int(v)
			"lane_used":                 # some step has a value that is not the usual one
				ok = _lane_used(String(v))
			"cable":                     # [input, source] or just any cable (true)
				ok = false
				var cables: Array = App.fam()["cables"]["c"]
				if v is Array:
					ok = int(cables[int(v[0])][0]) == int(v[1])
				else:
					for c in cables:
						ok = ok or int(c[0]) > 0
			"maker":
				ok = int(App.maker()[0]) == int(v)
			"length":
				ok = int(App.fam_lanes()["len"]) == int(v)
			"roll":
				ok = String(_s.get("roll", "")) == String(v) or (v is bool and _s.has("roll"))
			"kicked":
				ok = bool(_s.get("kicked", false))
			"voice_steps":
				ok = _has_steps(App.fam()["v"]["on"], v, 1)
			"voice_accents":
				ok = _has_steps(App.fam()["v"]["on"], v, 2)
			"tune":                      # the lit steps play at least this many different notes
				var heights := {}
				for i in Cfg.STEPS:
					if int(App.fam()["v"]["on"][i]) > 0:
						heights[int(App.fam()["v"]["deg"][i])] = true
				ok = heights.size() >= int(v)
			"new_sound":
				ok = App.fam_sound_name() != String(_s["sound0"])
			"kick_hits":                 # exactly this many
				ok = _count_on((App.fam()["k"]["on"] as Array).slice(0, int(App.fam()["k"]["len"])), 1) == int(v)
			"rules":                     # this many steps with a rule or the coin toss
				var ruled := 0
				for c in App.fam_lanes()["cond"]:
					ruled += 1 if int(c) > 0 else 0
				ok = ruled >= int(v)
			"unplugged":
				ok = _cables_in() < int(_s["cables0"])
			"pads_tried":                # these pads, or just this many, were held at some time
				var bits := int(_s.get("pads_held", 0))
				if v is Array:
					for pad in _ints(v):
						ok = ok and (bits >> pad) & 1 == 1
				else:
					ok = _bits_on(bits) >= int(v)
			"pads_together":
				ok = int(_s.get("most_pads", 0)) >= int(v)
			"select_fx":
				ok = App.sel_fx == int(v)
			"latch":
				ok = App.fx_latch == bool(v)
			"fx_on_tape":
				ok = App.engine.fx_used() == bool(v)
			"finisher":                  # 0 to 4
				ok = int(App.song["rack"]["on"][int(v)]) != 0
			"fam_on":
				ok = bool(App.song["fam_on"]) == bool(v)
			"drum_on":
				ok = bool(App.song["drum_on"]) == bool(v)
			"seq_on":
				ok = bool(App.song["seq_on"]) == bool(v)
			# ---- styles, tracks and songs
			"hear":                      # these parts are not muted: "a" or "drums b"
				for part in String(v).split(" ", false):
					ok = ok and _heard_parts().has(part)
			"silent":                    # these are
				for part in String(v).split(" ", false):
					ok = ok and not _heard_parts().has(part)
			"no_drum_steps":             # {"0": [4, 12]}: nothing on these steps
				for d in v:
					for s in v[d]:
						ok = ok and int(App.cur_pattern()["drums"][int(d)][int(s)]) == 0
			"note_steps":                # the current track has a note on each of these steps
				for s in _ints(v):
					ok = ok and Patterns.note_at(App.cur_pattern(), int(App.song["lane"]), s) != null
			"of":                        # ... and every note there is one of these, in any octave
				for st in App.cur_notes():
					if st != null:
						for n in st["n"]:
							ok = ok and _ints(v).any(func(want: int) -> bool: return posmod(int(n) - want, 12) == 0)
			"line_notes":                # at least so many different notes on the current track
				var heights := {}
				for st in App.cur_notes():
					if st != null:
						for n in st["n"]:
							heights[int(n)] = true
				ok = heights.size() >= int(v)
			"slides":
				ok = _count_marks("slide") >= int(v)
			"note_accents":
				ok = _count_marks("accent") >= int(v)
			"grid":
				ok = App.big == bool(v)
			"note_track":
				ok = int(App.song["lane"]) == ["a", "b", "c", "d"].find(String(v))
			"sound":                     # one of these from the list of sounds
				ok = (v as Array).has(String(App.slot()["name"])) if v is Array else String(App.slot()["name"]) == String(v)
			"sound_changed":             # any other sound than this one
				ok = String(App.slot()["name"]) != String(v)
			"kit":
				ok = String(App.song.get("kit_name", "")) == String(v)
			"kit_changed":
				ok = String(App.song.get("kit_name", "")) != String(v)
			"kind":                      # [pad, one of these kinds]
				ok = _ints(v[1]).has(int(App.song["kit"][int(v[0])][0]))
			"pattern":                   # 1 is the first
				ok = int(App.song["pattern"]) == int(v) - 1
			"bars_long":
				ok = Patterns.bars(App.cur_pattern()) == int(v)
			"sections":
				ok = (App.song["chain"] as Array).size() >= int(v)
			"song_bars":
				ok = Chain.total(App.song["chain"]) >= int(v)
			"chosen":                    # this section of the song, the first is 1
				ok = App.sel_section == int(v) - 1
			"hits":                      # so many drum hits in the pattern
				var hits := 0
				for row: Array in App.cur_pattern()["drums"]:
					hits += _count_on(row, 1)
				ok = hits >= int(v)
			"arranged":                  # some part rests somewhere, and some section has an ending
				var rests := false
				var ends := false
				for s: Dictionary in App.song["chain"]:
					rests = rests or not (s["off"] as Array).is_empty()
					ends = ends or int(s["end"]) > 0
				ok = rests and ends
			"ending":                    # the chosen section ends with one of these
				ok = (v as Array).has(Chain.ENDINGS[int(App.cur_section().get("end", 0))][0])
			"sweep":                     # its filter: 1 opens, 2 closes
				ok = int(App.cur_section().get("sweep", 0)) == int(v)
			"rests":                     # these parts rest in the chosen section
				for part in String(v).split(" ", false):
					ok = ok and (App.cur_section().get("off", []) as Array).has(part)
			"song_at":                   # the song is playing and has come to this section
				ok = App.engine.playing and App.engine.song_on and int(App.engine.section) >= int(v) - 1
			"any_song_at":               # the last section of the song
				ok = App.engine.playing and App.engine.song_on and int(App.engine.section) >= (App.song["chain"] as Array).size() - 1
			"arp_on":
				ok = (int(App.slot()["arp"][0]) != 0) == bool(v)
			"bank":
				ok = App.fx_bank == int(v) - 1
			"pump_above":
				ok = float(App.song["pump"]["amount"]) >= float(v)
			"swing_above":
				ok = float(App.song["swing"]) / 0.66 >= float(v)
			"plug":                      # ["k2", "wobble"]: this cable of the chosen sound, or just any (true)
				var plugs: Dictionary = App.slot()["cables"]
				ok = not plugs.is_empty() if v is bool else plugs.has(String(v[0])) and String(plugs[String(v[0])][0]) == String(v[1])
			"tricks":
				ok = App.tricks_open == bool(v)
			"trick":                     # one of these tricks has been done, as often as "times" says
				var often := 0
				for one in (v if v is Array else [v]):
					often += int((_s["tricks"] as Dictionary).get(String(one), 0))
				ok = often >= int(w.get("times", 1))
			"times":
				ok = true
			"catching":
				ok = App.catching == bool(v)
			"moves":                     # this knob of the track moves by itself ("" for any), and no finger is on it
				ok = _check_moves(String(v), w)
			"span", "rises":
				ok = true
			"moving":                    # so many knobs of the track do
				ok = Moves.lane(App.cur_pattern(), int(App.song["lane"])).values().filter(func(l: Array) -> bool: return not Moves.is_blank(l)).size() >= int(v)
			"overruled":                 # a finger has turned a moving knob, without CATCH
				_s["overruled"] = bool(_s.get("overruled", false)) or App.overruled()
				ok = _s["overruled"]
			"moves_view":
				ok = (App.big and get_parent().lines_on) == bool(v)
			"held":                      # so many keys at once
				ok = App.sounding_notes().size() >= int(v)
			# ---- the wall
			"wall_cable":                # this cable is there, or all of these; "*" stands for anything
				for c: String in (v if v is Array else [v]):
					ok = ok and App.wall.has_cable(c)
			"wall_no_cable":             # and none like these
				for c: String in (v if v is Array else [v]):
					ok = ok and not App.wall.has_cable(c)
			"wall_more":                 # so many cables have been plugged in since the step began
				ok = App.wall.plugged - int(_s["plugged0"]) >= int(v)
			"wall_knob":                 # "filter.cutoff", or any of these; with "above", "below" or "moved"
				ok = (v if v is Array else [v]).any(func(k: String) -> bool: return _knob_is(App.wall.knob(k), _knob_then(k), w))
			"wall_knobs":                # {"steps.length": [0.5, 0.6]}: all of these between two places
				for k: String in v:
					ok = ok and App.wall.knob(k) >= float(v[k][0]) - 0.001 and App.wall.knob(k) <= float(v[k][1]) + 0.001
			"wall_amount":               # the same for how strongly the cable into "filter.cutoff" pulls
				var id := String(v).get_slice(".", 0)
				var into := String(v).get_slice(".", 1)
				ok = _knob_is(App.wall.amount(id, into), _amount_then(id, into), w)
			"wall_mods":                 # these modules are there
				ok = (v as Array).all(func(id: String) -> bool: return App.Wall.index_of(App.wall.now(), id) >= 0)
			"wall_told":                 # somebody has asked what this module is for
				ok = App.wall.sel == String(v)
			"wall_check":                # or asked CHECK
				ok = App.wall.asked > int(_s["asked0"])
			"wall_bars":                 # so many bars of STEPS stand elsewhere than before
				ok = _steps_changed(0) >= int(v)
			"wall_lamps":                # so many of its lamps are switched
				ok = _steps_changed(8) >= int(v)
			"wall_heard":                # this loud at least
				ok = App.engine.FULL and App.engine.part_now[App.WALL_PART] >= float(v)
			"wall_finger":               # so many seconds of a finger on FINGER
				if App.wall.touched:
					_s["finger"] = float(_s.get("finger", 0.0)) + get_process_delta_time()
				ok = float(_s.get("finger", 0.0)) >= float(v)
			"wall_open":                 # one of these ready-made walls is up, or just another one (true)
				var hangs := String(App.wall.now()["name"])
				ok = (v as Array).has(hangs) if v is Array else hangs != String(_s["wall0"]["name"])
			"wall_on":
				ok = App.wall.is_on() == bool(v)
			_:
				ok = true
		if not ok:
			return false
	return true


## Has a knob been turned, or is it where it should be?
func _knob_is(now: float, before: float, w: Dictionary) -> bool:
	if w.has("above") and now < float(w["above"]):
		return false
	if w.has("below") and now > float(w["below"]):
		return false
	return w.has("above") or w.has("below") or absf(now - before) >= float(w.get("moved", 0.1))


func _knob_then(name: String) -> float:
	var m: Dictionary = App.Wall.find(_s["wall0"], name.get_slice(".", 0))
	var i: int = App.Wall.place_in(m["kind"], "knobs", name.get_slice(".", 1)) if not m.is_empty() else -1
	return float(m["k"][i]) if i >= 0 else -1.0


func _amount_then(id: String, input: String) -> float:
	var c: Array = App.Wall.cable_into(_s["wall0"], id, input)
	return float(c[4]) if not c.is_empty() else 0.0


## How many bars (from 0) or lamps (from 8) of any STEPS are not as they were.
func _steps_changed(from: int) -> int:
	var n := 0
	for m: Dictionary in App.wall.now()["mods"]:
		var old: Dictionary = App.Wall.find(_s["wall0"], m["id"])
		if m.has("d") and old.has("d"):
			for i in range(from, from + 8):
				n += 1 if absf(float(m["d"][i]) - float(old["d"][i])) > 0.03 else 0
	return n


## Does this knob move, far enough ("span") and, if that is asked, higher at the
## end than at the beginning ("rises")?
func _check_moves(key: String, w: Dictionary) -> bool:
	var track := int(App.song["lane"])
	var all := Moves.lane(App.cur_pattern(), track)
	for name: String in all:
		if (key != "" and name != key) or App.hand_on(track, Moves.KEYS.find(name)):
			continue
		var line: Array = (all[name] as Array).filter(func(v) -> bool: return int(v) >= 0)
		if line.size() < 4 or (line.max() - line.min()) / Moves.FULL_SCALE < float(w.get("span", 0.0)):
			continue
		if w.has("rises"):
			if line.size() < (all[name] as Array).size() * 0.8:
				continue
			@warning_ignore("integer_division")
			var q := maxi(line.size() / 8, 1)
			var first: float = line.slice(0, q).reduce(func(x, y): return x + y) / q
			var last: float = line.slice(-q).reduce(func(x, y): return x + y) / q
			if (last - first) / Moves.FULL_SCALE < float(w["rises"]):
				continue
		return true
	return false


## Look at the tune and say what is still missing, once for every change.
func _check_tune(rules) -> bool:
	var pat: Dictionary = App.cur_pattern()
	var lane := int(App.song["lane"])
	var sig := str(Patterns.notes(pat, lane))
	if sig == _tuned:
		return bool(_s.get("tune_ok", false))
	var touched := _tuned != ""                  # no advice before anything has been tried
	_tuned = sig
	var said := Melody.review(pat, lane)
	var ok := true
	var text := ""
	var many := Melody.tune(pat, lane).size()
	var least := int(_wait().get("least", 0))    # so many notes at least
	if many < least:
		ok = false
		text = "%d of %d notes." % [many, least]
	for rule: String in rules:
		if not bool(said[rule][0]):
			ok = false
			text = String(said[rule][1])
			break
	_s["tune_ok"] = ok
	if not ok and touched and many >= int(_wait().get("need", 3)):
		_say(text, false)
	App.changed.emit("score")
	return ok


static func _bits_on(bits: int) -> int:
	var n := 0
	while bits > 0:
		n += bits & 1
		bits >>= 1
	return n


func _count_on(row: Array, at_least: int) -> int:
	var n := 0
	for x in row:
		if int(x) >= at_least:
			n += 1
	return n


func _has_steps(row: Array, wanted, at_least: int) -> bool:
	for i in _ints(wanted):
		if int(row[i]) < at_least:
			return false
	return true


func _lane_used(lane: String) -> bool:
	var f: Dictionary = App.fam_lanes()
	for i in Cfg.STEPS:
		if int(f["on"][i]) == 0:
			continue
		match lane:
			"loud":
				if float(f["vel"][i]) < 0.6:
					return true
			"length":
				if float(f["gate"][i]) > 0.0:
					return true
			"repeat":
				if int(f["rat"][i]) > 0:
					return true
			"chance":
				if int(f["cond"][i]) > 0:
					return true
	return false


func _check_knob(i: int, w: Dictionary) -> bool:
	var info: Dictionary = App.knob_info()[clampi(i, 0, 3)]
	var value := float(info.get("value", 0.0))
	if w.has("above") or w.has("below"):
		return value >= float(w.get("above", -1.0)) and value <= float(w.get("below", 2.0))
	return absf(value - float((_s["knob0"] as Dictionary).get(i, value))) >= 0.12


func _check_drum_steps(spec, at_least: int) -> bool:
	if not (spec is Dictionary):
		return true
	var rows: Array = App.cur_pattern()["drums"]
	for d in spec:
		var row: Array = rows[int(d)]
		for s in spec[d]:
			if int(row[int(s)]) < at_least:
				return false
	return true
