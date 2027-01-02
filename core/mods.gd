extends RefCounted
## Finds screens, themes and lessons: the built-in ones that ship with the
## project, and anything dropped into the user's mods folder. (Sounds, kits
## and styles are looked after by core/library.gd.)
##
## The mods folder lives next to the saved projects (the MODS panel has a
## button that opens it):
##     mods/screens/*.gd     custom screens
##     mods/themes/*.json    color themes
##     mods/lessons/*.json   your own lessons
##     mods/sounds/*.json    sounds you kept
##     mods/kits/*.json      drum kits you kept
##     mods/styles/*.json    whole pieces written as text
##     mods/walls/*.json     walls you kept

const ScreenMod = preload("res://core/screen_mod.gd")
const Files = preload("res://core/files.gd")

const BUILTIN_SCREENS: PackedStringArray = [
	"synth_sawmill", "synth_glass", "synth_string", "synth_pipes", "synth_sampler",
	"synth_draw", "synth_storm", "synth_acid", "synth_swarm", "synth_choir", "synth_chopper", "synth_duo", "synth_buzz",
	"drum", "fam", "seq", "song", "tape", "fx", "mix", "map",
	"vis_scope", "vis_fireflies", "vis_lighthouse", "vis_garden", "vis_warehouse", "vis_robot",
]
const BUILTIN_THEMES: PackedStringArray = ["dusk", "daylight", "terminal"]
const BUILTIN_LESSONS: PackedStringArray = [
	"01_hello", "02_high_low", "03_twelve_notes", "04_steps", "05_major_scale",
	"06_keys_and_lock", "07_beat", "08_first_groove", "09_intervals", "10_chords",
	"11_progressions", "12_minor", "13_melody", "14_step_melody", "26_slide_rule", "15_tape",
	"16_layers", "17_finish", "28_tape_tricks", "18_shape_sound", "19_envelope", "27_moves", "29_plugs", "20_fam",
	"21_kick", "22_never_same", "23_cables", "24_fx", "25_mods",
]
## The second course: reading, writing and understanding music.
const THEORY_LESSONS: PackedStringArray = [
	"theory_01_long_short", "theory_02_splitting", "theory_03_rests", "theory_04_dots_ties",
	"theory_05_off_beat", "theory_06_threes", "theory_07_five_lines", "theory_08_landmarks",
	"theory_09_low_half", "theory_10_signatures", "theory_11_tune", "theory_12_hidden",
	"theory_13_rough", "theory_14_why_twelve", "theory_15_window", "theory_16_modes",
	"theory_17_family", "theory_18_endings", "theory_19_inversions", "theory_20_sevenths",
	"theory_21_borrowed", "theory_22_landing", "theory_23_shape", "theory_24_motif",
	"theory_25_question", "theory_26_your_tune", "theory_27_bass",
]
## The third course: words for what you hear.
const SOUND_LESSONS: PackedStringArray = [
	"sound_01_layers", "sound_02_clocks", "sound_03_two_step", "sound_04_loose", "sound_05_roots",
	"sound_06_color", "sound_07_bright", "sound_08_near_far", "sound_09_punch", "sound_10_bass",
	"sound_11_width", "sound_12_changes", "sound_13_notes",
]
## The fourth course: how a style's songs are put together.
const GENRE_LESSONS: PackedStringArray = [
	"genre_01_map", "genre_02_stack", "genre_03_lengths", "genre_04_doorways", "genre_05_fifteen",
	"genre_06_family", "genre_07_jungle", "genre_08_atmospheric", "genre_09_breakcore", "genre_10_dubstep",
	"genre_11_wave", "genre_12_phonk", "genre_13_which", "genre_14_borrow", "genre_15_build",
]
## The fifth course: from jungle to trance, by hand.
const ROAD_LESSONS: PackedStringArray = [
	"road_01_two_feet", "road_02_rave", "road_03_happy", "road_04_kick",
	"road_05_engine", "road_06_saws", "road_07_pump", "road_08_climb",
	"road_09_storm", "road_10_psy", "road_11_house", "road_12_acid",
	"road_13_filter", "road_14_two_step", "road_15_techno", "road_16_acid_techno",
	"road_17_dub", "road_18_electro", "road_19_big_room", "road_20_future",
	"road_21_which", "road_22_seven_moves", "road_23_yours",
]
## The sixth course: modules and cables.
const WALL_LESSONS: PackedStringArray = [
	"wall_01_first_cable", "wall_02_door", "wall_03_hills", "wall_04_taking_away", "wall_05_tides",
	"wall_06_by_itself", "wall_07_luck", "wall_08_circles_of_hits", "wall_09_drums",
	"wall_10_bells", "wall_11_round", "wall_12_through", "wall_13_yours",
]
const USER_DIR := "user://mods"

