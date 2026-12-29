#!/usr/bin/env python3
"""Build the trackside textures in assets/textures/trackside/ (needs Pillow and NumPy).

    python3 tools/make_trackside_textures.py BARK012_DIR

The folder is the unzipped 1K-JPG download of this ambientCG asset (CC0):
    https://ambientcg.com/view?id=Bark012

- foliage.png    2x2 cells: leaf cluster, darker leaf cluster, conifer branch, palm frond
- ad_boards.png  2 columns of 8:1 boards; brands are fictional, circuit names come from
                 AD_TEXTS in scripts/track/trackside_kit.gd. The last cell holds square signs.
- chainlink.png  tileable fence mesh
- bark.jpg       bark colour
"""
import math
import random
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/textures/trackside"
FONT = str(ROOT / "tools/fonts/Saira-ExtraBoldItalic.ttf")
CELL = 512


def bleed(img: Image.Image) -> Image.Image:
    """Spread leaf colours into the transparent area so mipmaps get no dark fringe."""
    alpha = img.getchannel("A")
    acc = img.copy()
    for r in (2, 6, 18, 50):
        acc = Image.alpha_composite(premult_blur(img, r), acc)
    rgb = Image.alpha_composite(Image.new("RGBA", img.size, (52, 74, 28, 255)), acc)
    rgb.putalpha(alpha)
    return rgb


def premult_blur(img: Image.Image, r: int) -> Image.Image:
    a = np.asarray(img, np.float32) / 255.0
    pre = np.dstack([a[..., :3] * a[..., 3:], a[..., 3]])
    chans = [Image.fromarray((pre[..., i] * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r)) for i in range(4)]
    b = np.dstack([np.asarray(c, np.float32) for c in chans])
    al = np.maximum(b[..., 3:], 1.0)
    rgb = np.clip(b[..., :3] / al * 255.0, 0, 255)
    return Image.fromarray(np.dstack([rgb, np.where(b[..., 3] > 2, 255, 0)]).astype(np.uint8), "RGBA")


def leaf_cluster(seed, tone) -> Image.Image:
    """Twigs with narrow leaves that leave gaps between them. Leaves drawn later lie on top and are brighter."""
    rng = np.random.default_rng(seed)
    s = 2
    size = CELL * s
    c = size / 2
    tone = np.array(tone)
    out = Image.new("RGBA", (size, size))
    d = ImageDraw.Draw(out)
    direction = lambda h: np.array([math.cos(h), math.sin(h)])
    twigs = []
    for k in range(17):
        heading = k * 2.39996 + rng.uniform(-0.3, 0.3)
        length = size * rng.uniform(0.30, 0.47)
        p = np.array([c, c])
        h = heading
        for step in range(9):
            q = p + direction(h) * length / 9
            twigs.append((p, q, h))
            if step > 1 and rng.random() < 0.75:
                h2 = h + rng.choice([-1, 1]) * rng.uniform(0.5, 1.0)
                e = q + direction(h2) * length * rng.uniform(0.12, 0.3)
                m = (q + e) / 2
                twigs += [(q, m, h2), (m, e, h2)]
            p = q
            h += rng.uniform(-0.25, 0.25)
    leaves = []
    for p, q, h in twigs:
        d.line([*p, *q], fill=(62, 50, 38, 255), width=3)
        for _ in range(9):
            t = rng.random()
            leaves.append((rng.random(), p + (q - p) * t, h + rng.choice([-1, 1]) * rng.uniform(0.3, 1.3)))
    leaves.sort(key=lambda leaf: leaf[0])
    for z, p, h in leaves:
        length = rng.uniform(15, 25) * s
        w = length * rng.uniform(0.17, 0.26)
        u = direction(h)
        v = np.array([-u[1], u[0]])
        tip = p + u * length
        if (np.abs(tip - c) > c - 6).any():
            continue
        col = tone * ((0.42 + 0.62 * z) * rng.uniform(0.85, 1.12)) + np.array([14, 5, -3]) * rng.uniform(0, 1)
        outline = [p, p + u * length * 0.3 + v * w, p + u * length * 0.65 + v * w * 0.8, tip,
                   p + u * length * 0.65 - v * w * 0.8, p + u * length * 0.3 - v * w]
        d.polygon([tuple(x) for x in outline], fill=(*np.clip(col, 0, 255).astype(int), 255))
        d.line([tuple(p), tuple(tip)], fill=(*np.clip(col * 1.18, 0, 255).astype(int), 255), width=s)
    return out.resize((CELL, CELL), Image.LANCZOS)


