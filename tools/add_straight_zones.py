#!/usr/bin/env python3
"""把直線模式區段寫進 resources/tracks/<id>.tres 的 straight_zones。

    python3 tools/add_straight_zones.py

ZONES 的數字是遊戲裡的進度（公尺，沿行駛方向從起終點線算起），起點大於終點 = 跨過起終點線。
要改區段就改這裡再重跑。convert_f1_circuits.py 會保留這個欄位；但起終點或中心線變了，這裡的公尺數也要跟著改。

哪幾段開放：照 2026 年各站 FIA 公布的區段。
- PlanetF1 每站的報導（例 https://www.planetf1.com/news/fia-abu-dhabi-grand-prix-2026-active-aero）
- FIA 各站的 circuit map（奧地利、加拿大、新加坡有列出「某彎後幾公尺」）
- 澳洲 https://www.racefans.net/2026/03/04/fia-confirms-straight-mode-zones-for-melbourne-and-no-pit-lane-speed-limit-change/
- 銀石 https://blog.f1livepulse.com/2026-silverstone-track-map-straight-mode-overtake-zones
- 中國 https://www.hdmotori.it/gp-cina-f1-zone-straight-mode/
- 斯帕 https://www.news.gp/en/fia-confirms-five-straight-mode-zones-at-spa
報導多半只寫「哪個彎到哪個彎」，所以公尺數是用遊戲的賽道形狀換算：從彎道出口後開始，到煞車點為止；
翼片開著過不去的彎（tests/straight_mode_check 會算）不包含在內。
ESTIMATED 裡的賽道，部分或全部區段找不到官方資料，是自己依長直線挑的。
"""

import re
from pathlib import Path

TRACKS = Path(__file__).resolve().parent.parent / "resources/tracks"

ZONES = {
    "ae-2009": [(5060, 170), (880, 1200), (1427, 2410), (2700, 3465)],
    "at-1969": [(3950, 210), (430, 1130), (1340, 1950), (3155, 3560)],
    "au-1953": [(4880, 250), (560, 980), (1500, 1785), (2650, 3265), (3725, 3995)],
    "az-2016": [(4680, 80), (590, 1285)],
    "be-1925": [(6680, 130), (320, 900), (1200, 2170), (5090, 5985), (6090, 6440)],
    "bh-2002": [(4800, 345), (730, 1150), (2540, 3095), (3940, 4550)],
    "br-1940": [(3680, 185), (640, 1255)],
    "ca-1978": [(4040, 150), (1400, 1895), (2130, 2560), (2900, 3780)],
    "cn-2004": [(5040, 298), (890, 1140), (2530, 2840), (3420, 4470)],
    "es-1991": [(4293, 590), (1180, 1465), (2070, 2315), (2840, 3235)],
    "es-2026": [(5120, 130), (520, 1210)],
    "gb-1948": [(5680, 230), (1170, 1750), (2480, 2885), (4100, 4835)],
    "hu-1986": [(4180, 465), (660, 975), (1330, 1665), (3130, 3370)],
    "it-1922": [(5080, 485), (1270, 1700), (2595, 3515), (3850, 4740)],
    "jp-1962": [(5290, 343), (3780, 4640)],
    "mc-1929": [],
    "mx-1962": [(3980, 855), (1185, 1695), (2910, 3300)],
    "nl-1948": [(3850, 165), (2530, 2905)],
    "qa-2004": [(4820, 390), (1100, 1355), (2970, 3450), (4300, 4595)],
    "sa-2021": [(5420, 125), (3540, 3960), (4600, 5195)],
    "sg-2008": [(4850, 300), (1040, 1670), (2265, 2550), (3165, 3485), (3890, 4220)],
    "us-2012": [(5095, 215), (2331, 3340)],
    "us-2022": [(5220, 130), (2100, 2875), (3520, 4640)],
    "us-2023": [(5260, 6000), (670, 1375), (3210, 4980)],
}

ESTIMATED = {
    "bh-2002": "2026 年的巴林站改在雪邦舉行，薩基爾沒有資料",
    "sa-2021": "2026 年沒有比賽",
    "es-1991": "官方有 4 段；大直線和第 9 彎後有資料，另外 2 段是挑的",
}


def main():
    for tid, zones in ZONES.items():
        path = TRACKS / f"{tid}.tres"
        text = re.sub(r"^straight_zones = .*\n", "", path.read_text("utf-8"), flags=re.M)
        if zones:
            line = "straight_zones = PackedVector2Array(%s)" % ", ".join(f"{a}, {b}" for a, b in zones)
            text, n = re.subn(r"^(road_width = )", line + r"\n\1", text, flags=re.M)
            assert n == 1, tid
        path.write_text(text, "utf-8", newline="\n")
        note = "（部分或全部是估計）" if tid in ESTIMATED else ""
        print(f"{tid}: {len(zones)} 段{note}")


if __name__ == "__main__":
    main()