const STARTER := """extends "res://core/screen_mod.gd"
# My first screen. Change something, then press "Save and run".
# Nothing can break: if there is a mistake, the old screen stays.

var dots: Array = []


func title() -> String:
	return "My First Screen"


func note_on(note: int, vel: float) -> void:
	# every note adds a dot; higher notes appear further right
	var x := remap(note, 36, 96, 20.0, w - 20.0)
	dots.append({"x": x, "y": h - 30.0, "size": 6.0 + vel * 14.0})


func update(dt: float) -> void:
	for d in dots:
		d["y"] -= 60.0 * dt      # float upward
		d["size"] *= 0.99        # and slowly shrink
	dots = dots.filter(func(d): return d["y"] > -20.0)


func draw(c: CanvasItem) -> void:
	text(c, Vector2(w / 2, 30), "play something", 16, col("dim"), 1)
	for d in dots:
		dot(c, Vector2(d["x"], d["y"]), d["size"], col("c"))
"""

## Ready-made beginnings for the editor on the phone.
const STARTER_THEME := """{
  "name": "My colors",
  "colors": {
    "body": "#2b2233",
    "panel": "#3a2c42",
    "panel_lo": "#1e1626",
    "button": "#4d3a58",
    "screen_bg": "#120c18",
    "screen_a": "#ff7ab8",
    "screen_b": "#7ce0c3",
    "screen_c": "#ffd166",
    "screen_d": "#8ab4ff"
  }
}
"""

var app: Node
## id -> {id, title, kind, path, script, user, error}
var screens: Dictionary = {}
## id -> {name, colors}
var themes: Dictionary = {}
## Problems found while loading mods, to show in the MODS panel.
var errors: PackedStringArray = []


func _init(p_app: Node) -> void:
	app = p_app


func user_path() -> String:
	return ProjectSettings.globalize_path(USER_DIR)


func scan() -> void:
	screens.clear()
	themes.clear()
	errors.clear()
	_seed_user_folder()
	for id in BUILTIN_SCREENS:
		_add_screen("res://mods/screens/%s.gd" % id, false)
	for file in Files.list_files(USER_DIR + "/screens", ".gd"):
		_add_screen(USER_DIR + "/screens/" + file, true)
	for id in BUILTIN_THEMES:
		_add_theme("res://mods/themes/%s.json" % id)
	for file in Files.list_files(USER_DIR + "/themes", ".json"):
		_add_theme(USER_DIR + "/themes/" + file)


func _seed_user_folder() -> void:
	var marker := USER_DIR + "/README.txt"
	if FileAccess.file_exists(marker):
		return
	var f := FileAccess.open(marker, FileAccess.WRITE)
	if f != null:
		f.store_string("Sprocket mods\n\nscreens/  your own screens (.gd files)\nthemes/   color themes (.json files)\nlessons/  your own lessons (.json files)\nsounds/   sounds you kept (.json files)\nkits/     drum kits you kept (.json files)\nstyles/   whole pieces written as text (.json files)\nwalls/    walls you kept (.json files)\n\nSee docs/MODDING.md in the project for how to write them.\n")
		f.close()
	f = FileAccess.open(USER_DIR + "/screens/my_first_screen.gd", FileAccess.WRITE)
	if f != null:
		f.store_string(STARTER)
		f.close()


