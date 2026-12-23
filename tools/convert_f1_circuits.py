#!/usr/bin/env python3
"""把 bacinger/f1-circuits（MIT）的 GeoJSON 轉成 Godot TrackDefinition 資源。

用法：
    curl -LO https://raw.githubusercontent.com/bacinger/f1-circuits/master/f1-circuits.geojson
    python3 tools/convert_f1_circuits.py f1-circuits.geojson

會寫入 resources/tracks/<id>.tres 與 resources/tracks/track_catalog.tres。
起終點線依 POLES 的真實桿位決定。改了起終點之後要重跑 tools/add_track_elevation.py，
因為高度剖面從起終點開始算。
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

# 桿位車輛停在發車格上的位置 (經度, 緯度)。
# 來源：2025 / 2026 年正賽第一圈起跑前的車輛定位（TracingInsights，Apache-2.0），
# 把排位賽的行車軌跡對齊到中心線後換算，兩年的結果相差 8 m 以內。
# 有些賽道的起跑線和計時用的終點線相隔 100~300 m（蒙札、鈴鹿等）；遊戲只有一條線，以起跑線為準。
POLES = {
    "au-1953": (144.969008, -37.850050),
    "cn-2004": (121.220647, 31.337296),
    "jp-1962": (136.540737, 34.842895),
    "bh-2002": (50.510565, 26.032532),
    "sa-2021": (39.104506, 21.632603),
    "us-2022": (-80.237507, 25.959169),
    "ca-1978": (-73.522746, 45.500203),
    "mc-1929": (7.421258, 43.735061),
    "es-1991": (2.261211, 41.570023),
    "at-1969": (14.765221, 47.220042),
    "gb-1948": (-1.022320, 52.069184),
    "be-1925": (5.965147, 50.444109),
    "hu-1986": (19.248425, 47.578900),
    "nl-1948": (4.541206, 52.389462),
    "it-1922": (9.281224, 45.618984),
    "es-2026": (-3.616223, 40.465267),
    "az-2016": (49.852968, 40.372598),
    "sg-2008": (103.864302, 1.290530),
    "us-2012": (-97.639778, 30.131846),
    "mx-1962": (-99.092736, 19.406015),
    "br-1940": (-46.699900, -23.703761),
    "us-2023": (-115.161858, 36.109303),
    "qa-2004": (51.449705, 25.489038),
    "ae-2009": (54.605242, 24.469942),
}
# 桿位車輛中心到起終點線的距離（公尺），和 scripts/track/track.gd 的 GRID_FIRST 一致
POLE_TO_LINE = 16.0
# 原始資料的點順序和行駛方向相反的賽道
REVERSED = {"sg-2008"}
# 改動 POLES 就加 1，遊戲才知道舊紀錄的分段和 Delta 軌跡不能再用
START_REVISION = 1
# 行駛方向改過的賽道，圈速紀錄另外存（見 TrackDefinition.record_id）
RECORD_IDS = {"sg-2008": "sg-2008-anticlockwise"}


def project(coords, points=None):
    """以 coords 的中心為原點，把經緯度換成公尺；points 不給就換算 coords 本身。"""
    lat0 = sum(c[1] for c in coords) / len(coords)
    lon0 = sum(c[0] for c in coords) / len(coords)
    kx = math.cos(math.radians(lat0)) * 111320.0
    ky = 110540.0
    # x = 東, y = 南（對應 Godot 的 +Z）
    return [((c[0] - lon0) * kx, -(c[1] - lat0) * ky) for c in points or coords]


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


def curve_point(pts, i, t):
    """第 i 點到下一點之間 t（0~1）處的位置，和遊戲的 TrackGeometry._build_curve() 用同一種曲線。"""
    n = len(pts)

    def tangent(k):
        p, q = pts[(k - 1) % n], pts[(k + 1) % n]
        d = math.dist(p, q)
        return (q[0] - p[0]) / d, (q[1] - p[1]) / d

    a, b = pts[i % n], pts[(i + 1) % n]
    ta, tb = tangent(i), tangent(i + 1)
    h = math.dist(a, b) / 3.0
    u = 1.0 - t
    return tuple(
        u ** 3 * a[k] + 3 * u * u * t * (a[k] + ta[k] * h) + 3 * u * t * t * (b[k] - tb[k] * h) + t ** 3 * b[k]
        for k in (0, 1))


def rotate_to_start(pts, pole):
    """把第 0 點換成起終點線：曲線上離桿位最近的地方，再往前 POLE_TO_LINE 公尺。"""
    fine = []  # (第幾段, 段內比例, 位置)，約每 0.5 m 一個
    for i in range(len(pts)):
        k = max(1, round(math.dist(pts[i], pts[(i + 1) % len(pts)]) / 0.5))
        fine += [(i, j / k, curve_point(pts, i, j / k)) for j in range(k)]
    at = min(range(len(fine)), key=lambda j: math.dist(fine[j][2], pole))
    left = POLE_TO_LINE
    while left > 0.0:
        after = (at + 1) % len(fine)
        left -= math.dist(fine[at][2], fine[after][2])
        at = after
    i, _, line = fine[at]
    rest = pts[i + 1:] + pts[: i + 1]
    return [line] + [q for q in rest if math.dist(q, line) > 6.0]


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
        if tid in REVERSED:
            pts.reverse()
        pts = rotate_to_start(pts, project(coords, [POLES[tid]])[0])
        flat = ", ".join(f"{x:.1f}, {y:.1f}" for x, y in pts)
        props = {
            "id": gd_str(tid),
            "display_name": gd_str(p["Name"]),
            "location": gd_str(p["Location"]),
            "country_code": gd_str(tid.split("-")[0].upper()),
            "official_length_m": f"{float(p.get('length', 0)):.1f}",
            "first_gp": str(p.get("firstgp", 0)),
            "points": f"PackedVector2Array({flat})",
            "start_revision": str(START_REVISION),
            "road_width": f"{width:.1f}",
            "style": str(theme),
            "night": "true" if night else "false",
            "env_seed": str(sum(map(ord, tid)) * 97),
        }
        if tid in RECORD_IDS:
            props["record_id"] = gd_str(RECORD_IDS[tid])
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
