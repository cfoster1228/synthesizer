extends RefCounted
## Small drawing helpers shared by the interface.


const Shapes = preload("res://core/shapes.gd")

static var _boxes: Dictionary = {}
## Words that had to be cut short somewhere, so that the tests can complain.
static var trimmed: Dictionary = {}


static func box(ci: CanvasItem, rect: Rect2, color: Color, radius: float = 8.0, border: float = 0.0, border_color: Color = Color.TRANSPARENT) -> void:
	if border <= 0.0:
		Shapes.box(ci, rect, radius, color)
		return
	if color.a >= 1.0:                          # a box in a box
		Shapes.box(ci, rect, radius, border_color)
		Shapes.box(ci, rect.grow(-border), radius - border, color)
		return
	# only an outline: rare enough to leave to Godot
	var key := "%s|%.1f|%.1f|%s" % [color.to_html(), radius, border, border_color.to_html()]
	var sb: StyleBoxFlat = _boxes.get(key)
	if sb == null:
		sb = StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(int(radius))
		sb.anti_aliasing = true
		if border > 0.0:
			sb.set_border_width_all(int(border))
			sb.border_color = border_color
		if _boxes.size() > 400:
			_boxes.clear()
		_boxes[key] = sb
	ci.draw_style_box(sb, rect)


static func disc(ci: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	Shapes.disc(ci, center, radius, color)


## Sprocket's sign, as on its icon (android/icons/draw_icons.py): a toothed wheel, and in it
## two sockets with a cable between them. Only the teeth turn, or it would stand on its head.
static func logo(ci: CanvasItem, at: Vector2, r: float, turn: float, wheel: Color, hole: Color, cable: Color, socket: Color) -> void:
	for i in 8:
		var way := Vector2.from_angle(TAU * (i + 0.5) / 8.0 + turn)
		ci.draw_line(at + way * r * 0.66, at + way * r, wheel, r * 0.36, true)
	disc(ci, at, r * 0.81, wheel)
	disc(ci, at, r * 0.56, hole)
	var a := at + Vector2(-0.25, -0.13) * r
	var b := at + Vector2(0.25, -0.13) * r
	var hang := PackedVector2Array()
	for i in 13:
		hang.append(a.bezier_interpolate(at + Vector2(-0.225, 0.44) * r, at + Vector2(0.225, 0.44) * r, b, i / 12.0))
	ci.draw_polyline(hang, cable, r * 0.13, true)
	disc(ci, a, r * 0.125, socket)
	disc(ci, b, r * 0.125, socket)


static func label(ci: CanvasItem, pos: Vector2, s: String, size: int, color: Color, align: int = 0, width: float = -1.0) -> void:
	var font := ThemeDB.fallback_font
	var p := pos
	if align != 0 and width < 0.0:
		var tw := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		p.x -= tw * (0.5 if align == 1 else 1.0)
		ci.draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
	else:
		ci.draw_string(font, p, s, align as HorizontalAlignment, width, size, color)


## Like label(), but shrinks the words (and then cuts them) to fit `width`.
static func fit(ci: CanvasItem, pos: Vector2, s: String, size: int, color: Color, width: float, align: int = 1) -> void:
	var font := ThemeDB.fallback_font
	var fs := size
	var tw := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	while tw > width and fs > 9:
		fs -= 1
		tw = font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var t := s
	while tw > width and t.length() > 2:
		t = t.left(-1)
		tw = font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if t.length() < s.length():
		trimmed[s] = t
	ci.draw_string(font, Vector2(pos.x - tw * 0.5 if align == 1 else pos.x, pos.y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
