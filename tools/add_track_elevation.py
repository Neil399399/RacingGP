#!/usr/bin/env python3
"""替每條真實賽道加上高低起伏（elevation 欄位）與真實的大角度傾斜彎（banking 欄位）。

高度來源：AWS Terrain Tiles（Mapzen terrarium，公開資料，綜合 SRTM / 3DEP / 各國 DEM），
沿賽道中心線每 ELEV_STEP 公尺取樣，再濾掉建築 / 樹木等雜訊並限制坡度。

用法：
    curl -LO https://raw.githubusercontent.com/bacinger/f1-circuits/master/f1-circuits.geojson
    python3 tools/add_track_elevation.py f1-circuits.geojson

只會改寫 resources/tracks/<id>.tres 的 elevation 和 banking，其他欄位（含手動調整的起終點）不動。
測試賽道 test_circuit 用程式產生的起伏。
資料來源標示見 resources/tracks/LICENSE-f1-circuits.md。
"""
import io
import json
import math
import os
import re
import statistics
import sys
import urllib.request

import convert_f1_circuits as conv

ZOOM = 14                # 約 7~9 m / 像素
ELEV_STEP = 10.0         # 取樣間距（公尺）
BRIDGE_WIDTH = 80.0      # 比這窄的凹陷視為橋
MAX_GRADE = 0.20         # 最大坡度 20%（Eau Rouge 約 18%）
# DEM 在高樓密集的填海地量到大樓屋頂，濾不乾淨；這些賽道實際上幾乎平坦，壓低起伏。
RELIEF_SCALE = {"sg-2008": 0.3}
# 立體交叉：DEM 量不到橋面，兩段路會變成平面交叉。這裡把指定的那一段（依行駛順序，
# 交叉點上「後」經過的那段）抬高成橋。鈴鹿：西直線（Spoon 之後）從 Degner 之後那段上方跨過。
BRIDGES = {"jp-1962": "later"}
BRIDGE_CLEARANCE = 8.0   # 橋面比下方路面高多少（公尺）
BRIDGE_RAMP = 170.0      # 從交叉點往兩邊多長內爬升 / 下降完（公尺）
# 真實的大角度傾斜彎（遊戲另外會替所有彎道自動加 0~3° 的小側傾）。
# (從起終點算起第幾個彎，-1 = 最後一個彎, 角度°)
BANKED = {
    "nl-1948": [(3, 19.0), (-1, 18.0)],   # Zandvoort：Hugenholtzbocht、Arie Luyendykbocht
}
BANK_RAMP = 40.0         # 側傾進出的漸變長度（公尺）
TILE_URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
CACHE = os.path.join(os.environ.get("TMPDIR", "/tmp"), "terrarium_cache")

_tiles = {}


def _tile(x, y):
    key = (x, y)
    if key in _tiles:
        return _tiles[key]
    from PIL import Image  # pip install pillow
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, f"{ZOOM}_{x}_{y}.png")
    if not os.path.exists(path):
        with urllib.request.urlopen(TILE_URL.format(z=ZOOM, x=x, y=y), timeout=30) as r:
            data = r.read()
        with open(path, "wb") as f:
            f.write(data)
    img = Image.open(path).convert("RGB")
    _tiles[key] = img.load()
    return _tiles[key]


