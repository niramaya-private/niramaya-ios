#!/usr/bin/env python3
"""Product tooling: draws the Niramaya app icon and the launch mark, reproducibly, with Pillow only.
Mark: a mint leaf (a lens turned 45 degrees) holding the brand ring and dot in pine, on a deep pine gradient. No text.
Writes Niramaya/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png (full bleed, no alpha, the system rounds it)
and Niramaya/Resources/Assets.xcassets/LaunchMark.imageset/LaunchMark.png (the mark alone on transparent, for the launch screen).
Run: python3 tools/gen_icon.py"""
import math
import os
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Niramaya", "Resources", "Assets.xcassets")
SS = 4  # supersampling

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


def leaf_mask(n, length):
    """A lens (two overlapping circles) of the given tip to tip length, turned so its tips point to the lower left and
    upper right. Drawn on a canvas twice as large and cropped, so nothing is clipped before the turn."""
    N = n * 2
    r = length * 0.68          # circle radius: bigger is slimmer
    d = math.sqrt(max(r * r - (length / 2) ** 2, 0))  # centre offset so the tips are exactly `length` apart
    cx = cy = N // 2
    a = Image.new("L", (N, N), 0)
    b = Image.new("L", (N, N), 0)
    ImageDraw.Draw(a).ellipse((cx - r - d, cy - r, cx + r - d, cy + r), fill=255)
    ImageDraw.Draw(b).ellipse((cx - r + d, cy - r, cx + r + d, cy + r), fill=255)
    m = ImageChops.multiply(a, b).rotate(-45, resample=Image.BICUBIC)
    return m.crop((n // 2, n // 2, n // 2 + n, n // 2 + n))


def mark(n, scale=0.66):
    """The mark alone, RGBA, n by n."""
    big = n * SS
    mask = leaf_mask(big, big * scale)
    fill = gradient((big, big), SOFT, GLOW)
    layer = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    layer.paste(fill, (0, 0), mask)
    # the brand ring and dot (the same mark as the wordmark's), in pine, at the leaf's centre
    ring = Image.new("L", (big, big), 0)
    rd = ImageDraw.Draw(ring)
    c = big // 2
    L = big * scale
    ro, ri, dot = L * 0.15, L * 0.105, L * 0.05
    rd.ellipse((c - ro, c - ro, c + ro, c + ro), fill=255)
    rd.ellipse((c - ri, c - ri, c + ri, c + ri), fill=0)
    rd.ellipse((c - dot, c - dot, c + dot, c + dot), fill=255)
    layer.paste(Image.new("RGBA", (big, big), STAGE + (255,)), (0, 0), ring)
    return layer.resize((n, n), Image.LANCZOS)


def icon(n=1024):
    big = n * SS
    bg = gradient((big, big), LIFT, STAGE).convert("RGBA")
    glow = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((big * 0.45, -big * 0.25, big * 1.25, big * 0.55), fill=GLOW + (70,))
    bg = Image.alpha_composite(bg, glow.filter(ImageFilter.GaussianBlur(big * 0.09)))
    bg = bg.resize((n, n), Image.LANCZOS)
    # a soft shadow under the leaf, then the leaf
    m = mark(n, 0.70)
    sh = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    sh.paste((0, 0, 0, 90), (0, 0), m.split()[3])
    sh = sh.filter(ImageFilter.GaussianBlur(n * 0.018))
    sh = ImageChops.offset(sh, 0, int(n * 0.014))
    out = Image.alpha_composite(Image.alpha_composite(bg, sh), m)
    return out.convert("RGB")  # no alpha channel: the App Store rejects an icon with one


def main():
    ic = os.path.join(ASSETS, "AppIcon.appiconset")
    icon().save(os.path.join(ic, "icon-1024.png"), optimize=True)
    lm = os.path.join(ASSETS, "LaunchMark.imageset")
    os.makedirs(lm, exist_ok=True)
    mark(360, 0.94).save(os.path.join(lm, "LaunchMark.png"), optimize=True)
    with open(os.path.join(lm, "Contents.json"), "w") as f:
        f.write('{ "images": [ { "idiom": "universal", "filename": "LaunchMark.png", "scale": "3x" } ], "info": { "version": 1, "author": "xcode" } }\n')
    print("wrote icon-1024.png and LaunchMark.png")


if __name__ == "__main__":
    main()
