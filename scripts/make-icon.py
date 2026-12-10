#!/usr/bin/env python3
"""Generate the AirMov app icon (AppIcon.icns + 1024 px PNG).

Usage: python3 scripts/make-icon.py
"""

from __future__ import annotations

import math
import os
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESOURCES = os.path.join(ROOT, "Resources")
ICONSET = os.path.join(ROOT, ".build", "AppIcon.iconset")

SUPERSAMPLE = 4
BASE = 1024
SIZE = BASE * SUPERSAMPLE


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def gradient(size: int, top: tuple[int, int, int], bottom: tuple[int, int, int]) -> Image.Image:
    column = Image.new("RGB", (1, size))
    pixels = column.load()
    for y in range(size):
        t = y / max(1, size - 1)
        pixels[0, y] = (
            int(lerp(top[0], bottom[0], t)),
            int(lerp(top[1], bottom[1], t)),
            int(lerp(top[2], bottom[2], t)),
        )
    return column.resize((size, size))


def squircle_mask(size: int, margin_ratio: float, radius_ratio: float) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    margin = int(size * margin_ratio)
    radius = int(size * radius_ratio)
    draw.rounded_rectangle([margin, margin, size - margin, size - margin], radius=radius, fill=255)
    return mask


def radial_glow(size: int, center: tuple[float, float], radius: float, colour: tuple[int, int, int], peak: int) -> Image.Image:
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    steps = 48
    for i in range(steps, 0, -1):
        t = i / steps
        r = radius * t
        alpha = int(peak * (1 - t) ** 2.2)
        draw.ellipse(
            [center[0] - r, center[1] - r, center[0] + r, center[1] + r],
            fill=(colour[0], colour[1], colour[2], alpha),
        )
    return layer.filter(ImageFilter.GaussianBlur(radius * 0.06))


def build() -> Image.Image:
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    mask = squircle_mask(SIZE, margin_ratio=0.052, radius_ratio=0.2237)

    background = gradient(SIZE, (44, 50, 82), (16, 18, 34)).convert("RGBA")

    # Soft top highlight.
    highlight = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    hd = ImageDraw.Draw(highlight)
    hd.ellipse(
        [SIZE * 0.02, -SIZE * 0.42, SIZE * 0.98, SIZE * 0.42],
        fill=(255, 255, 255, 26),
    )
    highlight = highlight.filter(ImageFilter.GaussianBlur(SIZE * 0.03))
    background = Image.alpha_composite(background, highlight)
    img.paste(background, (0, 0), mask)

    draw = ImageDraw.Draw(img)

    # Screen frame.
    frame = [SIZE * 0.205, SIZE * 0.235, SIZE * 0.795, SIZE * 0.625]
    draw.rounded_rectangle(
        frame,
        radius=SIZE * 0.045,
        outline=(255, 255, 255, 240),
        width=int(SIZE * 0.027),
    )

    # Record dot with glow.
    cx, cy = SIZE * 0.5, SIZE * 0.43
    radius = SIZE * 0.105
    glow = radial_glow(SIZE, (cx, cy), radius * 2.6, (255, 74, 84), 120)
    img.alpha_composite(glow)
    draw = ImageDraw.Draw(img)
    draw.ellipse([cx - radius, cy - radius, cx + radius, cy + radius], fill=(255, 69, 78, 255))

    # Audio waveform under the frame.
    bars = [0.55, 0.95, 0.72, 1.0, 0.62]
    bar_width = SIZE * 0.052
    gap = SIZE * 0.032
    total = len(bars) * bar_width + (len(bars) - 1) * gap
    start_x = (SIZE - total) / 2
    base_y = SIZE * 0.735
    max_height = SIZE * 0.115
    for index, scale in enumerate(bars):
        x = start_x + index * (bar_width + gap)
        height = max_height * scale
        draw.rounded_rectangle(
            [x, base_y + (max_height - height) / 2, x + bar_width, base_y + (max_height + height) / 2],
            radius=bar_width / 2,
            fill=(255, 255, 255, 220),
        )

    return img.resize((BASE, BASE), Image.LANCZOS)


def main() -> int:
    os.makedirs(RESOURCES, exist_ok=True)
    master = build()
    png_path = os.path.join(RESOURCES, "AppIcon-1024.png")
    master.save(png_path)

    if os.path.isdir(ICONSET):
        shutil.rmtree(ICONSET)
    os.makedirs(ICONSET)

    variants = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    for name, size in variants:
        master.resize((size, size), Image.LANCZOS).save(os.path.join(ICONSET, name))

    icns_path = os.path.join(RESOURCES, "AppIcon.icns")
    result = subprocess.run(["iconutil", "-c", "icns", ICONSET, "-o", icns_path], capture_output=True, text=True)
    if result.returncode != 0:
        print(result.stderr, file=sys.stderr)
        return result.returncode

    print(f"Wrote {icns_path}")
    print(f"Wrote {png_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