def _height_px(px, py):
    tx, ty = int(px // 256), int(py // 256)
    pix = _tile(tx, ty)
    r, g, b = pix[int(px) % 256, int(py) % 256]
    return r * 256.0 + g + b / 256.0 - 32768.0


def dem_height(lon, lat):
    """雙線性內插的海拔（公尺）。"""
    n = 2 ** ZOOM
    px = (lon + 180.0) / 360.0 * n * 256.0 - 0.5
    lat_r = math.radians(lat)
    py = (1.0 - math.asinh(math.tan(lat_r)) / math.pi) / 2.0 * n * 256.0 - 0.5
    x0, y0 = math.floor(px), math.floor(py)
    fx, fy = px - x0, py - y0
    h00 = _height_px(x0, y0)
    h10 = _height_px(x0 + 1, y0)
    h01 = _height_px(x0, y0 + 1)
    h11 = _height_px(x0 + 1, y0 + 1)
    return (h00 * (1 - fx) + h10 * fx) * (1 - fy) + (h01 * (1 - fx) + h11 * fx) * fy


def _min_filter(h, radius):
    n = len(h)
    return [min(h[(i + k) % n] for k in range(-radius, radius + 1)) for i in range(n)]


def _max_filter(h, radius):
    n = len(h)
    return [max(h[(i + k) % n] for k in range(-radius, radius + 1)) for i in range(n)]


def _median_filter(h, radius):
    n = len(h)
    return [statistics.median(h[(i + k) % n] for k in range(-radius, radius + 1)) for i in range(n)]


def _gauss_filter(h, sigma):
    n = len(h)
    r = int(sigma * 3)
    w = [math.exp(-0.5 * (k / sigma) ** 2) for k in range(-r, r + 1)]
    sw = sum(w)
    return [sum(w[k + r] * h[(i + k) % n] for k in range(-r, r + 1)) / sw for i in range(n)]


def _limit_grade(h, step, max_grade):
    """限制相鄰樣本的坡度（閉合迴圈，來回各掃幾次）。"""
    n = len(h)
    d = step * max_grade
    h = list(h)
    for _ in range(200):
        changed = False
        for i in range(n):
            j = (i + 1) % n
            if h[j] - h[i] > d:
                m = (h[i] + h[j]) * 0.5
                h[i], h[j] = m - d * 0.5, m + d * 0.5
                changed = True
            elif h[i] - h[j] > d:
                m = (h[i] + h[j]) * 0.5
                h[i], h[j] = m + d * 0.5, m - d * 0.5
                changed = True
        if not changed:
            break
    return h


def smooth_profile(raw, step, open_width):
    # DEM 量到的是地表最高處：建築、樹冠、看台只會「往上凸」。
    # 先做形態學開運算（先取最小再取最大）去掉比 open_width 窄的凸起，再高斯平滑成可以開的路面。
    # 再做閉運算（先最大再最小）補平窄的凹陷：DEM 在橋下量到的是水面 / 下方道路。
    c = max(1, int(BRIDGE_WIDTH * 0.5 / step))
    h = _min_filter(_max_filter(raw, c), c)
    r = max(1, int(open_width * 0.5 / step))
    h = _max_filter(_min_filter(h, r), r)
    h = _median_filter(h, max(1, int(20.0 / step)))
    h = _gauss_filter(h, 30.0 / step)
    h = _limit_grade(h, step, MAX_GRADE)
    h = _gauss_filter(h, 15.0 / step)
    return h


def read_points(tres_path):
    text = open(tres_path, encoding="utf-8").read()
    m = re.search(r"points = PackedVector2Array\(([^)]*)\)", text)
    vals = [float(v) for v in m.group(1).split(",")]
    return [(vals[i], vals[i + 1]) for i in range(0, len(vals), 2)], text


def write_elevation(tres_path, text, heights):
    line = "elevation = PackedFloat32Array(" + ", ".join(f"{h:.2f}" for h in heights) + ")"
    if re.search(r"^elevation = .*$", text, flags=re.M):
        text = re.sub(r"^elevation = .*$", line, text, flags=re.M)
    else:
        text = re.sub(r"^(points = .*)$", lambda m: m.group(1) + "\n" + line, text, count=1, flags=re.M)
    with open(tres_path, "w", encoding="utf-8") as f:
        f.write(text)


def profile_for(coords, pts, open_width):
    """pts 是 .tres 裡的平面座標；用與轉換器相同的投影反推經緯度取樣。"""
    lat0 = sum(c[1] for c in coords) / len(coords)
    lon0 = sum(c[0] for c in coords) / len(coords)
    kx = math.cos(math.radians(lat0)) * 111320.0
    ky = 110540.0
    _, total = conv.resample(pts, 1.0)
    count = max(16, round(total / ELEV_STEP))
    step = total / count
    samples, _ = uniform_samples(pts, count)
    raw = [dem_height(x / kx + lon0, lat0 - y / ky) for x, y, _ in samples]
    h = smooth_profile(raw, step, open_width)
    return h, raw, step


def level_close_sections(h, pts, gap):
    """兩段賽道（沿線相隔很遠、平面上卻很近，例如巴庫城堡段旁的直線）彼此距離小於 gap 時，
    把兩邊高度拉成一樣，否則一段的路面 / 緩衝區會蓋到另一段上。"""
    n = len(h)
    rs, total = uniform_samples(pts, n)
    pairs = []
    cell = {}
    for i, (x, y, _) in enumerate(rs):
        cell.setdefault((int(x // gap), int(y // gap)), []).append(i)
    for i, (x, y, si) in enumerate(rs):
        cx, cy = int(x // gap), int(y // gap)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for j in cell.get((cx + dx, cy + dy), []):
                    if j <= i:
                        continue
                    along = abs(rs[j][2] - si)
                    if min(along, total - along) > 150.0 and math.dist((x, y), rs[j][:2]) < gap:
                        pairs.append((i, j))
    if not pairs:
        return h
    h = list(h)
    step = total / n
    for _ in range(12):
        for i, j in pairs:
            m = (h[i] + h[j]) * 0.5
            h[i] = h[j] = m
        h = _limit_grade(h, step, MAX_GRADE)
        h = _gauss_filter(h, 1.5)
    for i, j in pairs:
        m = (h[i] + h[j]) * 0.5
        h[i] = h[j] = m
    print(f"    {len(pairs)} 組樣本點兩段賽道太近，高度拉平")
    return h


def uniform_samples(pts, count):
    """沿閉合折線等距取 count 個點 [(x, y, s)]，與高度剖面的樣本一一對應。"""
    rs, total = conv.resample(pts, 1.0)
    step = total / count
    out = []
    k = 0
    for i in range(count):
        s = i * step
        while k + 1 < len(rs) and rs[k + 1][2] <= s:
            k += 1
        out.append((rs[k][0], rs[k][1], s))
    return out, total


def _crossings(pts):
    """平面中心線的自我交叉點，回傳 [(s_第一次經過, s_第二次經過)]（沿線距離，公尺）。"""
    n = len(pts)
    cum = [0.0]
    for i in range(n):
        cum.append(cum[-1] + math.dist(pts[i], pts[(i + 1) % n]))
    out = []
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        for j in range(i + 2, n):
            if i == 0 and j == n - 1:
                continue
            c, d = pts[j], pts[(j + 1) % n]
            den = (b[0] - a[0]) * (d[1] - c[1]) - (b[1] - a[1]) * (d[0] - c[0])
            if abs(den) < 1e-9:
                continue
            t = ((c[0] - a[0]) * (d[1] - c[1]) - (c[1] - a[1]) * (d[0] - c[0])) / den
            u = ((c[0] - a[0]) * (b[1] - a[1]) - (c[1] - a[1]) * (b[0] - a[0])) / den
            if 0.0 <= t < 1.0 and 0.0 <= u < 1.0:
                out.append((cum[i] + t * (cum[i + 1] - cum[i]), cum[j] + u * (cum[j + 1] - cum[j])))
    return out, cum[-1]


def add_bridges(h, pts, which):
    """在交叉點把其中一段抬高（餘弦形坡道），另一段維持原樣。"""
    crossings, total = _crossings(pts)
    n = len(h)
    step = total / n
    for s_first, s_second in crossings:
        s_up, s_down = (s_second, s_first) if which == "later" else (s_first, s_second)
        i_up, i_down = s_up / step, s_down / step
        # 橋面 = 下方路面 + 淨空，再減掉原本這段的高度 → 要加的量
        lift = h[int(i_down) % n] + BRIDGE_CLEARANCE - h[int(i_up) % n]
        r = BRIDGE_RAMP / step
        for k in range(int(i_up - r), int(i_up + r) + 1):
            w = 0.5 + 0.5 * math.cos(math.pi * (k - i_up) / r)
            h[k % n] += lift * w
        print(f"    立體交叉：{s_up:.0f} m 處的路段抬高 {lift:.1f} m 跨過 {s_down:.0f} m 處")
    return h


def find_corners(pts, count):
    """回傳 [(開始 s, 結束 s, 方向)]，依行駛順序；曲率半徑 < 150 m 的連續路段算一個彎。"""
    rs, total = uniform_samples(pts, count)
    n = len(rs)
    step = total / n

    def heading(i):
        p, q = rs[(i - 1) % n], rs[(i + 1) % n]
        return math.atan2(q[1] - p[1], q[0] - p[0])

    k = []
    for i in range(n):
        d = (heading(i + 1) - heading(i - 1) + math.pi) % (2 * math.pi) - math.pi
        k.append(d / (2 * step))
    k = _gauss_filter(k, 2)
    corners = []
    inside = False
    start = 0
    for i in range(n):
        on = abs(k[i]) > 1 / 150
        if inside and (not on or k[i] * k[start] < 0):
            inside = False
            corners.append((start * step, i * step, "R" if k[start] > 0 else "L"))
        if on and not inside:
            inside = True
            start = i
    return corners, total


def bank_profile(pts, count, spec):
    """各樣本點的側傾角度（°，朝彎內）；不在指定彎道的地方為 0。"""
    corners, total = find_corners(pts, count)
    step = total / count
    out = [0.0] * count
    for idx, deg in spec:
        s0, s1, d = corners[idx - 1] if idx > 0 else corners[idx]
        for i in range(count):
            s = i * step
            # 環狀距離：彎道區間內 = 1，前後 BANK_RAMP 內餘弦漸變
            if s0 <= s <= s1:
                w = 1.0
            else:
                gap = min((s0 - s) % total, (s - s1) % total)
                w = 0.5 + 0.5 * math.cos(math.pi * gap / BANK_RAMP) if gap < BANK_RAMP else 0.0
            out[i] = max(out[i], deg * w)
        print(f"    第 {idx} 個彎（{d}，{s0:.0f}~{s1:.0f} m）側傾 {deg:.0f}°")
    return out


def write_banking(tres_path, values):
    text = open(tres_path, encoding="utf-8").read()
    line = "banking = PackedFloat32Array(" + ", ".join(f"{v:.1f}" for v in values) + ")"
    if re.search(r"^banking = .*$", text, flags=re.M):
        text = re.sub(r"^banking = .*$", line, text, flags=re.M)
    else:
        text = re.sub(r"^(elevation = .*)$", lambda m: m.group(1) + "\n" + line, text, count=1, flags=re.M)
    with open(tres_path, "w", encoding="utf-8") as f:
        f.write(text)


def test_profile(tres_path):
    pts, text = read_points(tres_path)
    _, total = conv.resample(pts, 1.0)
    count = round(total / ELEV_STEP)
    h = []
    for i in range(count):
        t = i / count * math.tau
        h.append(6.0 * math.sin(t) + 3.0 * math.sin(3.0 * t + 1.0) - 3.0 * math.sin(1.0))
    h = [v - h[0] for v in h]
    write_elevation(tres_path, text, h)


def main(src):
    data = json.load(open(src, encoding="utf-8"))
    for feat in data["features"]:
        tid = feat["properties"]["id"]
        if tid not in conv.TRACKS:
            continue
        path = os.path.join(conv.OUT, f"{tid}.tres")
        if not os.path.exists(path):
            continue
        coords = feat["geometry"]["coordinates"]
        if coords[0] == coords[-1]:
            coords = coords[:-1]
        pts, text = read_points(path)
        # 街道賽兩旁都是建築，用更寬的窗濾掉
        open_width = 160.0 if conv.TRACKS[tid][0] == conv.CITY else 80.0
        h, raw, step = profile_for(coords, pts, open_width)
        h = [v * RELIEF_SCALE.get(tid, 1.0) for v in h]
        if tid in BRIDGES:
            h = add_bridges(h, pts, BRIDGES[tid])
        else:
            h = level_close_sections(h, pts, conv.TRACKS[tid][2] + 3.0)
        h = [v - h[0] for v in h]  # 起終點 = 0 m
        write_elevation(path, text, h)
        if tid in BANKED:
            write_banking(path, bank_profile(pts, len(h), BANKED[tid]))
        grades = [abs(h[(i + 1) % len(h)] - h[i]) / step for i in range(len(h))]
        print(f"{tid:8s} 原始 {min(raw):6.1f}~{max(raw):6.1f} m  →  高低差 {max(h) - min(h):5.1f} m, 最大坡度 {max(grades) * 100:4.1f}%")
    test_profile(os.path.join(conv.OUT, "test_circuit.tres"))


if __name__ == "__main__":
    sys.path.insert(0, os.path.dirname(__file__))
    main(sys.argv[1] if len(sys.argv) > 1 else "f1-circuits.geojson")
