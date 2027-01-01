extends RefCounted
## Everything ready-made: sounds, drum kits and styles, both those that come
## with Sprocket and those in the mods folder.

const Files = preload("res://core/files.gd")
const Song = preload("res://core/song.gd")
const Sounds = preload("res://core/sounds.gd")
const Styles = preload("res://core/styles.gd")
const Cfg = preload("res://core/config.gd")

const MINE := "Mine"
## The styles that come with Sprocket, in styles/.
const STYLES: PackedStringArray = [
	"jungle", "hardcore_rave", "happy_hardcore", "gabber", "hardstyle",
	"trance", "storm", "uplifting", "psytrance", "hard_trance",
	"house", "acid_house", "french_house", "garage",
	"techno", "acid_techno", "dub_techno", "hard_techno", "electro",
	"big_room", "progressive", "future_bass", "eurodance",
	"pocket_pop",
]

var app
## [{name, group, about, octave, sound}] in the order they are shown.
var sounds: Array = []
var kits: Array = []
var styles: Array = []
## Problems with files of the user's own, for the MODS panel.
var errors: PackedStringArray = []


func _init(p_app) -> void:
	app = p_app
	scan()


func scan() -> void:
	errors.clear()
	sounds = []
	for row in Sounds.LIST:
		sounds.append({"name": row[0], "group": row[1], "about": row[10], "octave": row[8], "row": row})
	for file in Files.list_files("user://mods/sounds", ".json"):
		var data = Files.read_json("user://mods/sounds/" + file)
		if data is Dictionary and data.has("engine"):
			sounds.append({
				"name": String(data.get("name", file.get_basename())), "group": MINE, "about": String(data.get("about", "")),
				"octave": clampi(int(data.get("octave", 4)), 1, 7), "sound": data, "file": file})
	kits = []
	for row in Sounds.KITS:
		kits.append({"name": row[0], "about": row[1], "kit": row[2]})
	for file in Files.list_files("user://mods/kits", ".json"):
		var data = Files.read_json("user://mods/kits/" + file)
		if data is Dictionary and data.get("kit") is Array and (data["kit"] as Array).size() == Cfg.DRUMS:
			kits.append({"name": String(data.get("name", file.get_basename())), "about": "Mine", "kit": data["kit"], "file": file})
	styles = []
	var paths: PackedStringArray = []
	for id in STYLES:
		paths.append("res://styles/%s.json" % id)
	for file in Files.list_files("user://mods/styles", ".json"):
		paths.append("user://mods/styles/" + file)
	for path in paths:
		var data = Files.read_json(path)
		if data is Dictionary and data.get("patterns") is Array:
			data["id"] = path.get_file().get_basename()
			data["mine"] = path.begins_with("user")
			if data["mine"] and find_style(data["id"]).size() > 0:
				data["id"] = "my_" + data["id"]             # not in place of one that ships with Sprocket
			styles.append(data)
		elif path.begins_with("user"):
			errors.append("%s is not a valid style file." % path.get_file())
	styles.sort_custom(func(a, b): return float(a.get("order", 999)) < float(b.get("order", 999)))
	for s: Dictionary in styles:
		if s["mine"]:
			var wrong: PackedStringArray = []
			Styles.to_song(s, self, wrong)
			for w in wrong.slice(0, 3):
				errors.append("%s: %s." % [s["id"], w])


func groups() -> PackedStringArray:
	var out := Sounds.GROUPS.duplicate()
	for s in sounds:
		if s["group"] == MINE:
			out.append(MINE)
			break
	return out


func in_group(group: String) -> Array:
	return sounds.filter(func(s): return s["group"] == group)


## Where a sound is listed; the first group if it is a sound of one's own making.
func group_of(name: String) -> String:
	var found := find_sound(name)
	return String(found["group"]) if not found.is_empty() else groups()[0]


func find_sound(name: String) -> Dictionary:
	for s in sounds:
		if s["name"] == name:
			return s
	return {}


