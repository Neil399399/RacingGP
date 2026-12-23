# 賽道中心線資料來源

`resources/tracks/*.tres`（`test_circuit.tres` 除外）的中心線座標轉換自
[bacinger/f1-circuits](https://github.com/bacinger/f1-circuits)，以 MIT 授權釋出：

The MIT License (MIT) — Copyright (c) 2019-2025 Tomislav Bacinger

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
associated documentation files (the "Software"), to deal in the Software without restriction,
including without limitation the rights to use, copy, modify, merge, publish, distribute,
sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or
substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT
NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT
OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

資料非官方，與 Formula One 相關公司無關。

## 起終點位置

桿位座標（`tools/convert_f1_circuits.py` 的 `POLES`）由 [TracingInsights](https://github.com/TracingInsights)
2025 / 2026 年的車輛定位資料（Apache-2.0）換算而來。專案只存換算後的座標，沒有收錄原始資料。

## 高度資料

`elevation` 欄位由 `tools/add_track_elevation.py` 從
[AWS Terrain Tiles](https://registry.opendata.aws/terrain-tiles/)（Mapzen terrarium 格式）取樣產生，
經過濾波與平滑，並非精確測量。資料來源包含：SRTM（NASA）、USGS 3DEP / NED、GMTED2010、ETOPO1、
EU-DEM（Copernicus）、Geoscience Australia、INEGI（墨西哥）、Canadian DEM 等，
完整標示見 https://github.com/tilezen/joerd/blob/master/docs/attribution.md 。
