#!/usr/bin/env python3
"""Product tooling: draws the Niramaya app icon (light, dark and tinted) and the launch mark, reproducibly, with Pillow only.

Three candidates were drawn and compared at 1024, 180, 120 and 60 px (`--candidates out.png`):
  a  a bold geometric heart with a pulse line inside it
  b  a rounded N whose diagonal is a heartbeat line
  c  an asymmetric leaf (a stem, one fuller side) whose midrib is a pulse line
`--apply <a|b|c>` writes the chosen one into the asset catalog (AppIcon light, dark and tinted, and the LaunchMark).
Run: python3 tools/gen_icon.py --apply a        (the chosen candidate is the default)
No text, no external images."""
import math
import os
import sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Niramaya", "Resources", "Assets.xcassets")
SS = 3  # supersampling
CHOSEN = "a"

LIFT = (14, 90, 77)      # stageLift
STAGE = (4, 33, 29)      # stage
GLOW = (98, 235, 179)    # glow
SOFT = (185, 245, 219)   # a lighter mint for the lit end


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient(size, c1, c2):
    """Diagonal gradient from c1 (top left) to c2 (bottom right)."""
    w, h = size
    v = Image.linear_gradient("L").resize((w, h))
    hz = v.rotate(90, expand=True).transpose(Image.FLIP_LEFT_RIGHT).resize((w, h))
    t = ImageChops.add(v, hz, scale=2)
    return Image.composite(Image.new("RGB", (w, h), c2), Image.new("RGB", (w, h), c1), t)


def fill_mask(mask, c1=SOFT, c2=GLOW):
    """A mint gradient clipped to a mask, RGBA."""
    layer = Image.new("RGBA", mask.size, (0, 0, 0, 0))
    layer.paste(gradient(mask.size, c1, c2), (0, 0), mask)
    return layer


def stroke(draw, pts, w, fill=255):
    draw.line(pts, fill=fill, width=int(w), joint="curve")
    for p in (pts[0], pts[-1]):
        draw.ellipse((p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2), fill=fill)


# ---------- candidate a: heart with a pulse line ----------

def heart_mask(n, size):
    """A bold geometric heart: a square turned 45 degrees with a circle on each upper edge."""
    m = Image.new("L", (n, n), 0)
    d = ImageDraw.Draw(m)
    s = size * 0.56                      # side of the square
    cx, cy = n / 2, n / 2 + size * 0.07
    # the square, turned 45 degrees
    pts = [(cx, cy - s * 0.707 + s * 0.36), (cx + s * 0.707, cy + s * 0.36 - 0.0), (cx, cy + s * 1.0 * 0.707 + s * 0.36 + s * 0.0), (cx - s * 0.707, cy + s * 0.36)]
    top = cy - s * 0.707 + s * 0.36 + s * 0.0
    # corners of the diamond: top, right, bottom, left
    mid_y = cy + s * 0.36 - s * 0.36
    diamond = [(cx, mid_y - s * 0.707 + s * 0.0), (cx + s * 0.707, mid_y), (cx, mid_y + s * 0.707), (cx - s * 0.707, mid_y)]
    d.polygon(diamond, fill=255)
    r = s / 2
    # circles centred on the two upper edges
    for sx in (-1, 1):
        ecx = cx + sx * s * 0.707 / 2
        ecy = mid_y - s * 0.707 / 2
        d.ellipse((ecx - r, ecy - r, ecx + r, ecy + r), fill=255)
    return m


def mark_a(n):
    big = n * SS
    hm = heart_mask(big, big * 0.84)
    layer = fill_mask(hm)
    # the pulse line inside the heart, in pine: flat, a small bump, a tall spike, a dip, flat
    pulse = Image.new("L", (big, big), 0)
    pd = ImageDraw.Draw(pulse)
    cx, cy = big / 2, big * 0.50
    u = big * 0.053
    pts = [(cx - 5.2 * u, cy), (cx - 2.4 * u, cy), (cx - 1.5 * u, cy - 1.2 * u), (cx - 0.6 * u, cy), (cx - 0.15 * u, cy + 0.2 * u),
           (cx + 0.7 * u, cy - 4.2 * u), (cx + 1.7 * u, cy + 2.6 * u), (cx + 2.3 * u, cy), (cx + 5.2 * u, cy)]
    stroke(pd, pts, big * 0.045)
    pulse = ImageChops.multiply(pulse, hm)
    layer.paste(Image.new("RGBA", (big, big), STAGE + (255,)), (0, 0), pulse)
    return layer.resize((n, n), Image.LANCZOS)


