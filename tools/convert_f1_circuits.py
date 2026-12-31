#!/usr/bin/env python3
"""把 bacinger/f1-circuits（MIT）的 GeoJSON 轉成 Godot TrackDefinition 資源。

用法：
    curl -LO https://raw.githubusercontent.com/bacinger/f1-circuits/master/f1-circuits.geojson
    python3 tools/convert_f1_circuits.py f1-circuits.geojson

會寫入 resources/tracks/<id>.tres 與 resources/tracks/track_catalog.tres。
檔案已經存在時，這支工具不產生的欄位（elevation、banking、手動調的 start_offset 等）會原樣保留。
起終點線依 POLES 的真實桿位決定。中心線或起終點變了，舊的高度就對不上位置，
最後會提醒要重跑 tools/add_track_elevation.py。
"""
import json
import math
import os
import re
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

# 原始資料在急彎只有寥寥幾點，連成曲線後彎心可能折得比真實的彎急很多：路面內側會擠在一起甚至翻摺，
# 在坡上就變成一個突起。街道賽的牆貼著路，彎心半徑比牆到中心線的距離還小時，內側的牆也會斷開、露出牆頭。
# 這裡把指定的彎換成圓弧：(彎心的 (經度, 緯度), 半徑, 接點)。
# 圓弧的兩端接在彎心前後「接點」公尺處的切線上；連續彎要取短一點，不能碰到下一個彎。
# 半徑和接點要讓中心線幾乎不動，跑的時候會印出最多移動幾公尺。註解是遊戲裡的彎號。
ROUNDED = {
    "au-1953": [((144.978593, -37.853134), 12.0, 17.0)],    # 21
    "mc-1929": [
        ((7.429336, 43.740881), 18.0, 26.0),                # 12
        ((7.430322, 43.741062), 14.0, 17.0),                # 13
        ((7.425408, 43.737031), 10.0, 18.0),                # 16
        ((7.422220, 43.733935), 10.0, 8.0),                 # 23
        ((7.422425, 43.732446), 15.0, 8.0),                 # 26
    ],
    "at-1969": [((14.754082, 47.226228), 14.0, 40.0)],      # 2（官方 Turn 3，Remus）
    "us-2012": [
        ((-97.624472, 30.139375), 18.0, 35.0),              # 12
        ((-97.637686, 30.136597), 14.0, 29.0),              # 18
        ((-97.643463, 30.134421), 18.0, 23.0),              # 24
    ],
    "mx-1962": [
        ((-99.083488, 19.403962), 18.0, 38.0),              # 2
        ((-99.086867, 19.397158), 13.0, 11.0),              # 6
    ],
    "az-2016": [
        ((49.853602, 40.376134), 18.0, 44.0),               # 2
        ((49.845087, 40.371103), 17.0, 44.0),               # 4
        ((49.838174, 40.367071), 16.0, 40.0),               # 7
        ((49.837345, 40.368726), 12.0, 18.0),               # 8
        ((49.837091, 40.368716), 13.0, 13.0),               # 9
        ((49.835893, 40.369447), 18.0, 32.0),               # 12
        ((49.831051, 40.364003), 15.0, 14.0),               # 16
    ],
    "sg-2008": [
        ((103.855903, 1.293099), 15.0, 24.0),               # 7
        ((103.854936, 1.291461), 10.0, 22.0),               # 8
        ((103.852458, 1.288459), 10.0, 14.0),               # 12
        ((103.853620, 1.286581), 16.0, 14.0),               # 15
        ((103.854866, 1.291033), 17.0, 12.0),               # 16
        ((103.861177, 1.289543), 11.0, 16.0),               # 18
    ],
    "us-2022": [
        ((-80.235306, 25.957929), 17.0, 20.0),              # 1
        ((-80.230625, 25.957314), 17.0, 18.0),              # 12
        ((-80.229770, 25.959132), 11.0, 12.0),              # 15
        ((-80.229979, 25.959230), 15.0, 18.0),              # 16
        ((-80.242975, 25.960539), 18.0, 28.0),              # 18
    ],
    "us-2023": [
        ((-115.160122, 36.120788), 15.0, 26.0),             # 9
        ((-115.169478, 36.125487), 17.0, 20.0),             # 17
        ((-115.173180, 36.108567), 16.0, 26.0),             # 19
    ],
    "sa-2021": [
        ((39.103708, 21.634763), 15.0, 30.0),               # 1
        ((39.103247, 21.634727), 19.0, 20.0),               # 2
    ],
    "es-2026": [
        ((-3.619221, 40.464835), 14.0, 28.0),               # 1
        ((-3.619275, 40.464400), 14.0, 30.0),               # 2
        ((-3.624001, 40.471671), 11.0, 14.0),               # 5
        ((-3.624226, 40.471803), 14.0, 16.0),               # 6
        ((-3.625347, 40.474765), 11.0, 22.0),               # 10
        ((-3.619377, 40.473230), 15.0, 42.0),               # 25
        ((-3.612777, 40.468589), 14.0, 30.0),               # 30
    ],
}
ROUND_STEP = 5.0         # 圓弧上的點距（公尺）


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


