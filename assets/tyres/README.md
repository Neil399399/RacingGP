# 輪胎材質

來源："F1 TYRES PACK 2022 - HARD - MEDIUM - SOFT"，作者 zordew（Sketchfab: zordewgfx），授權 CC BY 4.0
（見 `license.txt` 與根目錄 `CREDITS.md`）。Pirelli / P ZERO 為 Pirelli 的商標，CC 授權不涵蓋。

| 檔案 | 配方 | 標線 | 素材包原始檔 |
| --- | --- | --- | --- |
| `tyre_soft.png` | 軟胎 S | 紅 | `HARD_TYRE_baseColor.png` |
| `tyre_medium.png` | 中性胎 M | 黃 | `MEDIUM_TYRE.001_baseColor.jpeg` |
| `tyre_hard.png` | 硬胎 H | 白 | `SOFT_TYRE_baseColor.png` |

素材包把軟胎和硬胎的貼圖名稱標反了（SOFT 是白線、HARD 是紅線），這裡依 Pirelli 的標準顏色對應。
原圖 4096×4096，右側沒用到，已裁成左邊 1792×4096。沒有用素材包的輪胎模型、法線與粗糙度貼圖。

## 貼到車上的方式

車模的輪胎 UV 和素材包不同，所以 `resources/shaders/tyre_sidewall.gdshader` 不用車模的 UV，
而是用「離輪軸的距離」和「繞輪軸的角度」算出素材包的 UV：U = 胎壁剖面（外側 / 內側各一條），V = 一圈。
胎面仍使用車模原本的貼圖。套用邏輯在 `scripts/vehicle/tyre_skin.gd`，材質名稱含
sidewall / tread / tyre / tire 的面會被當成輪胎。

要換貼圖時，改 `resources/tyres/*.tres` 的 `sidewall_texture`。
