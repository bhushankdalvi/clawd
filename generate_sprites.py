"""Claude-Code-mascot pixel pet: sprite sheet generator.
Frame = 24x24 px, facing RIGHT (flip horizontally at runtime for left).
Foot line is y=20 (bottom of legs), horizontal centre is x=12.
Run: python generate_sprites.py  -> writes into ./out
"""
import json, os
from PIL import Image, ImageDraw, ImageFont

W = H = 24
OX, OY = 4, 10          # sprite origin inside the 24x24 cell
FRAMES = 4

BODY = (218, 123, 89, 255)
DARK = (18, 18, 18, 255)
WHITE = (255, 255, 255, 255)
PURPLE = (107, 51, 217, 255)
LILAC = (190, 178, 242, 255)
YELLOW = (250, 224, 64, 255)
LYELLOW = (255, 244, 150, 255)
ORANGE = (255, 150, 40, 255)
RED = (214, 48, 48, 255)
GREEN = (51, 184, 115, 255)
LGREEN = (140, 240, 90, 255)
DGREEN = (40, 120, 70, 255)
PAPER = (235, 235, 235, 255)
GRAY = (150, 150, 150, 255)
DGRAY = (70, 70, 70, 255)
STEEL = (115, 140, 158, 255)
CYAN = (77, 191, 230, 255)
BLUE = (60, 120, 255, 255)
PINK = (255, 70, 160, 255)
CREAM = (233, 228, 205, 255)

FONT = {
    "H": ["101", "101", "111", "101", "101"],
    "I": ["111", "010", "010", "010", "111"],
    "Z": ["111", "001", "010", "100", "111"],
    "?": ["111", "001", "011", "000", "010"],
    "!": ["010", "010", "010", "000", "010"],
}


BLUSH = (232, 96, 118, 255)
BODY_RED = (228, 100, 72, 255)
HEART = (255, 64, 110, 255)
CLOUD = (176, 184, 196, 255)
RAIN = (80, 150, 255, 255)
MUG = (242, 237, 222, 255)
COFFEE = (110, 70, 40, 255)
STEAM = (235, 235, 240, 255)
SHADE = (22, 22, 28, 255)
GLINT = (200, 205, 230, 255)


def new():
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def P(d, c, r, w=1, h=1, col=BODY, dy=0, dx=0):
    x, y = OX + c + dx, OY + r + dy
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=col)


def glyph(d, ch, c, r, col, dy=0, dx=0):
    for j, row in enumerate(FONT[ch]):
        for i, v in enumerate(row):
            if v == "1":
                P(d, c + i, r + j, 1, 1, col, dy, dx)


def star(d, c, r, col=YELLOW):
    for (a, b) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)]:
        P(d, c + a, r + b, 1, 1, col)


def heart(d, c, r, col=HEART, dy=0, dx=0):
    for (a, b) in [(0, 0), (2, 0), (0, 1), (1, 1), (2, 1), (1, 2)]:
        P(d, c + a, r + b, 1, 1, col, dy, dx)


def note(d, c, r, col=PURPLE):
    P(d, c, r, 1, 3, col); P(d, c - 1, r + 3, 2, 1, col); P(d, c + 1, r, 1, 1, col)


def raised(d, side, dy=0, dx=0, hand_dx=0, hand_dy=0, fist=False, col=BODY):
    """Clear raised arm: shoulder stub -> forearm going up -> mitten hand. side 'R' or 'L'."""
    cells = [(14, 4, 4, 2), (16, 0, 2, 5)]
    if fist:
        cells.append((15 + hand_dx, -3 + hand_dy, 4, 4))
    else:
        cells.append((15 + hand_dx, -2 + hand_dy, 4, 3))
    for (c, r, w, h) in cells:
        if side == "L":
            c = 16 - c - w
        P(d, c, r, w, h, col, dy, dx)


