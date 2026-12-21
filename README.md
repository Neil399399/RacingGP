# RacingGP

Formula 1 風格的桌面版 3D 賽車原型（Godot 4 · GDScript · Forward+）。
目標：高幀率、低延遲、進賽道零卡頓。

> 需求：**Godot 4.8**（開發 / 測試使用 4.8-stable）。使用了 Jolt 物理、3D 物理插值與 `CSGShape3D.bake_static_mesh()`。

## 執行

1. 用 Godot 開啟 `project.godot`
2. 按 F5：進入賽道選擇選單 → 選賽道與 RWD/AWD → Loading（背景載入 + 生成環境 + 著色器預熱）→ 按任意鍵進賽道 → 五燈起步（燈全亮後隨機延遲熄燈，熄燈才放開煞車）
3. 比賽中按 Esc 暫停，再按 Backspace 回選單
4. 也可以直接開 `scenes/race.tscn` 按 F6（使用測試賽道）

## 賽道

選單內有 2026 賽曆的 24 條真實賽道 + 1 條測試賽道。

- 中心線來自 [bacinger/f1-circuits](https://github.com/bacinger/f1-circuits)（MIT，見 `resources/tracks/LICENSE-f1-circuits.md`），以真實比例轉成公尺，長度和官方數據差 1% 以內。
- 重新產生：`python3 tools/convert_f1_circuits.py f1-circuits.geojson`（賽道風格、夜賽、路寬設定在腳本最上方）。
- 起終點線是用「最長直線的 60% 處」推估，不一定和真實位置相同，可以改 `.tres` 的 `start_offset`（公尺）。
- 目前賽道都是平面（沒有高低差），鈴鹿的立體交叉是平面交叉。
- 周邊環境依風格程序化生成，不是真實建築的複製：
  - 常設賽道：草地、緩衝區、護欄、樹林
  - 街道賽：貼著路面的水泥牆與沿路的城市建築
  - 沙漠：沙地、棕櫚樹
  - 夜賽：天空變暗、沿賽道照明
  - 全部都有：主看台、彎道看台、維修區建築

## 操作

| 功能 | 鍵盤 | 手把 / 方向盤 |
| --- | --- | --- |
| 油門（類比） | W / ↑ | RT 右扳機 |
| 煞車（類比）/ 停車後倒車 | S / ↓ | LT 左扳機 |
| 轉向 | A D / ← → | 左搖桿 X 軸 |
| 升 / 降檔（切到手排） | E / Q | RB / LB |
| 自排 / 手排切換 | M | 按下左搖桿 |
| RWD / AWD 切換 | X | X |
| 追尾 / T-Cam 視角 | C | Y |
| 重置到賽道上（本圈不計） | R | Back |
| 電子設定分頁（TC / BIAS / DZ） | Tab | 按下右搖桿 |
| 目前分頁數值 −/+ | [ / ]（或 - / =） | 十字鍵 ↓ / ↑ |
| 煞車參考線開關 | L | |
| HUD 顯示 / 隱藏 | H | |
| 暫停 | Esc / P | Start |
| 暫停中回選單 | Backspace | B |

所有動作都在 `scripts/autoload/input_setup.gd` 以程式碼註冊，不需要在專案設定裡手動設定 InputMap。

## 駕駛介面

- 左上計時卡：本圈時間、S1/S2/S3（紫 = 個人最佳、綠 = 比上一圈快）、最佳圈 / 上一圈。
- 上方 Delta 條：和最佳圈在同一位置的時間差（±1 秒刻度）。
- 右上地圖：依三個分段上色、車輛位置、目前分段與下一個彎道編號（T1、T2…，依曲率自動偵測）。
- 下方儀表：轉速燈條、TC 介入燈、車速、油門 / 煞車條、檔位、煞車配比、自排 / 手排、Delta。
- 右下電子面板：TC 0–10、煞車配比 45–70%、轉向死區。
- 賽道上的煞車參考線：綠 = 全油、紅 = 煞車區、黃 = 彎中（按 L 開關）。
- 介面設計參考 [LibreCorsa](https://github.com/librecorsa/librecorsa) 的畫面風格，程式碼與素材全部自行重寫，沒有使用其 AGPL 程式碼或素材。
- 字型：Saira、JetBrains Mono（SIL OFL，授權檔在 `ui/fonts/`）。

## 專案結構

```
scenes/      menu/track_select.tscn（入口）、loading.tscn、race.tscn、car/f1_car.tscn、track/track.tscn
scripts/
  autoload/  input_setup.gd   InputMap 自動註冊、死區、偵測目前裝置
  core/      loading.gd       非同步載入 + 材質 / 粒子預熱
  vehicle/   car_controller.gd（射線懸吊車輛物理）、driver_input.gd、surfaces.gd
  track/     track.gd         Path3D + CSGPolygon3D 賽道、路緣石、起終點線、進度查詢
             track_environment.gd  依風格生成牆、看台、維修區、樹、建築、燈
  race/      race.gd、lap_timer.gd（單圈 / 最佳 / S1-S3）
  camera/    race_camera.gd   Chase Cam（速度 FOV）/ T-Cam
  ui/        hud.gd、ui_style.gd（配色 / 字型）、track_map.gd、hud/（計時卡、Delta、地圖、儀表、電子面板、起步燈）
  resources/ car_setup.gd、input_settings.gd（自訂 Resource 類別）
resources/   tracks/*.tres（賽道）、cars/f1_car_setup.tres、input/input_settings.tres、materials/
tools/       convert_f1_circuits.py（GeoJSON → 賽道資源）
ui/          hud.tscn、fonts/
tests/       smoke_test.tscn（headless 自動駕駛跑圈）
```

## 設計重點

**輸入**
- 類比扳機直接當線性油門 / 煞車；油門再經過可調的踏板曲線（`CarSetup.throttle_curve`）方便出彎控油。
- 死區設在 InputMap 動作上（Godot 會自動從死區邊緣重新縮放到 0~1），可在 `input_settings.tres` 或遊戲中電子面板的 DZ 分頁調整。
- 轉向速度隨車速變化：低速轉角大、轉得快；高速最大轉角收斂到約 4.5°，轉向速率也變慢。方向盤玩家把 `analog_steer_rate_multiplier` 設 0 即為直通。

**車輛物理**（`car_controller.gd`，自訂 RigidBody3D，不用 VehicleBody3D）
- 每輪射線懸吊 → 輪荷重 Fz → 抓地力上限 μ·Fz；縱向（驅動 / 煞車）與側向（滑移角曲線）共用摩擦圓。
- 驅動輪需求超過抓地力 → 打滑，側向抓地力大幅下降。
  - **RWD**：全部驅動力在後輪、傳動效率高 → 極速較高，但低檔大油門容易甩尾。
  - **AWD**：驅動力 40/60 分到四輪 → 出彎穩定，草地 / 緩衝區抓地力 ×1.45，但傳動損失大、極速較低。
- 路面偵測：碰撞體的 metadata `surface`（asphalt / kerb / runoff / grass）決定抓地力、滾動阻力與速度上限（草地約 140 km/h）。
- 下壓力與風阻都和 v² 成正比，前後下壓力分配可調。
- 所有參數集中在 `resources/cars/f1_car_setup.tres`。

**賽道**：`track.gd` 是 `@tool`，編輯器裡就看得到。Path3D 曲線由 `control_points` 以 Catmull-Rom 產生（約 2.2 km：長直線 → 髮夾彎 → S 彎 → 高速左彎）；之後可直接在編輯器拖曲線點修改。路緣石只放在彎道（依曲率自動判斷），一個網格、一個 draw call。執行時會把 CSG 烘焙成靜態網格 + 碰撞。

**效能 / 延遲**
- 物理 120 Hz + 物理插值；攝影機在 `_process` 讀插值後的 Transform，高刷新率螢幕也順。
- Chase Cam 只平滑「方向」，不做位置延遲，操作回饋即時。
- V-Sync 使用 Mailbox（不支援時自動退回一般 V-Sync）。
- Loading 時會把場景內所有材質貼在攝影機前的小 Quad、複製所有粒子並發射，連續渲染數幀讓著色器先編譯完成。

## Headless 測試

```bash
godot --headless --import
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 400 awd it-1922   # 指定賽道 id，跑完一圈結束
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 30 rwd grass      # 草地極速
```

在 4.8 上自動駕駛可以在全部 25 條賽道完成有效計時圈。
