#!/usr/bin/env python3
"""把 bacinger/f1-circuits（MIT）的 GeoJSON 轉成 Godot TrackDefinition 資源。

用法：
    curl -LO https://raw.githubusercontent.com/bacinger/f1-circuits/master/f1-circuits.geojson
    python3 tools/convert_f1_circuits.py f1-circuits.geojson

會寫入 resources/tracks/<id>.tres 與 resources/tracks/track_catalog.tres。
起終點線用「最長直線的 60% 位置」推估，可在 .tres 的 start_offset 手動微調。
"""
import json
import math
import os
import sys

OUT = os.path.join(os.path.dirname(__file__), "..", "resources", "tracks")

PARK, CITY, DESERT = 0, 1, 2
# id: (theme, night, road_width)   —— 2026 年賽曆
TRACKS = {
    "au-1953": (PARK, False, 13.0),
    "cn-2004": (PARK, False, 14.0),
    "jp-1962": (PARK, False, 12.0),
    "bh-2002": (DESERT, True, 14.0),
    "sa-2021": (CITY, True, 12.0),
    "us-2022": (CITY, False, 13.0),
    "ca-1978": (PARK, False, 12.0),
    "mc-1929": (CITY, False, 9.0),
    "es-1991": (PARK, False, 13.0),
    "at-1969": (PARK, False, 13.0),
    "gb-1948": (PARK, False, 14.0),
    "be-1925": (PARK, False, 12.0),
    "hu-1986": (PARK, False, 12.0),
    "nl-1948": (PARK, False, 11.0),
    "it-1922": (PARK, False, 13.0),
    "es-2026": (CITY, False, 12.0),
    "az-2016": (CITY, False, 11.0),
    "sg-2008": (CITY, True, 11.0),
    "us-2012": (PARK, False, 14.0),
    "mx-1962": (PARK, False, 13.0),
    "br-1940": (PARK, False, 12.0),
    "us-2023": (CITY, True, 13.0),
    "qa-2004": (DESERT, True, 13.0),
    "ae-2009": (DESERT, True, 14.0),
}


def project(coords):
    lat0 = sum(c[1] for c in coords) / len(coords)
    lon0 = sum(c[0] for c in coords) / len(coords)
    kx = math.cos(math.radians(lat0)) * 111320.0
    ky = 110540.0
    # x = 東, y = 南（對應 Godot 的 +Z）
    return [((c[0] - lon0) * kx, -(c[1] - lat0) * ky) for c in coords]


def resample(pts, step):
    """線性重新取樣（閉合）。回傳 [(x, y, s)]。"""
    out = []
    n = len(pts)
    s = 0.0
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        seg = math.dist(a, b)
        k = 0.0
        while k < seg:
            t = k / seg
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, s + k))
            k += step
        s += seg
    return out, s


def find_start(pts):
    step = 5.0
    rs, total = resample(pts, step)
    m = len(rs)
    win = 6  # ±30 m
    straight = []
    for i in range(m):
        p0, p1 = rs[(i - win) % m], rs[i]
        p2 = rs[(i + win) % m]
        h1 = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
        h2 = math.atan2(p2[1] - p1[1], p2[0] - p1[0])
        d = abs((h2 - h1 + math.pi) % (2 * math.pi) - math.pi)
        straight.append(d < math.radians(4.0))
    # 找最長的連續直線（環狀）
    best_len, best_start = 0, 0
    i = 0
    start_scan = straight.index(False) if False in straight else 0
    run, run_start = 0, None
    for k in range(m + 1):
        idx = (start_scan + k) % m
        if straight[idx] and k < m:
            if run == 0:
                run_start = idx
            run += 1
        else:
            if run > best_len:
                best_len, best_start = run, run_start
            run = 0
    s_start = rs[best_start][2] + best_len * step * 0.6
    return s_start % total


def rotate_to(pts, s_target):
    n = len(pts)
    s = 0.0
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        seg = math.dist(a, b)
        if s + seg >= s_target:
            t = (s_target - s) / seg
            p = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
            rest = pts[i + 1:] + pts[: i + 1]
            rest = [q for q in rest if math.dist(q, p) > 6.0]
            return [p] + rest
        s += seg
    return pts


def write_tres(path, props, script_rel="res://scripts/resources/track_definition.gd"):
    lines = [
        '[gd_resource type="Resource" script_class="TrackDefinition" load_steps=2 format=3]',
        "",
        f'[ext_resource type="Script" path="{script_rel}" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
    ]
    for k, v in props.items():
        lines.append(f"{k} = {v}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def gd_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main(src):
    data = json.load(open(src, encoding="utf-8"))
    os.makedirs(OUT, exist_ok=True)
    written = []
    for feat in data["features"]:
        p = feat["properties"]
        tid = p["id"]
        if tid not in TRACKS:
            continue
        theme, night, width = TRACKS[tid]
        coords = feat["geometry"]["coordinates"]
        if coords[0] == coords[-1]:
            coords = coords[:-1]
        pts = project(coords)
        pts = rotate_to(pts, find_start(pts))
        flat = ", ".join(f"{x:.1f}, {y:.1f}" for x, y in pts)
        props = {
            "id": gd_str(tid),
            "display_name": gd_str(p["Name"]),
            "location": gd_str(p["Location"]),
            "country_code": gd_str(tid.split("-")[0].upper()),
            "official_length_m": f"{float(p.get('length', 0)):.1f}",
            "first_gp": str(p.get("firstgp", 0)),
            "points": f"PackedVector2Array({flat})",
            "road_width": f"{width:.1f}",
            "style": str(theme),
            "night": "true" if night else "false",
            "env_seed": str(sum(map(ord, tid)) * 97),
        }
        fname = f"{tid}.tres"
        write_tres(os.path.join(OUT, fname), props)
        written.append((list(TRACKS).index(tid), fname))
        print(f"{tid:8s} {p['Name']}: {len(pts)} pts")
    written.sort()
    files = ["test_circuit.tres"] + [f for _, f in written]
    lines = [f'[gd_resource type="Resource" script_class="TrackCatalog" load_steps={len(files) + 2} format=3]', ""]
    lines.append('[ext_resource type="Script" path="res://scripts/resources/track_catalog.gd" id="s"]')
    for i, f in enumerate(files):
        lines.append(f'[ext_resource type="Resource" path="res://resources/tracks/{f}" id="t{i}"]')
    lines += ["", "[resource]", 'script = ExtResource("s")']
    lines.append("tracks = Array[Resource]([" + ", ".join(f'ExtResource("t{i}")' for i in range(len(files))) + "])")
    with open(os.path.join(OUT, "track_catalog.tres"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "f1-circuits.geojson")