def base(d, dy=0, dx=0, la=4, ra=4, lh=2, rh=2, armL=None, armR=None, eyes="open", shift=1, ed=0,
         edy=0, legs=(0, 0, 0, 0), brows=False, glasses=False, box=(2, 0, 12, 8), bodycol=BODY,
         legdx=None, blush=False, shades=None, glint=False):
    bc, br, bw, bh = box
    P(d, bc, br, bw, bh, bodycol, dy, dx)
    if armL:
        raised(d, "L", dy, dx, **armL)
    else:
        P(d, 0, la, 2, lh, bodycol, dy, dx)
    if armR:
        raised(d, "R", dy, dx, **armR)
    else:
        P(d, 14, ra, 2, rh, bodycol, dy, dx)
    if legs is not None:
        top = br + bh + dy
        ldx = dx if legdx is None else legdx
        for k, c in enumerate([3, 5, 10, 12]):
            if dy > 0:
                P(d, c, top, 1, max(1, 10 - top), bodycol, 0, ldx)
            else:
                P(d, c, br + bh, 1, 1 if legs[k] else 2, bodycol, dy, ldx)
    if glasses:
        for c in (3, 10):
            P(d, c, 1, 3, 4, PURPLE, dy, dx)
            P(d, c + 1, 2, 1, 2, CYAN, dy, dx)
        P(d, 6, 2, 4, 1, PURPLE, dy, dx)
    ey = dy + edy
    E = lambda c, r, w, h, col=DARK: P(d, c, r, w, h, col, ey, dx)
    e1, e2 = 4 + shift, 11 + shift
    if eyes == "open":
        E(e1, 2 + ed, 1, 2); E(e2, 2 + ed, 1, 2)
    elif eyes == "blink" or eyes == "half":
        E(e1, 3, 1, 1); E(e2, 3, 1, 1)
    elif eyes == "up":
        E(e1, 1, 1, 2); E(e2, 1, 1, 2)
    elif eyes == "wide":
        E(e1, 1, 1, 3); E(e2, 1, 1, 3)
    elif eyes == "big":
        E(e1, 1, 1, 4); E(e2, 1, 1, 4)
    elif eyes == "sleep":
        E(3, 3, 2, 1); E(10, 3, 2, 1)
    elif eyes == "x":
        for b in (3, 10):
            for (a, c) in [(0, 2), (2, 2), (1, 3), (0, 4), (2, 4)]:
                E(b + a, c, 1, 1, RED)
    elif eyes == "happy":
        for b in (3, 10):
            E(b, 3, 1, 1); E(b + 1, 2, 1, 1); E(b + 2, 3, 1, 1)
    elif eyes == "wink":
        E(e1, 2, 1, 2)
        E(10, 3, 1, 1); E(11, 2, 1, 1); E(12, 3, 1, 1)
    elif eyes == "dizzy":
        for b in (3, 10):
            for (a, c) in [(1, 2), (0, 3), (1, 3), (2, 3), (1, 4)]:
                E(b + a, c, 1, 1)
    elif eyes == "sad":
        E(4, 3, 1, 2); E(11, 3, 1, 2)
        E(3, 2, 1, 1); E(4, 1, 1, 1); E(12, 2, 1, 1); E(11, 1, 1, 1)
    elif eyes == "angry":
        E(e1, 3, 1, 2); E(e2, 3, 1, 2)
        E(3, 1, 1, 1); E(4, 2, 1, 1); E(12, 1, 1, 1); E(11, 2, 1, 1)
    elif eyes == "heart":
        heart(d, 3, 2, HEART, ey, dx); heart(d, 10, 2, HEART, ey, dx)
    elif eyes == "squint":
        for (a, c) in [(3, 2), (4, 3), (3, 4)]:
            E(a, c, 1, 1)
        for (a, c) in [(12, 2), (11, 3), (12, 4)]:
            E(a, c, 1, 1)
    if brows:
        E(3, 1, 2, 1); E(11, 1, 2, 1)
    if blush:
        P(d, 2, 5, 2, 1, BLUSH, dy, dx); P(d, 12, 5, 2, 1, BLUSH, dy, dx)
    if shades is not None:
        P(d, 3, shades, 4, 2, SHADE, dy, dx); P(d, 9, shades, 4, 2, SHADE, dy, dx)
        P(d, 7, shades, 2, 1, SHADE, dy, dx)
        if glint:
            P(d, 4, shades, 1, 1, GLINT, dy, dx); P(d, 10, shades, 1, 1, GLINT, dy, dx)


# ======================================================== approved states (unchanged look)
def s_idle(i):
    im, d = new()
    base(d, eyes=["open", "open", "blink", "open"][i], shift=[1, 1, 1, -1][i], la=[4, 3, 4, 4][i])
    return im


