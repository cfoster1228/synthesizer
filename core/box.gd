extends RefCounted
## A socket for home-made controllers: anything on the same Wi-Fi that can send
## a line of text can play Sprocket. An ESP32 with four potentiometers, a row
## of bananas, a doorbell. hardware/ has examples and the full list of words.
##
## It is off until someone switches it on in SET-UP. While it is on, Sprocket
## listens on one UDP port. The only thing that can be done through it is
## playing: no words for files, projects or settings exist.
##
## Words Sprocket understands (one line each, numbers from 0 to 1 unless noted):
##   hello <name>          say who you are; Sprocket then tells you what happens
##   knob <1-4> <value>    turn a knob on the screen
##   turn <1-4> <+/- n>    turn it by so many hundredths (for clicky encoders)
##   key <note> <loudness> press a key (60 is middle C), loudness 0 lets it go
##   step <1-11> <loudness> the same, counted along the scale from the home note
##   pad <1-8> <loudness>  hit a drum
##   fx <1-24> <1 or 0>    hold an FX pad, or let it go
##   play, stop, rec, mode <name>, page <number>, pattern <1-16>
##   wall <module.knob> <value>      turn a knob on the wall: wall filter.cutoff 0.5
##   plug <module.output> > <module.input>, unplug <module.input>
## What it says to everyone who said hello:
##   beat <0-15>, playing <0 or 1>, knob <1-4> <value> <name> = <text>

const Cfg = preload("res://core/config.gd")
const Theory = preload("res://core/music/theory.gd")

const PORT := 4711
const MAX_FRIENDS := 6
const MAX_LINES := 60           # per frame; more than that is noise

var app
var on := false
var problem := ""
var _udp: PacketPeerUDP
var _friends: Dictionary = {}   # "ip:port" -> [ip, port, name, last heard]
var _told: Dictionary = {}
var _step := -2
var _look := 0


func _init(p_app) -> void:
	app = p_app


func start() -> void:
	if bool(app.settings.get("box", false)) and not app.headless:
		set_on(true)


func set_on(want: bool) -> void:
	app.settings["box"] = want
	problem = ""
	if want == on:
		return
	if want:
		_udp = PacketPeerUDP.new()
		var err := _udp.bind(PORT)
		if err != OK:
			problem = "Port %d is taken on this device." % PORT
			_udp = null
			app.settings["box"] = false
			return
	else:
		_udp.close()
		_udp = null
		_friends.clear()
	on = want


## Where a controller should send its words: the address in the home network.
func address() -> String:
	for ip in IP.get_local_addresses():
		if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and int(ip.split(".")[1]) in range(16, 32)):
			return ip
	return ""


func friends() -> PackedStringArray:
	var out: PackedStringArray = []
	for f in _friends.values():
		out.append(f[2])
	return out


func poll() -> void:
	if _udp == null:
		return
	var left := MAX_LINES
	while left > 0 and _udp.get_available_packet_count() > 0:
		var bytes := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var port := _udp.get_packet_port()
		if bytes.size() > 400:
			continue
		for line in bytes.get_string_from_utf8().split("\n", false):
			left -= 1
			if left <= 0:
				break
			hear(line.strip_edges(), ip, port)
	if not _friends.is_empty():
		_tell_news()


## One line of text from a controller.
func hear(line: String, ip: String = "", port: int = 0) -> void:
	var w := line.split(" ", false)
	if w.is_empty():
		return
	var a := w[1].to_float() if w.size() > 1 and w[1].is_valid_float() else 0.0
	var b := w[2].to_float() if w.size() > 2 and w[2].is_valid_float() else 0.0
	var who := "%s:%d" % [ip, port]
	if _friends.has(who):
		_friends[who][3] = Time.get_ticks_msec()
	match w[0].to_lower():
		"hello":
			if _friends.size() < MAX_FRIENDS and not _friends.has(who) and ip != "":
				var name := line.substr(6).strip_edges().left(24)
				_friends[who] = [ip, port, name if name != "" else "Controller", Time.get_ticks_msec()]
				app.toast.emit("%s is plugged in." % _friends[who][2])
			_told.clear()
		"knob":
			if int(a) in range(1, 5):
				app.set_knob(int(a) - 1, clampf(b, 0.0, 1.0))
		"turn":
			if int(a) in range(1, 5):
				var info: Dictionary = app.knob_info()[int(a) - 1]
				var by := 1.0 / (int(info["steps"]) - 1) if int(info.get("steps", 0)) > 1 else 0.01
				if not info.get("off", false):
					app.set_knob(int(a) - 1, float(info["value"]) + clampf(b, -50.0, 50.0) * by)
		"key", "step":
			var note := int(a)
			if w[0].to_lower() == "step":
				note = Theory.degree_note(clampi(int(a) - 1, 0, 20), int(app.song["key"]), String(app.song["scale"]), int(app.song["octave"]))
			var source := "box%s%s%d" % [who, w[0], int(a)]
			if b > 0.0:
				app.press(source, clampi(note, 0, 127), clampf(b, 0.05, 1.0))
			else:
				app.release(source)
		"pad":
			if int(a) in range(1, 9) and (b > 0.0 or w.size() < 3):
				app.select_drum(int(a) - 1)
				app.hit_drum(int(a) - 1, clampf(b, 0.05, 1.0) if w.size() > 2 else 0.9)
		"fx":
			var i := clampi(int(a) - 1, 0, 23)
			var source := "boxfx%s%d" % [who, i]
			if b > 0.0:
				var bank: int = app.fx_bank
				app.fx_bank = i / 12
				app.fx_pad(source, i % 12)
				app.fx_bank = bank
			else:
				app.fx_release(source)
		"play":
			if not app.engine.playing:
				app.toggle_play()
		"stop":
			app.stop()
		"rec":
			app.toggle_record()
		"mode":
			if w.size() > 1:
				app.set_mode(w[1].to_lower())
		"page":
			app.set_page(int(a) - 1)
		"pattern":
			app.set_pattern(int(a) - 1)
		"wall":
			if w.size() > 2 and w[2].is_valid_float():
				app.wall.turn(w[1], clampf(b, 0.0, 1.0))
		"plug":
			app.wall.plug_line(line.substr(5))
		"unplug":
			if w.size() > 1 and w[1].contains("."):
				app.wall.unplug(w[1].get_slice(".", 0), w[1].get_slice(".", 1))


func _say(line: String) -> void:
	for f in _friends.values():
		_udp.set_dest_address(f[0], int(f[1]))
		_udp.put_packet((line + "\n").to_utf8_buffer())


## Tell the controllers what changed, a few times a second at most.
func _tell_news() -> void:
	var step: int = app.engine.cur_step
	if step != _step:
		_step = step
		_say("beat %d" % step if step >= 0 else "playing 0")
	var now := Time.get_ticks_msec()
	if now < _look:
		return
	_look = now + 100
	for who in _friends.keys():
		if now - int(_friends[who][3]) > 600000:
			_friends.erase(who)
	var infos: Array = app.knob_info()
	for i in 4:
		var line := "knob %d %.3f %s = %s" % [i + 1, float(infos[i]["value"]), infos[i]["label"], infos[i]["text"]]
		if _told.get(i, "") != line:
			_told[i] = line
			_say(line)