## The entry of the list as a sound for a project.
static func as_sound(entry: Dictionary) -> Dictionary:
	if entry.has("row"):
		var s := Sounds.make(entry["row"])
		if s["engine"] == "draw":
			s["wave"] = drawing(String(s["name"]))
		if s["name"] == "Broken Break":
			s["break"] = 1
		return s
	return (entry["sound"] as Dictionary).duplicate(true)


## Load a sound by name into the chosen slot. `move_keys` also brings the keys
## to the octave it is made for.
func use_sound(name: String, move_keys: bool = true) -> bool:
	var entry := find_sound(name)
	if entry.is_empty():
		return false
	app.load_sound(as_sound(entry))
	if move_keys and int(app.song["octave"]) != int(entry["octave"]):
		app.set_octave(int(entry["octave"]))
	return true


## Keep the chosen sound as a file in the mods folder.
func save_sound(name: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://mods/sounds")
	var s: Dictionary = app.slot().duplicate(true)
	s["name"] = name
	s["octave"] = int(app.song["octave"])
	app.slot()["name"] = name
	Files.write_json("user://mods/sounds/%s.json" % Files.safe_name(name), s)
	scan()
	app.changed.emit("slot")
	app.toast.emit("\"%s\" is in the list under %s." % [name, MINE])


func save_kit(name: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://mods/kits")
	app.song["kit_name"] = name
	Files.write_json("user://mods/kits/%s.json" % Files.safe_name(name), {"name": name, "kit": app.song["kit"]})
	scan()
	app.changed.emit("kit")
	app.toast.emit("The kit \"%s\" is in the list." % name)


## Write the current project down as a style: a text file that can be read,
## changed and passed on. Recordings and the tape are not in it.
func save_style(name: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://mods/styles")
	var path := "user://mods/styles/%s.json" % Files.safe_name(name).replace(" ", "_")
	Files.write_text(path, Styles.text_of(Styles.from_song(app.song, self, name)) + "\n")
	scan()
	return path


func use_kit(name: String) -> bool:
	for k in kits:
		if k["name"] == name:
			app.set_kit(k["kit"], name)
			return true
	return false


func find_style(id: String) -> Dictionary:
	for s in styles:
		if s["id"] == id:
			return s
	return {}


## Put a style into the current project: tempo, key, kit, sounds, patterns,
## the mixer and the song. What was there is replaced.
func apply_style(style: Dictionary) -> void:
	var was: Dictionary = app.song
	var fresh := Styles.to_song(style, self)
	for keep in ["name", "lesson", "metronome", "count_in"]:
		if was.has(keep):
			fresh[keep] = was[keep]
	app.engine.stop_transport()
	app.release_all()
	app.song = fresh
	app.samples = {}
	app._samples_dirty = true
	app._forget_patterns()
	app.page = 0
	app.sel_step = -1
	app.sel_drum = 0
	app.apply_song()
	app.engine.rewind()
	app.changed.emit("steps")
	app.changed.emit("pattern")
	app.changed.emit("chain")
	app.changed.emit("scale")
	app.changed.emit("slot")
	app.changed.emit("knobs")
	app.changed.emit("tape")


# ------------------------------------------------- things worked out on the spot

## Drum breaks for the Chopper, played by Sprocket's own drums: hits as
## [step, kind, loudness]. Two bars each; the second number is the tempo.
const BREAKS := [
	[165.0, 32, [
		[0, 13, 1.0], [3, 13, 0.7], [10, 13, 0.95], [16, 13, 1.0], [22, 13, 0.8], [25, 13, 0.7],
		[4, 17, 1.0], [12, 17, 0.95], [20, 17, 1.0], [28, 17, 1.0],
		[6, 17, 0.22], [9, 17, 0.28], [15, 17, 0.35], [19, 17, 0.22], [23, 17, 0.3], [30, 17, 0.4], [31, 17, 0.5],
		[0, 24, 0.5], [2, 24, 0.35], [4, 24, 0.5], [6, 24, 0.35], [8, 24, 0.5], [10, 24, 0.35], [12, 24, 0.5], [14, 3, 0.4],
		[16, 24, 0.5], [18, 24, 0.35], [20, 24, 0.5], [22, 24, 0.35], [24, 24, 0.5], [26, 24, 0.35], [28, 24, 0.5],
	]],
	[172.0, 32, [
		[0, 10, 1.0], [7, 10, 0.8], [10, 10, 0.9], [16, 10, 1.0], [21, 10, 0.75], [26, 10, 0.9],
		[4, 18, 1.0], [12, 18, 1.0], [20, 18, 1.0], [28, 18, 1.0],
		[14, 17, 0.35], [17, 17, 0.3], [23, 17, 0.35], [30, 17, 0.45],
		[0, 21, 0.4], [2, 21, 0.3], [4, 21, 0.4], [6, 21, 0.3], [8, 21, 0.4], [10, 22, 0.35], [12, 21, 0.4], [14, 21, 0.3],
		[16, 21, 0.4], [18, 21, 0.3], [20, 21, 0.4], [22, 21, 0.3], [24, 21, 0.4], [26, 22, 0.35], [28, 21, 0.4], [30, 21, 0.3],
	]],
]


## A break in the engine's words (PUT_SLOT_BEAT in native/src/sprocket.h).
static func break_beat(i: int) -> PackedFloat32Array:
	var b: Array = BREAKS[clampi(i, 0, BREAKS.size() - 1)]
	var sps := Cfg.SR * 15.0 / float(b[0])
	var out := PackedFloat32Array([sps * int(b[1])])
	for h in b[2]:
		# no drummer is a clock: the quiet hits come a hair late
		var late := 0.0 if float(h[2]) > 0.6 else 0.06 + 0.05 * float(int(h[0]) % 3)
		out.append_array(PackedFloat32Array([int(h[1]), 0.5, 0.45, 0.5, float(h[2]), (int(h[0]) + late) * sps]))
	return out


## Waves drawn beforehand for the Draw engine, by the name of the sound.
static func drawing(name: String) -> Array:
	var out: Array = []
	if Sounds.OVERTONES.has(name):
		return _from_overtones(Sounds.OVERTONES[name])
	for i in 64:
		var x := i / 64.0
		var y := 0.0
		match name:
			"Filter Bass":                       # a saw with a dent
				y = 1.0 - 2.0 * x if x < 0.45 or x > 0.6 else 0.35
			"Dark Drone":                        # two humps that do not match
				y = sin(TAU * x) * 0.6 + sin(TAU * 3.0 * x + 0.8) * 0.3 + sin(TAU * 7.0 * x) * 0.18
			"Fairground":                        # an organ with odd pipes
				y = sin(TAU * x) * 0.5 + sin(TAU * 2.0 * x) * 0.3 + sin(TAU * 4.0 * x) * 0.25 + sin(TAU * 5.0 * x) * 0.1
			"Wind", "Surf", "Thunder", "Steam Train", "Helicopter":      # a flat line: nothing but the noise is left
				y = 0.0
			"Machine Room":                      # a staircase with a step missing
				y = floorf(x * 6.0) / 2.5 - 1.0 if i < 40 else 0.4 - floorf((x - 0.62) * 12.0) * 0.35
			_:                                   # a gentle hill
				y = sin(PI * x) * 2.0 - 1.0
		out.append(snappedf(clampf(y, -1.0, 1.0), 0.01))
	return out


## A wave with these overtones, each in decibels below the strongest. Where each
## one starts makes no difference to the ear; here they are spread out, which
## keeps the wave from having one tall peak.
static func _from_overtones(levels: Array) -> Array:
	var y := PackedFloat64Array()
	var peak := 0.0001
	for i in 64:
		var sum := 0.0
		for h in range(1, levels.size() + 1):
			var flat := sin(PI * h / 64.0) / (PI * h / 64.0)      # straight lines between the points swallow a little
			sum += pow(10.0, float(levels[h - 1]) / 20.0) / (flat * flat) * sin(TAU * h * i / 64.0 + PI * h * h / levels.size())
		y.append(sum)
		peak = maxf(peak, absf(sum))
	var out: Array = []
	for v in y:
		out.append(snappedf(v / peak, 0.001))
	return out
