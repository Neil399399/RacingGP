class_name RivalModel
extends Resource
## 對手車用的精簡車模，由 tools/bake_rival_cars.gd 從完整車模產生。
## 同場可能有十幾台對手車：面數減到約五分之一並帶 LOD，純色零件合併成一個材質，
## 網格由所有同款車共用，繪製次數與記憶體都遠低於完整車模。

@export var body: ArrayMesh
## 以下依 CarModel.WHEEL_SLOTS 的順序（FL, FR, RL, RR）
@export var wheels: Array[ArrayMesh] = []
## 跟著轉向、不滾動的零件（立柱、煞車導風罩）；後輪沒有
@export var uprights: Array[ArrayMesh] = []
## 依 CarModel.WING_SLOTS 的順序，以各自的 WING_HINGES 為原點
@export var wings: Array[ArrayMesh] = []
@export var centers := PackedVector3Array()
@export var axles := PackedVector3Array()
