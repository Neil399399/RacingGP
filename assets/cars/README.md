# 車模型

五台 2026 賽季車，作者 Dave Love（Sketchfab: Tyler_Dave），授權 CC BY 4.0（可商用，須標示作者，見各資料夾的 `license.txt` 與根目錄 `CREDITS.md`）。
Red Bull / Ferrari / Mercedes / Audi / McLaren 名稱與塗裝屬各公司商標，CC 授權不涵蓋，只適合個人原型使用。

| 資料夾 | 車款 | 對應的車款設定 |
| --- | --- | --- |
| `2026_redbull_rb22` | Red Bull RB22（預設） | `resources/cars/gp1.tres`，動力最強 |
| `2026_ferrari_sf-26` | Ferrari SF-26 | `resources/cars/df2.tres`，底盤靈敏、動力不足 |
| `2026_mercedes_w17` | Mercedes W17 | `resources/cars/ld3.tres`，整體最快 |
| `2026_audi_r26` | Audi R26 | `resources/cars/pu4.tres`，動力與下壓力落後 |
| `2026_mclaren_mcl40` | McLaren MCL40 | `resources/cars/tr5.tres`，高速彎強、難駕馭 |

## 新增一台車

1. Sketchfab 下載 glTF，整個資料夾（`scene.gltf`、`scene.bin`、`textures/`、`license.txt`）放到這裡。
2. 複製 `resources/cars/` 底下任一 `.tres`，改 `id`、`display_name`、`model_path`，加進 `garage_catalog.tres`。
3. 車頭朝向不對時改 `model_yaw_degrees`（這幾台車頭原本朝 +Z，所以是 180）。

4. 執行 `tests/steer_assembly_check.tscn`、`tests/tyre_skin_check.tscn`、`tests/cockpit_view_check.tscn`、`tests/wing_flaps_check.tscn`：
   四支都會檢查 `garage_catalog.tres` 裡的每一台車，新車不用另外登記。

`scripts/vehicle/car_model.gd` 會自動把模型縮放到 5.6 m、貼地、換上輪胎配方的胎壁，並依材質名稱
把四顆輪子切出來接到懸吊，跟著轉向與滾動；前後翼片則依位置切出來（`wing_flaps.gd`），直線模式時放平。比賽和選車展示台用同一份規則；
車模要有哪些材質、名稱怎麼取，寫在 `scripts/vehicle/car_materials.gd`。
物理（碰撞箱、懸吊、輪胎）不受模型影響，各車的操控差異來自 `CarSetup`。

## AI 車手用的簡化模型

`rivals/*.res` 由上面的模型減面、合併而成（約 27 萬 → 4.8 萬個三角形，含 LOD），屬 Dave Love 作品的改作，同樣適用 CC BY 4.0。
換了車模型或加了新車後重新產生，並在車款的 `rival_path` 指到對應檔案；沒有設定時 AI 會改用完整模型（較吃效能）：

```bash
godot --headless -s res://tools/bake_rival_cars.gd
```