def s_walk(i):
    im, d = new()
    legs = [(1, 0, 1, 0), (0, 0, 0, 0), (0, 1, 0, 1), (0, 0, 0, 0)][i]
    dy = [-1, 0, -1, 0][i]
    la, ra = [(3, 5), (4, 4), (5, 3), (4, 4)][i]
    base(d, dy=dy, la=la, ra=ra, legs=legs)
    return im


def s_reading(i):
    im, d = new()
    base(d, glasses=True, shift=0, ed=[0, 1, 0, 1][i], la=1, ra=1)
    P(d, 5, -8, 6, 5, PAPER)
    for j in range(3):
        P(d, 6, -7 + j * 1, 4, 1, PURPLE if j == i % 3 else GRAY)
    return im


def s_typing(i):
    im, d = new()
    a = i % 2 == 0
    base(d, la=5 if a else 6, ra=6 if a else 5)
    P(d, 3, 6, 10, 2, DGRAY)
    P(d, 4 + (i * 3) % 8, 6, 1, 1, (200, 200, 200, 255))
    if a:
        for (c, r) in [(12, -3), (11, -2), (12, -1)]:
            P(d, c, r, 1, 1, YELLOW)
    return im


def s_building(i):
    im, d = new()
    ra = [1, 2, 4, 2][i]
    base(d, ra=ra)
    P(d, 3, -1, 10, 1, YELLOW); P(d, 4, -2, 8, 1, YELLOW)
    P(d, 15, ra - 2, 1, 2, STEEL)
    if i == 2:
        P(d, 17, 3, 1, 1, ORANGE); P(d, 18, 2, 1, 1, YELLOW); P(d, 18, 4, 1, 1, ORANGE)
    return im


def s_browsing(i):
    im, d = new()
    base(d, shift=[-1, -1, 0, -1][i])
    P(d, -3, 3, 8, 6, YELLOW)
    P(d, -3, 3, 8, 1, GREEN)
    for c in (-2, 0, 2):
        P(d, c, 3, 1, 1, WHITE)
    P(d, -2, 5, 2, 2, PURPLE)
    for j in range(3):
        P(d, 1, 5 + j, 3, 1, ORANGE if j == i % 3 else (200, 175, 40, 255))
    return im


def s_sleep(i):
    im, d = new()
    base(d, dy=[0, 0, 1, 1][i], eyes="sleep")
    glyph(d, "Z", 11, -4 - i, PURPLE)
    return im


# ======================================================== reworked (hands fixed, no mouths)
def s_wave(i):
    im, d = new()
    base(d, armR=dict(hand_dx=[-1, 0, 1, 0][i]), eyes="happy" if i == 1 else "open")
    P(d, 3, -9, 9, 7, GREEN); P(d, 5, -2, 1, 1, GREEN)
    glyph(d, "H", 4, -8, DARK); glyph(d, "I", 8, -8, DARK)
    return im


def s_ask(i):
    im, d = new()
    base(d, armR=dict(hand_dy=[0, -1, 0, -1][i]), eyes="wide")
    glyph(d, "?", 6, -8 + (i % 2), ORANGE)
    return im


def s_idea(i):
    im, d = new()
    base(d, eyes="up", armR=dict(hand_dy=[0, -1, 0, -1][i]))
    P(d, 5, -8, 5, 4, LYELLOW if i % 2 else YELLOW)
    P(d, 6, -4, 3, 1, PURPLE)
    rays = [(3, -7), (11, -7), (4, -9), (10, -9)] if i % 2 == 0 else [(3, -5), (11, -5), (7, -10)]
    for (c, r) in rays:
        P(d, c, r, 1, 1, ORANGE)
    return im


def s_thinking(i):
    im, d = new()
    base(d, eyes="up", shift=[1, 0, -1, 0][i], legs=(0, 0, 1 if i == 1 else 0, 0), la=[4, 4, 4, 3][i])
    P(d, 6, -9, 6, 5, LILAC); P(d, 5, -8, 8, 3, LILAC)
    P(d, 6, -8, 6, 3, PAPER)
    for k in range([1, 2, 3, 2][i]):
        P(d, 7 + k * 2, -7, 1, 1, PURPLE)
    P(d, 5, -3, 1, 1, LILAC); P(d, 4, -2, 1, 1, LILAC)
    return im


