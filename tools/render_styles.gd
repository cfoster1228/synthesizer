extends SceneTree
## Checks every style and plays it into WAV files for tools/hear_styles.py:
##   godot --headless -s tools/render_styles.gd -- <folder> [ids...]
## For each style: the whole song, and its loudest section part by part.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var app = root.get_node("App")
	await process_frame
	var Styles = load("res://core/styles.gd")
	var Chain = load("res://core/chain.gd")
	var Patterns = load("res://core/patterns.gd")
	var Theory = load("res://core/music/theory.gd")
	var Files = load("res://core/files.gd")
	var bad := 0
	for style in app.library.styles:
		if args.size() > 1 and not args.has(style["id"]):
			continue
		var errors := PackedStringArray()
		var song: Dictionary = Styles.to_song(style, app.library, errors)
		# lines that do not fit their pattern, and notes from outside the scale
		for p in style["patterns"]:
			var steps := int(p.get("bars", 1)) * 16
			for name in p.get("drums", {}):
				var n: int = Styles._text(p["drums"][name]).replace(" ", "").replace("|", "").length()
				if steps % n != 0 and n != steps:
					errors.append("%s: the %s line has %d signs, the pattern %d steps" % [p["name"], name, n, steps])
			for lane in ["A", "B", "C", "D"]:
				if not p.has(lane):
					continue
				var n := 0
				for w in Styles._text(p[lane]).split(" ", false):
					n += w.substr(w.find(":") + 1).to_int() if w.contains(":") else 1
				if n == 0 or steps % n != 0:
					errors.append("%s: track %s has %d steps, the pattern %d" % [p["name"], lane, n, steps])
				if not style["tracks"].has(lane):
					errors.append("%s: track %s has notes but no sound" % [p["name"], lane])
				elif String(style["tracks"][lane]["sound"]) != "Break Chopper":
					for w in Styles._text(p[lane]).split(" ", false):
						for part in w.split(":")[0].split("+"):
							var m: int = Styles.note(part.trim_suffix("!").trim_suffix("~").trim_suffix("?").trim_suffix("!").trim_suffix("o"))
							if m >= 0 and not Theory.in_scale(m, int(song["key"]), String(song["scale"])) and not String(style.get("also", "")).split(" ").has(part.left(2 if part.length() > 1 and part[1] in ["#", "b"] else 1)):
								errors.append("%s: %s in track %s is not in %s %s" % [p["name"], part, lane, style["key"], style["scale"]])
		for e in errors:
			print("   %s: %s" % [style["id"], e])
		bad += errors.size()
		app.library.apply_style(style)
		app.engine.song_on = true
		var sps: float = app.engine.samples_per_step()
		var chain: Array = app.song["chain"]
		var total: int = Chain.total(chain)
		var blocks := int(total * 16 * sps / 128)
		app.engine.export_begin(0, false)
		var pcm: PackedByteArray = app.engine.export_pcm(blocks)
		pcm.append_array(app.engine.export_pcm(1000))
		app.engine.export_end()
		Files.write_pcm16_stereo("%s/%s.wav" % [out, style["id"]], pcm)
		# the section with the most parts, longest first
		var best := 0
		var most := -1.0
		for i in chain.size():
			var pat: Dictionary = app.song["patterns"][int(chain[i]["pat"])]
			var n := 0.0 if Patterns.drums_empty(pat) or chain[i]["off"].has("drums") else 1.0
			for lane in 4:
				if not Patterns.lane_empty(pat, lane) and not chain[i]["off"].has(["a", "b", "c", "d"][lane]):
					n += 1.0
			n += int(chain[i]["bars"]) * 0.01
			if n > most:
				most = n
				best = i
		var from := int(Chain.start_of(chain, best) * 16 * sps)
		for part in 5:
			app.engine.song_on = true
			app.engine.export_begin(from, false, 1 << part)
			pcm = app.engine.export_pcm(int(8 * 16 * sps / 128))
			app.engine.export_end()
			Files.write_pcm16_stereo("%s/%s-%s.wav" % [out, style["id"], ["drums", "a", "b", "c", "d"][part]], pcm)
		app.engine.song_on = false
		print("%-16s %3d bars, %3d s, main section %s" % [style["id"], total, int(total * 16 * sps / 44100), chain[best]["name"]])
	print("%d problems" % bad)
	quit()