def round_corner(pts, apex, radius, join):
    """把 apex 處的彎換成半徑 radius 的圓弧，兩端接在彎前彎後 join 公尺處的切線上。"""
    n = len(pts)
    fine = []  # (屬於第幾點之後, 位置)，約每 1 m 一個
    for i in range(n):
        k = max(1, round(math.dist(pts[i], pts[(i + 1) % n])))
        fine += [(i, curve_point(pts, i, j / k)) for j in range(k)]
    mid = min(range(len(fine)), key=lambda i: math.dist(fine[i][1], apex))
    reach = int(join)

    def tangent(i):
        (_, p), (_, q) = fine[i % len(fine)], fine[(i + 1) % len(fine)]
        d = math.dist(p, q)
        return p, ((q[0] - p[0]) / d, (q[1] - p[1]) / d)

    a, u = tangent(mid - reach)
    b, v = tangent(mid + reach)
    # 兩條切線的交點，以及從交點退回圓弧兩端的距離
    cross = u[0] * v[1] - u[1] * v[0]
    turn = math.atan2(cross, u[0] * v[0] + u[1] * v[1])
    along = ((b[0] - a[0]) * v[1] - (b[1] - a[1]) * v[0]) / cross
    corner = (a[0] + u[0] * along, a[1] + u[1] * along)
    back = radius * math.tan(abs(turn) / 2.0)
    if not 0.0 < back < min(along, math.dist(corner, b)):
        raise ValueError(f"{apex} 的彎放不下半徑 {radius} m 的圓弧")
    start = (corner[0] - u[0] * back, corner[1] - u[1] * back)
    side = math.copysign(1.0, turn)
    steps = max(2, round(abs(turn) * radius / ROUND_STEP))
    arc = []
    for k in range(steps + 1):
        t = abs(turn) * k / steps
        ahead, inward = math.sin(t) * radius, (1.0 - math.cos(t)) * radius * side
        arc.append((start[0] + u[0] * ahead - u[1] * inward, start[1] + u[1] * ahead + u[0] * inward))
    near = [fine[i % len(fine)][1] for i in range(mid - reach, mid + reach + 1)]
    moved = max(min(math.dist(p, q) for q in near) for p in arc)
    print(f"    彎道換成半徑 {radius:.0f} m 的圓弧，中心線最多移動 {moved:.1f} m")
    # 換掉彎前後 join 公尺內的點，其他點不動
    first, last = fine[(mid - reach) % len(fine)][0], fine[(mid + reach) % len(fine)][0] + 1
    kept = [pts[(last + i) % n] for i in range((first - last) % n + 1)]
    return [a] + arc + [b] + [q for q in kept if min(math.dist(q, a), math.dist(q, b)) > ROUND_STEP]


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


NEW_HEADER = """[gd_resource type="Resource" script_class="TrackDefinition" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/resources/track_definition.gd" id="1"]

[resource]
"""
# 這支工具不一定會寫、但歸它管的欄位：這次沒有產生就要拿掉，不能當成別人的欄位保留
OPTIONAL_FIELDS = {"record_id"}


def read_tres(path):
    """回傳 (欄位之前的檔頭, {欄位: 值})；檔案不存在就是全新的檔頭。"""
    if not os.path.exists(path):
        return NEW_HEADER, {"script": 'ExtResource("1")'}
    with open(path, encoding="utf-8") as f:
        text = f.read()
    head, mark, body = text.partition("[resource]\n")
    if not mark:
        raise ValueError(f"{path} 裡找不到 [resource]")
    # 值可能跨行，到下一個「欄位 = 」為止
    fields = re.findall(r"^(\w+) = (.*?)(?=^\w+ = |\Z)", body, flags=re.M | re.S)
    return head + mark, {k: v.rstrip() for k, v in fields}


def write_tres(path, header, fields):
    with open(path, "w", encoding="utf-8") as f:
        f.write(header + "".join(f"{k} = {v}\n" for k, v in fields.items()))


def same_points(a, b):
    """兩個 PackedVector2Array 是不是同一條中心線（不管 0 和 0.0 這種寫法差異）。"""
    a, b = ([float(v) for v in re.findall(r"-?\d[\d.e+-]*", text.partition("(")[2])] for text in (a, b))
    return len(a) == len(b) and all(abs(x - y) < 0.05 for x, y in zip(a, b))


def gd_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main(src):
    data = json.load(open(src, encoding="utf-8"))
    os.makedirs(OUT, exist_ok=True)
    written = []
    outdated = []  # 高度和中心線對不上（或還沒有高度）的賽道
    check_offset = []  # 中心線變了，手動調過的 start_offset 也可能不對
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
        for apex, radius, join in ROUNDED.get(tid, []):
            pts = round_corner(pts, project(coords, [apex])[0], radius, join)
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
        path = os.path.join(OUT, fname)
        header, old = read_tres(path)
        moved = "points" in old and not same_points(old["points"], props["points"])
        if moved or "elevation" not in old:
            outdated.append(tid)
        if moved and float(old.get("start_offset", 0)) != 0.0:
            check_offset.append(tid)
        kept = {k: v for k, v in old.items() if k not in OPTIONAL_FIELDS or k in props}
        write_tres(path, header, {**kept, **props})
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
    if outdated:
        print(f"\n注意：{', '.join(outdated)} 的中心線變了或還沒有高度，要接著重跑：")
        print(f"    python3 tools/add_track_elevation.py {src}")
    if check_offset:
        print(f"\n注意：{', '.join(check_offset)} 的中心線變了，手動調過的 start_offset 要重新確認。")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "f1-circuits.geojson")