def s_confused(i):
    im, d = new()
    base(d, eyes="dizzy", armR=dict(hand_dx=[0, 1, 0, -1][i]))
    ring = [(c, -7) for c in range(5, 10)] + [(9, r) for r in range(-6, -2)] + \
           [(c, -3) for c in range(8, 4, -1)] + [(5, r) for r in range(-4, -7, -1)]
    for (c, r) in ring:
        P(d, c, r, 1, 1, LILAC)
    for k in range(3):
        c, r = ring[(i * 4 + k) % len(ring)]
        P(d, c, r, 1, 1, PURPLE)
    P(d, 7, -5, 1, 1, PURPLE)
    return im


def s_celebrate(i):
    im, d = new()
    if i == 0:
        base(d, box=(1, 2, 14, 6), edy=1, eyes="happy", la=5, ra=5)
    else:
        dy = [0, -3, -3, -1][i]
        up = dict(hand_dx=[0, 1, -1, 0][i])
        base(d, dy=dy, armL=dict(hand_dx=-up["hand_dx"]), armR=up, eyes="happy", blush=True)
        for (c, r) in [(4, -7), (5, -6), (6, -5), (7, -6), (8, -7), (9, -8), (10, -9)]:
            P(d, c, r, 1, 1, GREEN)
    for (c, r0, col) in [(0, -6, PINK), (15, -8, CYAN), (2, -9, YELLOW), (13, -4, ORANGE)]:
        P(d, c, r0 + i * 2, 1, 1, col)
    return im


def s_error(i):
    im, d = new()
    dx = [0, 1, 0, -1][i]
    base(d, dx=dx, eyes="x", armL=dict(hand_dx=[1, 0, -1, 0][i]), armR=dict(hand_dx=[-1, 0, 1, 0][i]))
    heights = [[1, 2, 3, 2, 4, 2, 3, 1], [2, 3, 2, 4, 2, 3, 1, 2],
               [1, 3, 4, 2, 3, 4, 2, 1], [2, 2, 3, 3, 2, 4, 3, 2]][i]
    for k, h in enumerate(heights):
        for t in range(h):
            P(d, 4 + k, -1 - t, 1, 1, YELLOW if t == h - 1 and h > 2 else ORANGE, 0, dx)
    return im


def s_offline(i):
    im, d = new()
    base(d, eyes="sad", la=5, ra=5)
    P(d, 3, -7, 3, 3, BLUE); P(d, 6, -7, 1, 1, BLUE); P(d, 6, -5, 1, 1, BLUE)
    P(d, 4, -4, 1, 3, PURPLE)
    P(d, 10, -7, 3, 3, PURPLE); P(d, 9, -6, 1, 1, DARK)
    P(d, 11, -4, 1, 3, PURPLE)
    if i % 2 == 0:
        P(d, 7, -6, 1, 1, YELLOW); P(d, 8, -5, 1, 1, YELLOW)
    return im


def s_flex(i):
    im, d = new()
    base(d, dy=[0, -1, 0, -1][i], eyes="angry",
         armL=dict(fist=True, hand_dy=[0, -1, 0, -1][i]), armR=dict(fist=True, hand_dy=[-1, 0, -1, 0][i]))
    col = LGREEN if i % 2 == 0 else DGREEN
    for (c, r) in [(8, -8), (7, -7), (8, -7), (7, -6), (6, -5), (7, -5), (6, -4)]:
        P(d, c, r, 1, 1, col)
    return im


# ======================================================== new: emotions
def s_happy(i):
    im, d = new()
    base(d, dy=[0, -1, 0, -1][i], eyes="happy", blush=True, la=[4, 3, 4, 3][i], ra=[3, 4, 3, 4][i])
    if i % 2 == 0:
        star(d, -2, -2); star(d, 17, 0)
    else:
        star(d, -1, -4); star(d, 16, -3)
    return im


def s_love(i):
    im, d = new()
    base(d, dy=[0, 0, -1, 0][i], eyes="heart", blush=True)
    heart(d, 10, -3 - (i * 2) % 7, HEART)
    heart(d, 3, -3 - (i * 2 + 4) % 7, PINK)
    return im


def s_sad(i):
    im, d = new()
    base(d, dy=1, eyes="sad", la=5, ra=5)
    P(d, 3, -6, 10, 3, CLOUD); P(d, 5, -8, 5, 2, CLOUD); P(d, 9, -7, 3, 1, CLOUD)
    for k, c in enumerate((5, 8, 11)):
        P(d, c, -2 + (i + k) % 3, 1, 1 if (i + k) % 3 == 2 else 2, RAIN)
    return im


