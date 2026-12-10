#!/usr/bin/env python3
"""Test patterns for the E1003's 16 greys (README.md), shown as they are with `console.py show`.

  python3 tools/calibration/make_grey_patterns.py   writes tools/calibration/patterns/grey-*.png

- grey-1-levels.png: the 16 levels (the gray16 deviceColor values in shared/presets.json)
  as numbered bands, on white: all 16 should be distinct. (Their `color` values are
  OpenDisplay's spectrophotometer readings: README.md.)
- grey-2-orientation.png: text in each corner and a ramp from black (left) to white
  (right), for checking that the picture isn't mirrored or upside down.
Needs Pillow.
"""
import json
import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = pathlib.Path(__file__).resolve().parent / "patterns"
W, H = 1872, 1404

presets = json.loads((ROOT / "shared/presets.json").read_text())
LEVELS = [
    int(c["deviceColor"][1:3], 16)
    for c in next(p for p in presets["palettes"] if p["id"] == "gray16")["colors"]
]
BLACK, WHITE = LEVELS[0], LEVELS[-1]

FONT = "/System/Library/Fonts/Supplemental/Arial.ttf"
try:
    small = ImageFont.truetype(FONT, 28)
    title = ImageFont.truetype(FONT, 44)
except OSError:
    small = title = ImageFont.load_default()


def canvas(text):
    img = Image.new("L", (W, H), WHITE)
    d = ImageDraw.Draw(img)
    d.fontmode = "1"  # no anti-aliasing: only the levels themselves
    d.rectangle([0, 0, W - 1, H - 1], outline=BLACK, width=6)  # the picture's edges
    d.text((30, 20), text, font=title, fill=BLACK)
    return img, d


def levels():
    img, d = canvas("E1003: the 16 greys (0 = black … 15 = white)")
    x0, y0, bw, bh = 56, 140, 110, 1100
    for i, v in enumerate(LEVELS):
        x = x0 + i * bw
        d.rectangle([x, y0, x + bw - 1, y0 + bh - 1], fill=v)
        label = str(i)
        tw = d.textlength(label, font=small)
        d.text((x + (bw - tw) / 2, y0 + bh + 20), label, font=small, fill=BLACK)
    d.rectangle([x0 - 3, y0 - 3, x0 + 16 * bw + 2, y0 + bh + 2], outline=BLACK, width=3)  # so white shows
    return img


def orientation():
    img, d = canvas("Top left")
    for text, x, y in [("Top right", W - 30, 20), ("Bottom left", 30, H - 70), ("Bottom right", W - 30, H - 70)]:
        tw = d.textlength(text, font=title) if x > W / 2 else 0
        d.text((x - tw, y), text, font=title, fill=BLACK)
    # A ramp through the levels, black on the left.
    x0, y0, rw, rh = 100, 500, W - 200, 400
    for x in range(rw):
        d.line([(x0 + x, y0), (x0 + x, y0 + rh)], fill=LEVELS[x * 16 // rw])
    d.rectangle([x0 - 3, y0 - 3, x0 + rw + 2, y0 + rh + 2], outline=BLACK, width=3)
    d.text((x0, y0 + rh + 20), "black", font=small, fill=BLACK)
    tw = d.textlength("white", font=small)
    d.text((x0 + rw - tw, y0 + rh + 20), "white", font=small, fill=BLACK)
    # An arrow pointing up, at the top.
    cx = W // 2
    d.polygon([(cx, 140), (cx - 60, 240), (cx + 60, 240)], fill=BLACK)
    d.rectangle([cx - 20, 240, cx + 20, 380], fill=BLACK)
    return img


def main():
    OUT.mkdir(exist_ok=True)
    for name, img in [("grey-1-levels.png", levels()), ("grey-2-orientation.png", orientation())]:
        img.save(OUT / name, optimize=True)
        print(OUT / name)


if __name__ == "__main__":
    main()