def conifer_branch(rng) -> Image.Image:
    """Branch with its root at the bottom centre and its tip at the top."""
    s = 2
    out = Image.new("RGBA", (CELL * s, CELL * s))
    d = ImageDraw.Draw(out)

    def needles(x0, y0, x1, y1, length):
        n = int(math.hypot(x1 - x0, y1 - y0) / 5)
        a = math.atan2(y1 - y0, x1 - x0)
        for k in range(n):
            t = k / max(n, 1)
            x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
            for side in (-1, 1):
                b = a + side * rng.uniform(0.6, 1.0)
                ln = length * rng.uniform(0.7, 1.1)
                g = rng.uniform(0.7, 1.15)
                d.line([(x, y), (x + math.cos(b) * ln, y + math.sin(b) * ln)], fill=(int(52 * g), int(84 * g), int(44 * g), 255), width=6)
        d.line([(x0, y0), (x1, y1)], fill=(72, 56, 38, 255), width=6)

    cx, top, bottom = CELL * s / 2, 40, CELL * s - 4
    for k in range(13):
        t = k / 13
        y = bottom - (bottom - top) * (0.05 + 0.9 * t)
        reach = CELL * s * 0.46 * (1 - t) ** 0.8 * (0.55 + 0.45 * min(1, t * 6)) + 30
        for side in (-1, 1):
            needles(cx, y, cx + side * reach, y - reach * 0.55, 46)
    needles(cx, bottom, cx, top, 46)
    return out.resize((CELL, CELL), Image.LANCZOS)


def palm_frond(rng) -> Image.Image:
    """Frond with its root at the bottom centre and its tip at the top."""
    s = 2
    out = Image.new("RGBA", (CELL * s, CELL * s))
    d = ImageDraw.Draw(out)
    cx, h = CELL * s / 2, CELL * s
    for k in range(46):
        t = k / 46
        y = h * (0.94 - 0.9 * t)
        reach = CELL * s * 0.44 * math.sin(math.pi * (0.12 + 0.84 * t)) ** 0.7
        for side in (-1, 1):
            g = rng.uniform(0.75, 1.15)
            tip = (cx + side * reach, y - reach * 0.45 + rng.uniform(-8, 8))
            d.polygon([(cx, y - 7), (cx, y + 7), ((cx + tip[0]) / 2, (y + tip[1]) / 2 + 9), tip], fill=(int(84 * g), int(112 * g), int(46 * g), 255))
    d.line([(cx, h), (cx, h * 0.04)], fill=(140, 130, 70, 255), width=10)
    return out.resize((CELL, CELL), Image.LANCZOS)


# (background, text, accent) — boards cycle through these
SCHEMES = [
    ((16, 18, 24), (200, 255, 40), (0, 210, 230)),
    ((240, 240, 238), (200, 24, 32), (20, 22, 28)),
    ((18, 62, 150), (245, 245, 245), (250, 190, 20)),
    ((190, 20, 28), (250, 250, 250), (20, 22, 28)),
    ((250, 190, 20), (20, 22, 28), (190, 20, 28)),
    ((8, 96, 70), (245, 245, 240), (250, 190, 20)),
]


def fit_font(text, max_w, max_h) -> ImageFont.FreeTypeFont:
    size = max_h
    while size > 8:
        f = ImageFont.truetype(FONT, size)
        b = f.getbbox(text)
        if b[2] - b[0] <= max_w and b[3] - b[1] <= max_h:
            return f
        size -= 2
    return ImageFont.truetype(FONT, 8)


