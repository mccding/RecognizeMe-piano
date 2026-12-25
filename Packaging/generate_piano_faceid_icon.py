#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Generate 100% clean-room original macOS green squircle + white Face ID wireframe icons.

Outputs:
  1. RecognizeMe/Assets.xcassets/RecognizeMe.appiconset/ (16..1024 PNGs + Contents.json)
  2. RecognizeMeSettings/Icons/PianoFaceID.icns (multi-size PNG-in-ICNS container)

Uses pure Python standard library (math, struct, zlib) with analytical SDF anti-aliasing.
Zero third-party assets or dependencies.
"""

from __future__ import annotations

import json
import math
import pathlib
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
APPICONSET_DIR = ROOT / "RecognizeMe" / "Assets.xcassets" / "RecognizeMe.appiconset"
PREFPANE_ICNS = ROOT / "RecognizeMeSettings" / "Icons" / "PianoFaceID.icns"

# Apple macOS system green gradient (#34C759 -> #248A3D)
TOP_RGB = (0x34, 0xC7, 0x59)
BOTTOM_RGB = (0x24, 0x8A, 0x3D)


def clamp(x: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if x < lo else (hi if x > hi else x)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def sd_superellipse_box(px: float, py: float, half: float, radius: float, power: float = 4.2) -> float:
    """Smooth continuous-corner rounded square (macOS squircle approximation)."""
    ax = abs(px) - (half - radius)
    ay = abs(py) - (half - radius)
    qx = max(ax, 0.0)
    qy = max(ay, 0.0)
    if qx == 0.0 and qy == 0.0:
        return max(ax, ay) - radius
    corner = (qx ** power + qy ** power) ** (1.0 / power)
    return corner - radius


def sd_segment(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    pax, pay = px - ax, py - ay
    bax, bay = bx - ax, by - ay
    denom = bax * bax + bay * bay
    h = 0.0 if denom == 0.0 else clamp((pax * bax + pay * bay) / denom)
    dx = pax - bax * h
    dy = pay - bay * h
    return math.hypot(dx, dy)


def sd_arc(px: float, py: float, cx: float, cy: float, r: float, a0: float, a1: float) -> float:
    """Distance to circular arc from angle a0 to a1 (radians, 0=+x, pi/2=+y)."""
    vx, vy = px - cx, py - cy
    ang = math.atan2(vy, vx)
    # Normalize angle relative to mid-angle
    mid = 0.5 * (a0 + a1)
    span = 0.5 * abs(a1 - a0)
    diff = math.atan2(math.sin(ang - mid), math.cos(ang - mid))
    if abs(diff) <= span:
        return abs(math.hypot(vx, vy) - r)
    p0x, p0y = cx + r * math.cos(a0), cy + r * math.sin(a0)
    p1x, p1y = cx + r * math.cos(a1), cy + r * math.sin(a1)
    return min(math.hypot(px - p0x, py - p0y), math.hypot(px - p1x, py - p1y))


def sd_faceid_glyph(x: float, y: float) -> float:
    """Centered normalized Face ID wireframe SDF in [-0.5, 0.5]^2."""
    if abs(x) > 0.31 or abs(y) > 0.31:
        return 1.0
    stroke = 0.0175
    d = 1e9

    # Four corner brackets (outer radius 0.088, extent 0.242)
    b = 0.242
    br = 0.082
    arm = 0.062
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            ccx = sx * (b - br)
            ccy = sy * (b - br)
            if sx > 0 and sy > 0:
                a0, a1 = 0.0, math.pi * 0.5
            elif sx < 0 and sy > 0:
                a0, a1 = math.pi * 0.5, math.pi
            elif sx < 0 and sy < 0:
                a0, a1 = math.pi, math.pi * 1.5
            else:
                a0, a1 = math.pi * 1.5, math.pi * 2.0
            d = min(d, sd_arc(x, y, ccx, ccy, br, a0, a1))
            d = min(d, sd_segment(x, y, sx * (b - br), sy * b, sx * (b - br - arm), sy * b))
            d = min(d, sd_segment(x, y, sx * b, sy * (b - br), sx * b, sy * (b - br - arm)))

    # Eyes (crisp short vertical capsules)
    for sx in (-1.0, 1.0):
        d = min(d, sd_segment(x, y, sx * 0.095, -0.090, sx * 0.095, -0.036))

    # Nose bridge with gentle rounded L-tip
    d = min(d, sd_segment(x, y, 0.008, -0.072, 0.008, 0.024))
    d = min(d, sd_arc(x, y, -0.016, 0.024, 0.024, 0.0, math.pi * 0.52))

    # Balanced smile arc
    d = min(d, sd_arc(x, y, 0.0, -0.028, 0.162, math.pi * 0.28, math.pi * 0.72))

    return d - stroke


def sample_icon_pixel(nx: float, ny: float, aa: float, with_shadow: bool, half: float, corner_r: float) -> tuple[float, float, float, float]:
    gt = clamp((ny + half) / (2.0 * half))
    base_r = TOP_RGB[0] + (BOTTOM_RGB[0] - TOP_RGB[0]) * gt
    base_g = TOP_RGB[1] + (BOTTOM_RGB[1] - TOP_RGB[1]) * gt
    base_b = TOP_RGB[2] + (BOTTOM_RGB[2] - TOP_RGB[2]) * gt
    hl_base_y = (ny + 0.36) * 1.15

    d_box = sd_superellipse_box(nx, ny, half, corner_r, power=4.0)
    box_alpha = 1.0 - smoothstep(-aa, aa, d_box)

    shadow_alpha = 0.0
    if with_shadow and box_alpha < 1.0:
        d_sh = sd_superellipse_box(nx, ny - 0.012, half, corner_r, power=4.0)
        shadow_alpha = 0.16 * (1.0 - smoothstep(-0.008, 0.036, d_sh)) * (1.0 - box_alpha)

    if box_alpha <= 0.001 and shadow_alpha <= 0.001:
        return (0.0, 0.0, 0.0, 0.0)

    hl = max(0.0, 1.0 - math.hypot(nx * 1.05, hl_base_y) / 0.56)
    hl = hl * hl * 0.14
    r = min(255.0, base_r + (255.0 - base_r) * hl)
    g = min(255.0, base_g + (255.0 - base_g) * hl)
    b = min(255.0, base_b + (255.0 - base_b) * hl)

    if -0.014 < d_box < 0.0:
        rim = smoothstep(-0.014, -0.002, d_box) * clamp(0.65 - ny * 1.6) * 0.22
        r = r + (255.0 - r) * rim
        g = g + (255.0 - g) * rim
        b = b + (255.0 - b) * rim

    d_glyph = sd_faceid_glyph(nx, ny)
    glyph_alpha = 1.0 - smoothstep(-aa, aa, d_glyph)
    if glyph_alpha > 0.0:
        r = r + (255.0 - r) * glyph_alpha
        g = g + (255.0 - g) * glyph_alpha
        b = b + (255.0 - b) * glyph_alpha

    total_a = box_alpha + shadow_alpha
    if total_a <= 0.0:
        return (0.0, 0.0, 0.0, 0.0)
    w = box_alpha / total_a
    return (r * w, g * w, b * w, total_a)


def render_icon_rgba(size: int) -> bytes:
    """Render an RGBA image of size x size with native macOS 83% squircle margin & crisp edges."""
    out = bytearray(size * size * 4)
    # Standard macOS System Settings sidebar & AppIcon grid ratio (~82.4%–83% squircle with clean margin).
    half = 0.415
    corner_r = 0.186
    # Use crisp 2x2 supersampling for small sidebar sizes (16/32/64 px) so edges stay razor sharp.
    ss = 2 if size <= 64 else 1
    aa = (0.55 / (size * ss)) if size <= 64 else max(0.65 / size, 0.002)
    with_shadow = size >= 32
    inv_s = 1.0 / size
    offsets = ((0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)) if ss == 2 else ((0.5, 0.5),)
    inv_n = 1.0 / len(offsets)

    pos = 0
    for iy in range(size):
        for ix in range(size):
            sr = sg = sb = sa = 0.0
            for ox, oy in offsets:
                nx = (ix + ox) * inv_s - 0.5
                ny = (iy + oy) * inv_s - 0.5
                pr, pg, pb, pa = sample_icon_pixel(nx, ny, aa, with_shadow, half, corner_r)
                sr += pr * pa
                sg += pg * pa
                sb += pb * pa
                sa += pa
            avg_a = sa * inv_n
            if avg_a > 0.001:
                out[pos] = int(clamp(sr / sa, 0.0, 255.0) + 0.5)
                out[pos + 1] = int(clamp(sg / sa, 0.0, 255.0) + 0.5)
                out[pos + 2] = int(clamp(sb / sa, 0.0, 255.0) + 0.5)
                out[pos + 3] = int(clamp(avg_a * 255.0, 0.0, 255.0) + 0.5)
            pos += 4

    return bytes(out)


def encode_png(size: int, rgba: bytes) -> bytes:
    def chunk(ctype: bytes, payload: bytes) -> bytes:
        crc = zlib.crc32(ctype + payload) & 0xFFFFFFFF
        return struct.pack(">I", len(payload)) + ctype + payload + struct.pack(">I", crc)

    raw_rows = bytearray()
    stride = size * 4
    for y in range(size):
        raw_rows.append(0)  # filter type 0 (None)
        raw_rows.extend(rgba[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw_rows), level=9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def write_icns(chunks: list[tuple[bytes, bytes]], dest: pathlib.Path) -> None:
    body = b"".join(ostype + struct.pack(">I", len(data) + 8) + data for ostype, data in chunks)
    header = b"icns" + struct.pack(">I", len(body) + 8)
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(header + body)


def main() -> None:
    APPICONSET_DIR.mkdir(parents=True, exist_ok=True)
    sizes = [16, 32, 64, 128, 256, 512, 1024]
    png_by_size: dict[int, bytes] = {}
    for sz in sizes:
        rgba = render_icon_rgba(sz)
        png = encode_png(sz, rgba)
        png_by_size[sz] = png
        (APPICONSET_DIR / f"icon_{sz}x{sz}.png").write_bytes(png)

    images = [
        {"filename": "icon_16x16.png", "idiom": "mac", "scale": "1x", "size": "16x16"},
        {"filename": "icon_32x32.png", "idiom": "mac", "scale": "2x", "size": "16x16"},
        {"filename": "icon_32x32.png", "idiom": "mac", "scale": "1x", "size": "32x32"},
        {"filename": "icon_64x64.png", "idiom": "mac", "scale": "2x", "size": "32x32"},
        {"filename": "icon_128x128.png", "idiom": "mac", "scale": "1x", "size": "128x128"},
        {"filename": "icon_256x256.png", "idiom": "mac", "scale": "2x", "size": "128x128"},
        {"filename": "icon_256x256.png", "idiom": "mac", "scale": "1x", "size": "256x256"},
        {"filename": "icon_512x512.png", "idiom": "mac", "scale": "2x", "size": "256x256"},
        {"filename": "icon_512x512.png", "idiom": "mac", "scale": "1x", "size": "512x512"},
        {"filename": "icon_1024x1024.png", "idiom": "mac", "scale": "2x", "size": "512x512"},
    ]
    contents = {"images": images, "info": {"author": "xcode", "version": 1}}
    (APPICONSET_DIR / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n", encoding="utf-8")

    # Standard PNG-backed Apple ICNS chunk types
    icns_chunks = [
        (b"icp4", png_by_size[16]),
        (b"icp5", png_by_size[32]),
        (b"icp6", png_by_size[64]),
        (b"ic07", png_by_size[128]),
        (b"ic08", png_by_size[256]),
        (b"ic09", png_by_size[512]),
        (b"ic10", png_by_size[1024]),
        (b"ic11", png_by_size[32]),   # 16@2x
        (b"ic12", png_by_size[64]),   # 32@2x
        (b"ic13", png_by_size[256]),  # 128@2x
        (b"ic14", png_by_size[512]),  # 256@2x
    ]
    write_icns(icns_chunks, PREFPANE_ICNS)
    print(f"Generated appiconset ({len(sizes)} PNGs) and {PREFPANE_ICNS.relative_to(ROOT)} ({PREFPANE_ICNS.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
