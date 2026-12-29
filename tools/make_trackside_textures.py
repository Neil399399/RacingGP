#!/usr/bin/env python3
"""Build the trackside textures in assets/textures/trackside/ (needs Pillow and NumPy).

    python3 tools/make_trackside_textures.py LEAFSET009_DIR BARK012_DIR

The two folders are the unzipped 1K-JPG downloads of these ambientCG assets (CC0):
    https://ambientcg.com/view?id=LeafSet009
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
LEAF_SLIMNESS = 0.62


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


def load_leaves(folder: Path) -> list[Image.Image]:
    col = Image.open(next(folder.glob("*_Color.jpg"))).convert("RGB")
    op = Image.open(next(folder.glob("*_Opacity.jpg"))).convert("L")
    col.putalpha(op)
    w, h = col.size
    leaves = []
    for j in range(2):
        for i in range(3):
            c = col.crop((i * w // 3, j * h // 2, (i + 1) * w // 3, (j + 1) * h // 2))
            leaves.append(c.crop(c.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox()))
    return leaves


def shaded(leaf, height, gain, tint, angle) -> Image.Image:
    s = height / leaf.height
    leaf = leaf.resize((max(1, int(leaf.width * s * LEAF_SLIMNESS)), max(1, int(leaf.height * s))), Image.LANCZOS)
    px = np.asarray(leaf, np.float32).copy()
    px[..., :3] = np.clip(px[..., :3] * gain * np.array(tint), 0, 255)
    return Image.fromarray(px.astype(np.uint8), "RGBA").rotate(-math.degrees(angle) - 90, expand=True, resample=Image.BICUBIC)


def twig_path(rng, x, y, angle, length, steps=6):
    points = [(x, y)]
    bend = rng.uniform(-0.12, 0.12)
    for _ in range(steps):
        angle += bend + rng.uniform(-0.08, 0.08)
        x += math.cos(angle) * length / steps
        y += math.sin(angle) * length / steps
        points.append((x, y))
    return points


def leaf_cluster(leaves, rng, shoots, tint) -> Image.Image:
    s = 2
    size = CELL * s
    c = size / 2
    out = Image.new("RGBA", (size, size))
    d = ImageDraw.Draw(out)
    twigs = []
    for k in range(shoots):
        a = (k + rng.uniform(-0.3, 0.3)) * math.tau / shoots
        main = twig_path(rng, c, c, a, c * rng.uniform(0.5, 0.9))
        twigs.append((main, 7))
        for j in range(1, len(main) - 1):
            side = 1 if j % 2 else -1
            twigs.append((twig_path(rng, *main[j], a + side * rng.uniform(0.5, 1.0), c * rng.uniform(0.2, 0.4), 5), 4))
    spots = []
    for path, width in twigs:
        d.line(path, fill=(74, 58, 38, 255), width=width)
        for j, (p, q) in enumerate(zip(path, path[1:])):
            along = math.atan2(q[1] - p[1], q[0] - p[0])
            for side in (-1, 1):
                spots.append((q, along + side * rng.uniform(0.35, 0.95)))
        spots.append((path[-1], along))
    rng.shuffle(spots)
    for k, ((x, y), a) in enumerate(spots):
        height = rng.uniform(44, 70)
        gain = (0.62 + 0.42 * k / len(spots)) * rng.uniform(0.85, 1.12)
        leaf = shaded(rng.choice(leaves), height, gain, tint, a)
        x += math.cos(a) * height * 0.45
        y += math.sin(a) * height * 0.45
        out.alpha_composite(leaf, (int(np.clip(x - leaf.width / 2, 0, size - leaf.width)),
                                   int(np.clip(y - leaf.height / 2, 0, size - leaf.height))))
    return out.resize((CELL, CELL), Image.LANCZOS)


def conifer_branch(rng) -> Image.Image:
    """Branch with its root at the bottom centre and its tip at the top."""
    s = 2
    size = CELL * s
    out = Image.new("RGBA", (size, size))
    d = ImageDraw.Draw(out)

    def needles(path, length):
        for (x0, y0), (x1, y1) in zip(path, path[1:]):
            a = math.atan2(y1 - y0, x1 - x0)
            n = max(1, int(math.hypot(x1 - x0, y1 - y0) / 5))
            for k in range(n):
                x, y = x0 + (x1 - x0) * k / n, y0 + (y1 - y0) * k / n
                for side in (-1, 1):
                    b = a + side * rng.uniform(0.45, 0.95)
                    ln = length * rng.uniform(0.6, 1.15)
                    g = rng.uniform(0.62, 1.2)
                    d.line([(x, y), (x + math.cos(b) * ln, y + math.sin(b) * ln)], fill=(int(56 * g), int(84 * g), int(48 * g), 255), width=4)
        d.line(path, fill=(78, 60, 42, 255), width=5)

    top, bottom = 50, size - 4
    main = [(size / 2 + 14 * math.sin(k * 0.7), bottom + (top - bottom) * k / 12) for k in range(13)]
    count = 15
    for k in range(count):
        t = (k + rng.uniform(-0.25, 0.25)) / count
        y = bottom - (bottom - top) * (0.05 + 0.88 * max(t, 0.0))
        for side in (-1, 1):
            reach = size * 0.45 * (1 - t) ** 0.75 * (0.5 + 0.5 * min(1.0, t * 5)) * rng.uniform(0.68, 1.05) + 24
            angle = -math.pi / 2 + side * rng.uniform(0.95, 1.2)
            path = twig_path(rng, size / 2, y + rng.uniform(-12, 12), angle, reach, 5)
            needles(path, 28)
            for j in (2, 3, 4):
                if reach > size * 0.16:
                    for turn in (-0.6, 0.6):
                        needles(twig_path(rng, *path[j], angle + turn, reach * rng.uniform(0.14, 0.26), 2), 24)
    needles(main, 32)
    return out.resize((CELL, CELL), Image.LANCZOS)


def palm_frond(rng) -> Image.Image:
    """Frond with its root at the bottom centre and its tip at the top."""
    s = 2
    out = Image.new("RGBA", (CELL * s, CELL * s))
    d = ImageDraw.Draw(out)
    cx, h = CELL * s / 2, CELL * s
    for k in range(44):
        t = k / 44
        y = h * (0.92 - 0.88 * t)
        reach = h * 0.45 * math.sin(math.pi * (0.14 + 0.8 * t)) ** 0.7
        for side in (-1, 1):
            g = rng.uniform(0.7, 1.2)
            length = reach * rng.uniform(0.82, 1.05)
            tip = (cx + side * length, y - length * rng.uniform(0.32, 0.62))
            mid = ((cx + tip[0]) / 2, (y + tip[1]) / 2 - 8)
            d.polygon([(cx, y - 11), (mid[0], mid[1] - 13), tip, (mid[0], mid[1] + 13), (cx, y + 11)], fill=(int(88 * g), int(110 * g), int(50 * g), 255))
    d.line([(cx, h), (cx, h * 0.04)], fill=(136, 126, 74, 255), width=9)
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
    leaf_dir, bark_dir = Path(sys.argv[1]), Path(sys.argv[2])
    OUT.mkdir(parents=True, exist_ok=True)
    rng = random.Random(7)
    leaves = load_leaves(leaf_dir)
    foliage = Image.new("RGBA", (CELL * 2, CELL * 2))
    cells = [leaf_cluster(leaves, rng, 11, (0.8, 0.86, 0.76)), leaf_cluster(leaves, rng, 9, (0.62, 0.74, 0.62)),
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