func _add_screen(path: String, user: bool) -> void:
	var id := path.get_file().get_basename()
	if not ResourceLoader.exists(path) and not FileAccess.file_exists(path):
		return
	var script = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE if user else ResourceLoader.CACHE_MODE_REUSE)
	if script == null or not (script is GDScript) or not (script as GDScript).can_instantiate():
		errors.append("%s has a mistake in it. Godot's Output panel shows the line." % path.get_file())
		return
	var inst = (script as GDScript).new()
	if not (inst is ScreenMod):
		errors.append("%s must start with: extends \"res://core/screen_mod.gd\"" % path.get_file())
		return
	var entry := {
		"id": id, "title": String(inst.title()), "kind": String(inst.kind()),
		"path": path, "script": script, "user": user,
	}
	screens[id] = entry


func _add_theme(path: String) -> void:
	var data = Files.read_json(path)
	if data is Dictionary and data.has("colors"):
		var id := path.get_file().get_basename()
		data["id"] = id
		if not data.has("name"):
			data["name"] = id.capitalize()
		themes[id] = data
	elif FileAccess.file_exists(path):
		errors.append("%s is not a valid theme file." % path.get_file())


## A fresh copy of a screen, ready to draw. Returns null if it is unknown.
func make(id: String) -> ScreenMod:
	if not screens.has(id):
		return null
	var inst: ScreenMod = (screens[id]["script"] as GDScript).new()
	inst.app = app
	return inst


## The screen to use for a built-in job such as "tape" or "synth:glass".
## A user mod of that kind wins over the built-in one.
func screen_for(kind: String) -> String:
	var found := ""
	for id in screens:
		var e: Dictionary = screens[id]
		if e["kind"] == kind and (found == "" or e["user"]):
			found = id
	return found


## Ids of all "visual" screens, built-in first.
func visuals() -> PackedStringArray:
	var out: PackedStringArray = []
	for id in screens:
		if screens[id]["kind"] == "visual" and not screens[id]["user"]:
			out.append(id)
	for id in screens:
		if screens[id]["kind"] == "visual" and screens[id]["user"]:
			out.append(id)
	return out


## Paths of all lesson files in teaching order, user lessons last.
func lesson_paths() -> PackedStringArray:
	var out: PackedStringArray = []
	for id in BUILTIN_LESSONS:
		out.append("res://lessons/%s.json" % id)
	for id in THEORY_LESSONS + SOUND_LESSONS + GENRE_LESSONS + ROAD_LESSONS + WALL_LESSONS:
		out.append("res://lessons/%s.json" % id)
	for file in Files.list_files(USER_DIR + "/lessons", ".json"):
		out.append(USER_DIR + "/lessons/" + file)
	return out


# ---------------------------------------------------- editing on the device

## Every file of the user's own, as [folder, name].
func user_files() -> Array:
	var out: Array = []
	for kind: Array in [["screens", ".gd"], ["themes", ".json"], ["lessons", ".json"], ["styles", ".json"], ["sounds", ".json"], ["kits", ".json"], ["walls", ".json"]]:
		for file in Files.list_files("%s/%s" % [USER_DIR, kind[0]], kind[1]):
			out.append([kind[0], file])
	return out


## Which folder a file belongs in, going by what is inside. "" if it is none of ours.
static func folder_for(text: String) -> String:
	if text.strip_edges().begins_with("extends"):
		return "screens"
	var data = JSON.parse_string(text)
	if not (data is Dictionary):
		return ""
	if data.get("steps") is Array:
		return "lessons"
	if data.get("patterns") is Array:
		return "styles"
	if data.get("kit") is Array:
		return "kits"
	if data.get("rows") is Array and data.get("cables") is Array:
		return "walls"
	if data.has("engine"):
		return "sounds"
	return "themes" if data.get("colors") is Dictionary else ""


## Check a screen's script before it replaces the running one. Returns "" if
## it is fine, or a sentence about what is wrong.
static func check_script(source: String) -> String:
	if not source.strip_edges().begins_with("extends"):
		return "The first line must be: extends \"res://core/screen_mod.gd\""
	var test := GDScript.new()
	test.source_code = source
	if test.reload() != OK or not test.can_instantiate():
		return "There is a mistake in it, so it was not switched on. Check the last thing you changed: a missing bracket, quote or tab is the usual one."
	return ""
