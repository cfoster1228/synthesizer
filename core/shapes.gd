extends RefCounted
## Round things, painted quickly.
##
## Godot builds a new little mesh for every circle and every rounded box, and
## a phone's graphics chip then has to fetch each one separately. Sprocket's
## screens are full of dots, pads and buttons, redrawn many times a second. So
## all of them are cut from one small picture of a few discs instead: the chip
## paints hundreds of such cut-outs in one go.

const RADII: PackedInt32Array = [4, 8, 16, 32, 64]
const SIZE := Vector2i(256, 132)
## How many real pixels one drawing unit covers right now.
static var pixels := 1.0

static var _picture: Texture2D
static var _corner: PackedVector2Array      # where each disc's square begins


static func _paint() -> void:
	_corner = PackedVector2Array([Vector2(190, 68), Vector2(170, 68), Vector2(134, 68), Vector2(134, 0), Vector2(0, 0)])
	var bytes := PackedByteArray()
	bytes.resize(SIZE.x * SIZE.y * 4)
	bytes.fill(255)
	for i in SIZE.x * SIZE.y:
		bytes[i * 4 + 3] = 0
	for k in RADII.size():
		var r := RADII[k]
		var from := Vector2i(_corner[k])
		for y in 2 * r + 2:
			for x in 2 * r + 2:
				var far := Vector2(x + 0.5 - r - 1.0, y + 0.5 - r - 1.0).length()
				bytes[((from.y + y) * SIZE.x + from.x + x) * 4 + 3] = int(clampf(r - far + 0.5, 0.0, 1.0) * 255.0 + 0.5)
	_picture = ImageTexture.create_from_image(Image.create_from_data(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8, bytes))


## The smallest disc in the picture that is not blown up for this radius.
static func _pick(radius: float) -> int:
	if _picture == null:
		_paint()
	var want := radius * pixels
	for k in 4:
		if RADII[k] >= want:
			return k
	return 4


static func disc(ci: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	var k := _pick(radius)
	var r := float(RADII[k])
	var half := radius * (r + 1.0) / r          # a little more, for the soft rim
	ci.draw_texture_rect_region(_picture, Rect2(center.x - half, center.y - half, half * 2.0, half * 2.0),
		Rect2(_corner[k], Vector2(2.0 * r + 2.0, 2.0 * r + 2.0)), color)


## A filled box with round corners: four quarter discs, and the rest stretched
## from the disc's middle.
static func box(ci: CanvasItem, rect: Rect2, radius: float, color: Color) -> void:
	var rad := minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
	if rad < 0.4:
		ci.draw_rect(rect, color)
		return
	var k := _pick(rad)
	var r := float(RADII[k])
	var m := r + 1.0
	var c := _corner[k]
	var rim := rad / r
	var q := rad + rim
	var x0 := rect.position.x - rim
	var x1 := rect.position.x + rad
	var x2 := rect.end.x - rad
	var y0 := rect.position.y - rim
	var y1 := rect.position.y + rad
	var y2 := rect.end.y - rad
	var ww := x2 - x1
	var hh := y2 - y1
	var mid := Vector2(c.x + m - 0.5, c.y + m - 0.5)
	ci.draw_texture_rect_region(_picture, Rect2(x0, y0, q, q), Rect2(c.x, c.y, m, m), color)
	ci.draw_texture_rect_region(_picture, Rect2(x2, y0, q, q), Rect2(c.x + m, c.y, m, m), color)
	ci.draw_texture_rect_region(_picture, Rect2(x0, y2, q, q), Rect2(c.x, c.y + m, m, m), color)
	ci.draw_texture_rect_region(_picture, Rect2(x2, y2, q, q), Rect2(c.x + m, c.y + m, m, m), color)
	if ww > 0.01:
		ci.draw_texture_rect_region(_picture, Rect2(x1, y0, ww, q), Rect2(mid.x, c.y, 1.0, m), color)
		ci.draw_texture_rect_region(_picture, Rect2(x1, y2, ww, q), Rect2(mid.x, c.y + m, 1.0, m), color)
	if hh > 0.01:
		ci.draw_texture_rect_region(_picture, Rect2(x0, y1, q, hh), Rect2(c.x, mid.y, m, 1.0), color)
		ci.draw_texture_rect_region(_picture, Rect2(x2, y1, q, hh), Rect2(c.x + m, mid.y, m, 1.0), color)
		if ww > 0.01:
			ci.draw_texture_rect_region(_picture, Rect2(x1, y1, ww, hh), Rect2(mid, Vector2.ONE), color)
