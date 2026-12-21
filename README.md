# RacingGP

Formula 1 風格的桌面版 3D 賽車原型（Godot 4 · GDScript · Forward+）。
目標：高幀率、低延遲、進賽道零卡頓。

> 需求：**Godot 4.8**（開發 / 測試使用 4.8-stable）。使用了 Jolt 物理、3D 物理插值與 `CSGShape3D.bake_static_mesh()`。

## 執行

1. 用 Godot 開啟 `project.godot`
2. 按 F5：先進入 Loading 畫面（背景載入 + 著色器預熱），完成後倒數 3-2-1 開跑
3. 也可以直接開 `scenes/race.tscn` 按 F6 跳過 Loading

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
| 轉向死區 −/+ | [ / ] | |
| 暫停 | Esc / P | Start |

所有動作都在 `scripts/autoload/input_setup.gd` 以程式碼註冊，不需要在專案設定裡手動設定 InputMap。

## 專案結構

```
scenes/      loading.tscn（入口）、race.tscn、car/f1_car.tscn、track/track.tscn
scripts/
  autoload/  input_setup.gd   InputMap 自動註冊、死區、偵測目前裝置
  core/      loading.gd       非同步載入 + 材質 / 粒子預熱
  vehicle/   car_controller.gd（射線懸吊車輛物理）、driver_input.gd、surfaces.gd
  track/     track.gd         Path3D + CSGPolygon3D 賽道、路緣石、起終點線、進度查詢
  race/      race.gd、lap_timer.gd（單圈 / 最佳 / S1-S3）
  camera/    race_camera.gd   Chase Cam（速度 FOV）/ T-Cam
  ui/        hud.gd、rpm_bar.gd
  resources/ car_setup.gd、input_settings.gd（自訂 Resource 類別）
resources/   cars/f1_car_setup.tres、input/input_settings.tres、materials/
ui/          hud.tscn
tests/       smoke_test.tscn（headless 自動駕駛跑圈）
```

## 設計重點

**輸入**
- 類比扳機直接當線性油門 / 煞車；油門再經過可調的踏板曲線（`CarSetup.throttle_curve`）方便出彎控油。
- 死區設在 InputMap 動作上（Godot 會自動從死區邊緣重新縮放到 0~1），可在 `input_settings.tres` 或遊戲中 `[` `]` 調整。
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
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 120 rwd   # 或 awd
godot --headless --fixed-fps 120 res://tests/smoke_test.tscn -- 30 rwd grass   # 草地極速
```

在 4.8 上自動駕駛 RWD / AWD 都能完成計時圈（約 50 秒），RWD 直線較快、AWD 出彎不打滑。
