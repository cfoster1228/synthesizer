extends RefCounted
## Formulas for the module CODE: a few lines of text become steps for the sound engine,
## which goes through them once for every sample (see run_code() in native/src/wall.c).
##
##   fm = phase(hz(a) * 2)
##   out = sin(6.283 * (phase(hz(a)) + k1 * sin(6.283 * fm)))
##
## a, b, c      what is plugged in            k1, k2, k3   the knobs, 0 to 1
## t, beat      seconds since it was put up, beats of the music        pi, noise
## out, out2, out3   the outputs. Any other name is yours, and keeps its value until the
##              next sample: y = y + (a - y) * 0.1 makes a sound duller.
## + - * / % ^  < > <= >= and or not   x ? y : z
## sin cos tanh abs floor sqrt exp2   min max clamp(x, from, to)
## hz(pitch)    how often a note swings in a second        phase(f)   counts from 0 to 1, f times a second
## saw(f)       the same from -1 to 1

enum {
	NUMBER, IN, KNOB, LOAD, TIME, BEAT, NOISE,
	STORE, NEG, NOT, SIN, COS, TANH, ABS, FLOOR, SQRT, EXP2, HZ, PHASE,
	ADD, SUB, MUL, DIV, MOD, POW, MIN, MAX, LESS, MORE, AND, OR,
	PICK,
}
const ONE := {"sin": SIN, "cos": COS, "tanh": TANH, "abs": ABS, "floor": FLOOR, "sqrt": SQRT, "exp2": EXP2, "hz": HZ, "phase": PHASE}
const TWO := {"min": MIN, "max": MAX, "pow": POW, "mod": MOD}
const OUTS: PackedStringArray = ["out", "out2", "out3"]
const MOST_STEPS := 150
const MOST_NAMES := 13

static var _known: Dictionary = {}

var _text := ""
var _tokens: Array = []                  # [what ("n" a number, "w" a word, or the sign itself), value]
var _at := 0
var _code := PackedFloat32Array()
var _names: Dictionary = {}
var _phases := 0
var _depth := 0
var _error := ""


## {"code": pairs of step and number, "error": "" or what is wrong, in words}
static func compile(text: String) -> Dictionary:
	if _known.has(text):
		return _known[text]
	var f: RefCounted = new()
	var out: Dictionary = f._run(text)
	if _known.size() > 60:
		_known.clear()
	_known[text] = out
	return out


func _run(text: String) -> Dictionary:
	_text = text
	_split()
	for i in _tokens.size() - 1:             # every name that is given a value somewhere
		if _tokens[i][0] == "w" and _tokens[i + 1][0] == "=" and not OUTS.has(_tokens[i][1]):
			if not _names.has(_tokens[i][1]):
				_names[_tokens[i][1]] = 3 + _names.size()
	if _names.size() > MOST_NAMES:
		_fail("There is room for %d names of your own." % MOST_NAMES)
	for n: String in _names:
		if n in ["a", "b", "c", "k1", "k2", "k3", "t", "beat", "pi", "noise"] or ONE.has(n) or TWO.has(n):
			_fail("\"%s\" already means something." % n)
	var said := false
	while _error == "" and _at < _tokens.size():
		if _tokens[_at][0] == ";":
			_at += 1
			continue
		var to := 0
		if _at + 1 < _tokens.size() and _tokens[_at][0] == "w" and _tokens[_at + 1][0] == "=":
			var n: String = _tokens[_at][1]
			to = OUTS.find(n) if OUTS.has(n) else int(_names.get(n, 0))
			_at += 2
		_choice()
		_step(STORE, to)
		said = said or to < 3
		if _error == "" and _at < _tokens.size() and _tokens[_at][0] != ";":
			_fail("I did not expect \"%s\" here." % _tokens[_at][1])
	if _error == "" and not said:
		_fail("Nothing goes to out yet.")
	if _error == "" and _code.size() > MOST_STEPS * 2:
		_fail("That is too long.")
	return {"code": _code if _error == "" else PackedFloat32Array(), "error": _error}


func _fail(why: String) -> void:
	if _error == "":
		_error = why


func _step(op: int, x: float = 0.0) -> void:
	_code.append(op)
	_code.append(x)