def ad_boards(texts) -> Image.Image:
    w, h = 1024, 128
    rows = math.ceil((len(texts) + 1) / 2)
    out = Image.new("RGB", (w * 2, h * rows), (30, 30, 34))
    d = ImageDraw.Draw(out)
    for k, text in enumerate(texts):
        x, y = (k % 2) * w, (k // 2) * h
        bg, fg, acc = SCHEMES[k % len(SCHEMES)]
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=bg)
        for e in (0, w - 72):  # slanted accent stripes at both ends
            for q, c in enumerate((acc, fg)):
                o = x + e + q * 26
                d.polygon([(o + 24, y), (o + 42, y), (o + 18, y + h - 1), (o, y + h - 1)], fill=c)
        d.text((x + w / 2, y + h / 2), text, font=fit_font(text, w - 220, 84), fill=fg, anchor="mm")
    # last cell: square signs (braking distances, mode boards); order = TracksideKit.sign_uv
    x0, y0 = ((rows * 2 - 1) % 2) * w, (rows - 1) * h
    for i, text in enumerate(("150", "100", "50")):
        x = x0 + i * h
        d.rectangle([x, y0, x + h - 1, y0 + h - 1], fill=(245, 245, 245))
        d.rectangle([x, y0 + h - 18, x + h - 1, y0 + h - 1], fill=(200, 24, 32))
        d.text((x + h / 2, y0 + h / 2 - 8), text, font=fit_font(text, h - 22, 70), fill=(16, 18, 24), anchor="mm")
    # 2026 mode boards: straight mode, overtake detection point, overtake activation point
    for i, (text, note, bg, fg) in enumerate((
        ("SM", "", (0, 98, 200), (250, 250, 250)),
        ("OT", "DETECTION", (20, 22, 28), (255, 122, 26)),
        ("OT", "ACTIVATION", (255, 122, 26), (20, 22, 28)),
    ), start=3):
        x = x0 + i * h
        d.rectangle([x, y0, x + h - 1, y0 + h - 1], fill=bg)
        d.rectangle([x + 5, y0 + 5, x + h - 6, y0 + h - 6], outline=fg, width=4)
        d.text((x + h / 2, y0 + h / 2 - (10 if note else 0)), text, font=fit_font(text, h - 32, 58), fill=fg, anchor="mm")
        if note:
            d.text((x + h / 2, y0 + h - 25), note, font=fit_font(note, h - 24, 18), fill=fg, anchor="mm")
    return out


def chainlink() -> Image.Image:
    n, s = 128, 4
    big = Image.new("L", (n * s * 3, n * s * 3))
    d = ImageDraw.Draw(big)
    m = n * s
    for k in range(-3, 7):
        d.line([(k * m, 0), (k * m + 3 * m, 3 * m)], fill=255, width=9 * s)
        d.line([(k * m, 3 * m), (k * m + 3 * m, 0)], fill=255, width=9 * s)
    a = big.crop((m, m, 2 * m, 2 * m)).resize((n, n), Image.LANCZOS)
    out = Image.new("RGBA", (n, n), (104, 108, 112, 0))
    out.putalpha(a)
    return out


def main() -> None:
    bark_dir = Path(sys.argv[1])
    OUT.mkdir(parents=True, exist_ok=True)
    rng = random.Random(7)
    foliage = Image.new("RGBA", (CELL * 2, CELL * 2))
    cells = [leaf_cluster(3, (104, 122, 58)), leaf_cluster(8, (74, 98, 50)),
             conifer_branch(rng), palm_frond(rng)]
    for i, c in enumerate(cells):
        foliage.paste(bleed(c), ((i % 2) * CELL, (i // 2) * CELL))
    foliage.save(OUT / "foliage.png")

    src = (ROOT / "scripts/track/trackside_kit.gd").read_text(encoding="utf-8")
    block = re.search(r"const AD_TEXTS[^=]*= \[(.*?)\]", src, re.S).group(1)
    ad_boards(re.findall(r'"([^"]+)"', block)).save(OUT / "ad_boards.png")
    chainlink().save(OUT / "chainlink.png")
    Image.open(next(bark_dir.glob("*_Color.jpg"))).convert("RGB").resize((512, 512), Image.LANCZOS).save(OUT / "bark.jpg", quality=88)


if __name__ == "__main__":
    main()
