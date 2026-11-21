extends RefCounted
## Small drawing helpers shared by the interface.


## Rounded boxes are drawn with a cached StyleBox so edges stay smooth.
static var _boxes: Dictionary = {}

static func box(ci: CanvasItem, rect: Rect2, color: Color, radius: float = 8.0, border: float = 0.0, border_color: Color = Color.TRANSPARENT) -> void:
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


static func label(ci: CanvasItem, pos: Vector2, s: String, size: int, color: Color, align: int = 0, width: float = -1.0) -> void:
	var font := ThemeDB.fallback_font
	var p := pos
	if align != 0 and width < 0.0:
		var tw := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		p.x -= tw * (0.5 if align == 1 else 1.0)
		ci.draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
	else:
		ci.draw_string(font, p, s, align as HorizontalAlignment, width, size, color)