func _split() -> void:
	var i := 0
	while i < _text.length():
		var c := _text[i]
		if c == "\n" or c == ";":
			_tokens.append([";", ";"])
			i += 1
		elif c in [" ", "\t", "\r"]:
			i += 1
		elif c == "#":                           # the rest of the line is a remark
			while i < _text.length() and _text[i] != "\n":
				i += 1
		elif c.is_valid_int() or (c == "." and i + 1 < _text.length() and _text[i + 1].is_valid_int()):
			var n := ""
			while i < _text.length() and (_text[i].is_valid_int() or _text[i] == "."):
				n += _text[i]
				i += 1
			if not n.is_valid_float():
				_fail("\"%s\" is not a number." % n)
			_tokens.append(["n", n])
		elif c.is_valid_ascii_identifier():
			var w := ""
			while i < _text.length() and (_text[i].is_valid_ascii_identifier() or _text[i].is_valid_int()):
				w += _text[i]
				i += 1
			w = w.to_lower()
			_tokens.append([{"and": "&", "or": "|", "not": "!"}.get(w, "w"), w])
		else:
			var two := _text.substr(i, 2)
			if two in ["<=", ">=", "&&", "||"]:
				_tokens.append([{"&&": "&", "||": "|"}.get(two, two[0]), two])
				i += 2
			elif c in ["+", "-", "*", "/", "%", "^", "(", ")", ",", "=", "<", ">", "?", ":", "!"]:
				_tokens.append([c, c])
				i += 1
			else:
				_fail("I cannot read \"%s\"." % c)
				i += 1


func _next() -> String:
	return _tokens[_at][0] if _at < _tokens.size() else ""


func _take(what: String) -> bool:
	if _next() == what:
		_at += 1
		return true
	return false


func _need(what: String) -> void:
	if not _take(what):
		_fail("There is a \"%s\" missing." % what)


func _choice() -> void:
	_depth += 1
	if _depth > 40:
		_fail("Too many brackets.")
	if _error != "":
		_depth -= 1
		return
	_or()
	if _take("?"):
		_choice()
		_need(":")
		_choice()
		_step(PICK)
	_depth -= 1


func _or() -> void:
	_and()
	while _take("|"):
		_and()
		_step(OR)


func _and() -> void:
	_compare()
	while _take("&"):
		_compare()
		_step(AND)


func _compare() -> void:
	_sum()
	if _next() == "<" or _next() == ">":
		var less := _next() == "<"
		_at += 1
		_sum()
		_step(LESS if less else MORE)


func _sum() -> void:
	_product()
	while _error == "" and _next() in ["+", "-"]:
		var plus := _next() == "+"
		_at += 1
		_product()
		_step(ADD if plus else SUB)


func _product() -> void:
	_sign()
	while _error == "" and _next() in ["*", "/", "%"]:
		var op := _next()
		_at += 1
		_sign()
		_step({"*": MUL, "/": DIV, "%": MOD}[op])


func _sign() -> void:
	if _take("-"):
		_sign()
		_step(NEG)
	elif _take("!"):
		_sign()
		_step(NOT)
	else:
		_atom()
		if _take("^"):
			_sign()
			_step(POW)


func _atom() -> void:
	if _error != "":
		return
	if _at >= _tokens.size():
		_fail("Something is missing at the end.")
		return
	var what: String = _tokens[_at][0]
	var word: String = _tokens[_at][1]
	_at += 1
	if what == "n":
		_step(NUMBER, word.to_float())
	elif what == "(":
		_choice()
		_need(")")
	elif what == "w":
		_word(word)
	else:
		_fail("I did not expect \"%s\" here." % ("the end of the line" if word == ";" else word))


func _word(w: String) -> void:
	if ONE.has(w) or w == "saw":
		_need("(")
		_choice()
		_need(")")
		if w in ["phase", "saw"]:
			_phases += 1
			if _phases > 4:
				_fail("There is room for four times phase() or saw().")
		_step(PHASE if w == "saw" else int(ONE[w]))
		if w == "saw":
			_step(NUMBER, 2.0)
			_step(MUL)
			_step(NUMBER, 1.0)
			_step(SUB)
	elif TWO.has(w):
		_need("(")
		_choice()
		_need(",")
		_choice()
		_need(")")
		_step(int(TWO[w]))
	elif w == "clamp":
		_need("(")
		_choice()
		_need(",")
		_choice()
		_step(MAX)
		_need(",")
		_choice()
		_step(MIN)
		_need(")")
	elif w in ["a", "b", "c"]:
		_step(IN, ["a", "b", "c"].find(w))
	elif w in ["k1", "k2", "k3"]:
		_step(KNOB, w.substr(1).to_int() - 1)
	elif w == "t":
		_step(TIME)
	elif w == "beat":
		_step(BEAT)
	elif w == "pi":
		_step(NUMBER, PI)
	elif w == "noise":
		if _take("("):
			_need(")")
		_step(NOISE)
	elif OUTS.has(w):
		_step(LOAD, OUTS.find(w))
	elif _names.has(w):
		_step(LOAD, int(_names[w]))
	else:
		_fail("I do not know \"%s\"." % w)