def s_angry(i):
    im, d = new()
    base(d, dx=[0, 1, 0, -1][i], eyes="angry", bodycol=BODY_RED, la=3, ra=3)
    for (c, r) in [(3, -1 - i % 2), (12, -1 - (i + 1) % 2), (2, -3 - i % 2), (13, -3 - (i + 1) % 2)]:
        P(d, c, r, 1, 1, STEAM)
    return im


def s_surprised(i):
    im, d = new()
    base(d, dy=[-3, -2, -1, 0][i], eyes="big", la=2, ra=2)
    glyph(d, "!", 6, -9, ORANGE)
    return im


def s_shy(i):
    im, d = new()
    base(d, dx=[0, 0, -1, 0][i], eyes="open", shift=-1, ed=1, blush=True, la=6, ra=6)
    P(d, 14, -1 + (i // 2), 1, 2, CYAN)
    return im


def s_cool(i):
    im, d = new()
    base(d, dy=[0, 0, 0, -1][i], shades=[-3, -1, 2, 2][i], glint=(i == 3))
    return im


def s_wink(i):
    im, d = new()
    base(d, dy=[0, 0, -1, 0][i], eyes=["open", "wink", "wink", "open"][i])
    if i in (1, 2):
        star(d, 15, 0 if i == 1 else -1, YELLOW)
    return im


def s_sleepy(i):
    im, d = new()
    base(d, dy=[0, 0, 1, 0][i], eyes=["half", "half", "sleep", "half"][i])
    P(d, 12, -3, 2, 1, LILAC); P(d, 13, -2, 1, 1, LILAC); P(d, 12, -1, 2, 1, LILAC)
    return im


def s_bored(i):
    im, d = new()
    base(d, eyes="half", shift=[-1, -1, 1, 1][i], legs=(0, 0, 1 if i % 2 else 0, 0), la=5, ra=5)
    for k in range(min(i, 3)):
        P(d, 6 + k * 2, -3, 1, 1, GRAY)
    return im


# ======================================================== new: cat-like behaviours / reactions
def s_lookaround(i):
    im, d = new()
    base(d, dx=[-1, 0, 1, 0][i], shift=[-1, 0, 1, 0][i] + 1, ed=[0, 0, 0, 1][i])
    return im


def s_loaf(i):
    im, d = new()
    base(d, dy=3, box=(1, 0, 14, 7), legs=None, eyes=["open", "open", "half", "open"][i], la=4, ra=4)
    tail = [[(15, 5, 2, 2), (16, 3, 2, 2)], [(15, 5, 3, 2)], [(15, 5, 2, 2), (17, 3, 1, 3)], [(15, 5, 3, 2)]][i]
    for (c, r, w, h) in tail:
        P(d, c, r, w, h, BODY, 3)
    return im


def s_wiggle(i):
    im, d = new()
    base(d, dy=2, box=(1, 0, 14, 6), dx=[-1, 1, -1, 1][i], legdx=0, eyes="wide", shift=1, la=5, ra=5)
    return im


def s_squish(i):
    im, d = new()
    box = [(1, 2, 14, 6), (0, 3, 16, 5), (1, 2, 14, 6), (2, 0, 12, 8)][i]
    base(d, box=box, edy=[1, 2, 1, 0][i], eyes="squint" if i < 3 else "open", la=5, ra=5)
    if i % 2 == 0:
        star(d, -1, 0); star(d, 16, -1)
    else:
        star(d, 0, -3); star(d, 15, -2)
    return im


def s_dance(i):
    im, d = new()
    dy = [0, -1, 0, -1][i]
    a = i % 2 == 0
    base(d, dy=dy, dx=[0, 1, 0, -1][i], eyes="happy", la=5, ra=5,
         armL=dict(hand_dx=0) if a else None, armR=None if a else dict(hand_dx=0))
    P(d, 3, -1, 10, 1, PURPLE, dy); P(d, 2, 0, 1, 3, PURPLE, dy); P(d, 13, 0, 1, 3, PURPLE, dy)
    P(d, 1, 2, 2, 4, LILAC, dy); P(d, 13, 2, 2, 4, LILAC, dy)
    note(d, 16, 1 - (i * 2) % 8, PURPLE)
    note(d, -2, -3 - (i * 2 + 2) % 6, PINK)
    return im


def s_coffee(i):
    im, d = new()
    base(d, dx=[0, 1, 0, -1][i], eyes="wide", shift=[1, 0, 1, 0][i])
    P(d, -3, 3, 4, 4, MUG); P(d, -3, 3, 4, 1, COFFEE); P(d, -4, 4, 1, 2, MUG)
    P(d, -2 + (i % 2), 1, 1, 1, STEAM); P(d, -1 - (i % 2), 0, 1, 1, STEAM)
    if i % 2 == 0:
        for (c, r) in [(15, -2), (14, -1), (15, 0)]:
            P(d, c, r, 1, 1, YELLOW)
    else:
        for (c, r) in [(14, -3), (15, -2), (14, -1)]:
            P(d, c, r, 1, 1, YELLOW)
    return im


def s_searching(i):
    im, d = new()
    sw = [0, 1, 0, -1][i]
    base(d, shift=1 + sw, ra=5)
    c0 = 14 + sw
    ring = [(c, -2) for c in range(c0, c0 + 5)] + [(c, 2) for c in range(c0, c0 + 5)] + \
           [(c0, r) for r in range(-1, 2)] + [(c0 + 4, r) for r in range(-1, 2)]
    P(d, c0 + 1, -1, 3, 3, (190, 235, 250, 255))
    for (c, r) in ring:
        P(d, c, r, 1, 1, STEEL)
    P(d, c0 - 1, 3, 1, 1, COFFEE); P(d, c0 - 2, 4, 1, 1, COFFEE)
    return im


def s_loading(i):
    im, d = new()
    base(d, eyes="up", shift=[1, 1, 0, 1][i])
    P(d, 2, -6, 12, 4, DARK)
    P(d, 3, -5, 10, 2, PAPER)
    P(d, 3, -5, [2, 5, 8, 10][i], 2, GREEN)
    return im


STATES = [
    # name, fn, fps, category, suggested trigger
    ("idle", s_idle, 4, "core", "default; nothing happening"),
    ("walk", s_walk, 8, "core", "while moving (follow cursor / wander)"),
    ("wave", s_wave, 6, "core", "app launch, session.created, user returns"),
    ("ask", s_ask, 4, "core", "permission.asked (hand raised) until permission.replied"),
    ("sleep", s_sleep, 3, "core", "no mouse or agent activity for ~60s"),
    ("thinking", s_thinking, 5, "agent", "session busy / waiting on the model"),
    ("reading", s_reading, 5, "agent", "tools: read, grep, glob, list"),
    ("typing", s_typing, 8, "agent", "tools: edit, write, patch"),
    ("building", s_building, 6, "agent", "tool: bash"),
    ("browsing", s_browsing, 5, "agent", "tools: webfetch, websearch"),
    ("searching", s_searching, 5, "agent", "grep-heavy bursts, find-in-files, debugging"),
    ("loading", s_loading, 4, "agent", "long operations (install, build, big tool call)"),
    ("coffee", s_coffee, 8, "agent", "long session (1h+) or many tool calls in a row"),
    ("idea", s_idea, 6, "agent", "new user prompt received"),
    ("confused", s_confused, 6, "agent", "retry / unexpected output"),
    ("flex", s_flex, 6, "agent", "subagent or big task started"),
    ("celebrate", s_celebrate, 8, "outcome", "session.idle after work, tests pass (one-shot ~3s)"),
    ("error", s_error, 10, "outcome", "session.error, tests fail hard"),
    ("offline", s_offline, 4, "outcome", "opencode server not reachable"),
    ("sad", s_sad, 4, "outcome", "task failed / gave up / rejected permission"),
    ("happy", s_happy, 6, "emotion", "cursor hovers nearby, small wins"),
    ("love", s_love, 5, "emotion", "double-click / long pet"),
    ("angry", s_angry, 10, "emotion", "repeated failures, being poked too much"),
    ("surprised", s_surprised, 8, "emotion", "sudden event (new window, loud notification)"),
    ("shy", s_shy, 4, "emotion", "being stared at: cursor sits on it for a while"),
    ("cool", s_cool, 4, "emotion", "after a big success, or random flex"),
    ("wink", s_wink, 5, "emotion", "random idle flourish"),
    ("sleepy", s_sleepy, 3, "emotion", "late night, or just before sleep (30s idle)"),
    ("bored", s_bored, 4, "emotion", "idle 20-40s with nothing going on"),
    ("lookaround", s_lookaround, 5, "cat", "idle flourish; cursor moved far away"),
    ("loaf", s_loaf, 3, "cat", "long idle sit before sleeping; tail wags"),
    ("wiggle", s_wiggle, 10, "cat", "pre-pounce when cursor starts moving fast"),
    ("squish", s_squish, 8, "cat", "single click on the pet (one-shot ~1s)"),
    ("dance", s_dance, 8, "cat", "music playing (headphones on)"),
]


def main():
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out")
    os.makedirs(os.path.join(out, "gifs"), exist_ok=True)
    sheet = Image.new("RGBA", (W * FRAMES, H * len(STATES)), (0, 0, 0, 0))
    manifest = {
        "frameSize": [W, H], "framesPerState": FRAMES, "facing": "right (flip horizontally for left)",
        "footLineY": 20, "centerX": 12, "scaleSuggestion": 5,
        "rendering": "nearest-neighbor only, never smooth",
        "sheet": "spritesheet.png",
        "notes": "No mouths by design: all expression is eyes + props. one-shot states: celebrate, squish, surprised, wave.",
        "states": {},
    }
    frames_by_state = {}
    for row, (name, fn, fps, cat, trig) in enumerate(STATES):
        frames = [fn(i) for i in range(FRAMES)]
        frames_by_state[name] = frames
        for i, f in enumerate(frames):
            sheet.paste(f, (i * W, row * H))
        manifest["states"][name] = {"row": row, "frames": FRAMES, "fps": fps, "loop": name not in
                                    ("celebrate", "squish", "surprised", "wave"),
                                    "category": cat, "trigger": trig}
        gif = []
        for f in frames:
            bg = Image.new("RGBA", (W, H), CREAM)
            bg.alpha_composite(f)
            gif.append(bg.resize((W * 8, H * 8), Image.NEAREST).convert("RGB").convert("P", palette=Image.ADAPTIVE))
        gif[0].save(os.path.join(out, "gifs", f"{name}.gif"), save_all=True, append_images=gif[1:],
                    duration=int(1000 / fps), loop=0)
    sheet.save(os.path.join(out, "spritesheet.png"))
    with open(os.path.join(out, "manifest.json"), "w") as fh:
        json.dump(manifest, fh, indent=2)

    font = ImageFont.load_default()
    # static labelled preview (frames side by side)
    s, lab = 3, 90
    prev = Image.new("RGBA", (lab + W * s * FRAMES, H * s * len(STATES)), CREAM)
    pd = ImageDraw.Draw(prev)
    for row, (name, *_r) in enumerate(STATES):
        pd.text((8, row * H * s + H * s // 2 - 5), name, fill=(60, 60, 60, 255), font=font)
        for i, f in enumerate(frames_by_state[name]):
            prev.alpha_composite(f.resize((W * s, H * s), Image.NEAREST), (lab + i * W * s, row * H * s))
    prev.convert("RGB").save(os.path.join(out, "preview.png"))

    # animated overview grid
    cols = 6
    rows = (len(STATES) + cols - 1) // cols
    sc, cw, ch = 4, W * 4 + 8, W * 4 + 18
    ticks = 40
    seq = []
    for t in range(ticks):
        g = Image.new("RGB", (cols * cw, rows * ch), CREAM[:3])
        gd = ImageDraw.Draw(g)
        for k, (name, fn, fps, cat, trig) in enumerate(STATES):
            x, y = (k % cols) * cw, (k // cols) * ch
            fr = frames_by_state[name][int(t * fps / 10) % FRAMES]
            tile = Image.new("RGBA", (W, H), CREAM)
            tile.alpha_composite(fr)
            g.paste(tile.convert("RGB").resize((W * sc, H * sc), Image.NEAREST), (x + 4, y))
            gd.text((x + 6, y + H * sc + 2), name, fill=(70, 70, 70), font=font)
        seq.append(g.convert("P", palette=Image.ADAPTIVE))
    seq[0].save(os.path.join(out, "overview.gif"), save_all=True, append_images=seq[1:], duration=100, loop=0)
    print("done", sheet.size, len(STATES), "states")


if __name__ == "__main__":
    main()
