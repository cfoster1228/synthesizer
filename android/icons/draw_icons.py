"""Draws Sprocket's app icon: a toothed wheel with a wave cut through it.
And, in wall/, the one of the fork "Sprocket Wall": another color, and a cable.
Run it again after changing anything:  python3 android/icons/draw_icons.py
Needs: pip install cairocffi"""
import math, os
import cairocffi as cairo

HERE = os.path.dirname(os.path.abspath(__file__))
SLATE, GOLD, CORAL, MINT = (0.133, 0.169, 0.2), (1.0, 0.784, 0.341), (1.0, 0.42, 0.353), (0.31, 0.82, 0.647)


def wheel(c, r):
    """Outline of an eight-toothed wheel of outer radius r around (0, 0)."""
    inner, teeth = r * 0.78, 8
    for i in range(teeth):
        a = 2 * math.pi * i / teeth
        w = math.pi / teeth
        for ang, rad in ((a - w * 0.62, inner), (a - w * 0.42, r), (a + w * 0.42, r), (a + w * 0.62, inner)):
            c.line_to(math.cos(ang) * rad, math.sin(ang) * rad)
        c.arc(0, 0, inner, a + w * 0.62, a + 2 * w - w * 0.62)
    c.close_path()


def wave(c, half, amp):
    n = 80
    for i in range(n + 1):
        x = -half + 2 * half * i / n
        y = -amp * math.sin(2 * math.pi * i / n) * math.cos(math.pi * (i / n - 0.5)) ** 0.6
        (c.move_to if i == 0 else c.line_to)(x, y)


def cable(c, r, ink):
    """Two sockets and a cable that hangs between them."""
    x, y = r * 0.25, -r * 0.13
    c.set_line_width(r * 0.13)
    c.set_source_rgb(*(ink or CORAL))
    c.move_to(-x, y)
    c.curve_to(-x * 0.9, r * 0.44, x * 0.9, r * 0.44, x, y)
    c.stroke()
    for s in (-1, 1):
        c.arc(s * x, y, r * 0.125, 0, 2 * math.pi)
        c.set_source_rgb(*(ink or GOLD))
        c.fill()


def draw(path, size, background, foreground, scale, mono=False, corner=0.0, wall=False):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    c = cairo.Context(s)
    if background:
        if corner:
            k = size * corner
            for x, y, a in ((size - k, k, -90), (size - k, size - k, 0), (k, size - k, 90), (k, k, 180)):
                c.arc(x, y, k, math.radians(a), math.radians(a + 90))
            c.close_path()
            c.clip()
        g = cairo.RadialGradient(size * 0.5, size * 0.42, size * 0.05, size * 0.5, size * 0.5, size * 0.75)
        g.add_color_stop_rgb(0, *(v * 1.35 for v in SLATE))
        g.add_color_stop_rgb(1, *(v * 0.8 for v in SLATE))
        c.set_source(g)
        c.paint()
    if foreground:
        r = size * scale
        c.translate(size / 2, size / 2)
        c.push_group()
        c.rotate(math.radians(22.5))
        c.set_line_join(cairo.LINE_JOIN_ROUND)
        c.set_source_rgb(*((1, 1, 1) if mono else MINT if wall else GOLD))
        wheel(c, r)
        c.fill_preserve()
        c.set_line_width(r * 0.09)
        c.stroke()
        c.rotate(math.radians(-22.5))
        if mono:
            c.set_operator(cairo.OPERATOR_CLEAR)
        c.set_source_rgb(*SLATE)
        c.arc(0, 0, r * 0.56, 0, 2 * math.pi)
        c.fill()
        c.set_operator(cairo.OPERATOR_OVER)
        c.set_line_cap(cairo.LINE_CAP_ROUND)
        c.set_line_width(r * 0.13)
        if wall:
            cable(c, r, (1, 1, 1) if mono else None)
        else:
            c.set_source_rgb(*((1, 1, 1) if mono else CORAL))
            wave(c, r * 0.4, r * 0.27)
            c.stroke()
        c.pop_group_to_source()
        c.paint()
    s.write_to_png(os.path.join(HERE, path))


os.makedirs(os.path.join(HERE, "wall"), exist_ok=True)
for where, wall in (("", False), ("wall/", True)):
    draw(where + "icon_512.png", 512, True, True, 0.36, corner=0.22, wall=wall)
    draw(where + "main_192.png", 192, True, True, 0.36, corner=0.22, wall=wall)
    draw(where + "adaptive_background_432.png", 432, True, False, 0.0, wall=wall)
    draw(where + "adaptive_foreground_432.png", 432, False, True, 0.265, wall=wall)
    draw(where + "adaptive_monochrome_432.png", 432, False, True, 0.265, mono=True, wall=wall)
