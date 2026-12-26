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
@export var centers := PackedVector3Array()
@export var axles := PackedVector3Array()
## 直線模式會動的翼片，依 WingFlaps.Flap 的順序；意義見 WingFlaps.pivots / turns
@export var flaps: Array[ArrayMesh] = []
@export var flap_pivots := PackedVector3Array()
@export var flap_turns := PackedVector3Array()