# ---------- candidate b: rounded N with a heartbeat diagonal ----------

def mark_b(n):
    big = n * SS
    m = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(m)
    x1, x2 = big * 0.285, big * 0.715
    top, bot = big * 0.27, big * 0.73
    w = big * 0.105
    # one stroke: bottom left, up, down the diagonal with a heartbeat blip in the middle, up the right side
    mx, my = (x1 + x2) / 2, (top + bot) / 2
    ux, uy = (x2 - x1), (bot - top)
    L = math.hypot(ux, uy)
    dx, dy = ux / L, uy / L           # along the diagonal
    nx, ny = -dy, dx                   # across it
    def at(t, off=0):
        return (x1 + ux * t + nx * off * L, top + uy * t + ny * off * L)
    pts = [(x1, bot), (x1, top), at(0.0), at(0.34), at(0.40, -0.075), at(0.50, 0.16), at(0.60, -0.02), at(0.64), at(1.0), (x2, bot), (x2, top)]
    stroke(d, pts, w)
    return fill_mask(m).resize((n, n), Image.LANCZOS) if False else fill_mask(m.resize((n * SS, n * SS))).resize((n, n), Image.LANCZOS)


# ---------- candidate c: asymmetric leaf with a pulse midrib ----------

def mark_c(n):
    big = n * SS
    N = big * 2
    # two circles of different radii make a leaf with one fuller side; a stem is a thick line
    def circ(cx, cy, r):
        im = Image.new("L", (N, N), 0)
        ImageDraw.Draw(im).ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
        return im
    L = big * 0.72
    r1, r2 = L * 0.80, L * 0.62
    d1 = math.sqrt(max(r1 * r1 - (L / 2) ** 2, 0))
    d2 = math.sqrt(max(r2 * r2 - (L / 2) ** 2, 0))
    c = N / 2
    a = circ(c - d1, c, r1)   # full side
    b = circ(c + d2, c, r2)   # slimmer side
    leaf = ImageChops.multiply(a, b)
    # stem below the lower tip
    st = Image.new("L", (N, N), 0)
    ImageDraw.Draw(st).line([(c, c + L / 2 - big * 0.02), (c, c + L / 2 + big * 0.10)], fill=255, width=int(big * 0.04))
    full = ImageChops.lighter(leaf, st)
    # turn it so the tip leans up and to the right
    full = full.rotate(-28, resample=Image.BICUBIC)
    mask = full.crop((big // 2, big // 2, big // 2 + big, big // 2 + big))
    layer = fill_mask(mask)
    # the midrib: a pulse line along the leaf's axis, from the stem to near the tip, in pine
    rib = Image.new("L", (N, N), 0)
    rd = ImageDraw.Draw(rib)
    u = L / 14
    ax = c
    pts = [(ax, c + L * 0.50), (ax, c + L * 0.22), (ax - 0.9 * u, c + L * 0.14), (ax + 0.9 * u, c + L * 0.02), (ax - 1.3 * u, c - L * 0.10), (ax + 0.3 * u, c - L * 0.16), (ax, c - L * 0.22), (ax, c - L * 0.40)]
    pts = [(x, y) for x, y in pts]
    stroke(rd, pts, big * 0.034)
    rib = rib.rotate(-28, resample=Image.BICUBIC).crop((big // 2, big // 2, big // 2 + big, big // 2 + big))
    rib = ImageChops.multiply(rib, ImageChops.lighter(mask, Image.new("L", (big, big), 0)))
    layer.paste(Image.new("RGBA", (big, big), STAGE + (255,)), (0, 0), rib)
    return layer.resize((n, n), Image.LANCZOS)


MARKS = {"a": mark_a, "b": mark_b, "c": mark_c}


# ---------- icon compositions ----------

def background(n, kind):
    big = n * SS
    if kind == "light":
        bg = gradient((big, big), LIFT, STAGE).convert("RGBA")
        glow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
        ImageDraw.Draw(glow).ellipse((big * 0.45, -big * 0.25, big * 1.25, big * 0.55), fill=GLOW + (55,))
        bg = Image.alpha_composite(bg, glow.filter(ImageFilter.GaussianBlur(big * 0.16)))
    elif kind == "dark":
        bg = Image.new("RGBA", (big, big), (6, 12, 11, 255))
    else:  # tinted: the system tints the greyscale, so black ground, white mark
        bg = Image.new("RGBA", (big, big), (0, 0, 0, 255))
    return bg.resize((n, n), Image.LANCZOS)


def icon(which, n=1024, kind="light"):
    bg = background(n, kind)
    m = MARKS[which](n)
    sh = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    if kind != "tinted":
        sh.paste((0, 0, 0, 90), (0, 0), m.split()[3])
        sh = sh.filter(ImageFilter.GaussianBlur(n * 0.018))
        sh = ImageChops.offset(sh, 0, int(n * 0.014))
    out = Image.alpha_composite(Image.alpha_composite(bg, sh), m)
    if kind == "tinted":
        out = out.convert("L").convert("RGB")
    return out.convert("RGB")  # no alpha channel: the App Store rejects an icon with one


def candidates(path):
    sizes = [1024, 180, 120, 60]
    sheet = Image.new("RGB", (1024 // 2 + 180 + 120 + 60 + 100, 3 * 540), (232, 232, 232))
    for row, k in enumerate("abc"):
        ic = icon(k)
        y = row * 540 + 6
        sheet.paste(ic.resize((512, 512)), (6, y))
        x = 530
        for s in sizes[1:]:
            sheet.paste(ic.resize((s, s), Image.LANCZOS), (x, y + 6))
            x += s + 20
        sheet.paste(ic.resize((40, 40), Image.LANCZOS), (530, y + 220))
    sheet.save(path)


def apply(which):
    ic = os.path.join(ASSETS, "AppIcon.appiconset")
    icon(which, kind="light").save(os.path.join(ic, "icon-1024.png"), optimize=True)
    icon(which, kind="dark").save(os.path.join(ic, "icon-1024-dark.png"), optimize=True)
    icon(which, kind="tinted").save(os.path.join(ic, "icon-1024-tinted.png"), optimize=True)
    with open(os.path.join(ic, "Contents.json"), "w") as f:
        f.write('''{
  "images": [
    { "filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024" },
    { "appearances": [ { "appearance": "luminosity", "value": "dark" } ], "filename": "icon-1024-dark.png", "idiom": "universal", "platform": "ios", "size": "1024x1024" },
    { "appearances": [ { "appearance": "luminosity", "value": "tinted" } ], "filename": "icon-1024-tinted.png", "idiom": "universal", "platform": "ios", "size": "1024x1024" }
  ],
  "info": { "author": "xcode", "version": 1 }
}
''')
    lm = os.path.join(ASSETS, "LaunchMark.imageset")
    os.makedirs(lm, exist_ok=True)
    MARKS[which](360).save(os.path.join(lm, "LaunchMark.png"), optimize=True)
    with open(os.path.join(lm, "Contents.json"), "w") as f:
        f.write('{ "images": [ { "idiom": "universal", "filename": "LaunchMark.png", "scale": "3x" } ], "info": { "version": 1, "author": "xcode" } }\n')
    print("wrote the", which, "icon (light, dark, tinted) and LaunchMark.png")


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["--candidates"]:
        candidates(a[1]); print("wrote", a[1])
    elif a[:1] == ["--apply"]:
        apply(a[1])
    else:
        apply(CHOSEN)
