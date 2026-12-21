# RB22 車模型放這裡

預設車模型會從 `res://assets/cars/rb22/scene.gltf` 載入（設定在 `scenes/car/f1_car.tscn` 的 `ExternalModel` 節點）。
檔案不存在時遊戲照常運作，使用原本的方塊車身。

## 安裝步驟

1. 到 Sketchfab 模型頁（2026 Red Bull RB22）登入後按 **Download 3D Model**，選 **glTF**。
2. 把 zip 內的 `scene.gltf`、`scene.bin`、`textures/` 整個解壓到這個資料夾。
   - 若選的是 GLB，把檔名改成 `scene.glb`，並在 `ExternalModel` 的 `model_path` 改成 `res://assets/cars/rb22/scene.glb`。
3. 用 Godot 開專案讓它匯入一次，然後開始遊戲。

## 調整

在 `f1_car.tscn` 選 `ExternalModel` 節點：

| 屬性 | 用途 |
| --- | --- |
| `yaw_offset_degrees` | 車頭沒朝前時改成 90 / 180 / -90 |
| `target_length` | 模型縮放後的車長，預設 5.6 m |
| `ground_clearance` / `position_offset` | 高度與位置微調 |
| `attach_wheels` | 依節點名稱（wheel / tyre / tire + FL/FR/RL/RR 等）把模型輪子接到懸吊，會跟著轉向與滾動 |

## 授權

提交模型檔到 repo 之前請先確認 Sketchfab 頁面上的授權（例如 CC BY 需在遊戲內標示作者），
這個 repo 是公開的。Red Bull 名稱與塗裝屬商標，只適合個人原型使用。
