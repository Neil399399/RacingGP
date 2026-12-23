class_name CarMaterials
extends RefCounted
## 車模的材質名稱規則，只寫在這裡。車模的零件是靠材質名稱認出來的（glTF 的 materials[].name，
## 不分大小寫，名稱「包含」關鍵字就算）。
##
## 一個車模要有這些材質：
##
## | 零件   | 名稱要包含（任一個）              | 沒有的話 |
## | 輪胎   | sidewall / tread / tyre / tire    | 不會顯示輪胎配方，輪軸當成水平 |
## | 輪圈等 | wheel_hub / disc / rim            | 輪圈、碟盤留在車身上，不跟著輪胎轉 |
## | 方向盤 | steeringwheel / _sw               | 沒有會轉的方向盤，駕駛艙視角用預設眼睛位置 |
## | 螢幕   | lcd                               | 方向盤上不顯示檔位與車速 |
##
## 輪子材質（輪胎、輪圈等）只能用在輪子上：整片都會被切出來跟著滾動。
## 立柱、煞車導風罩等不用特別命名，CarModel 依位置判斷。
## 車模檢查（tests/steer_assembly_check.gd 等）會檢查車庫裡每一台車。

const TYRE: PackedStringArray = ["sidewall", "tread", "tyre", "tire"]
## 輪胎以外、跟著輪子滾動的零件
const RIM: PackedStringArray = ["wheel_hub", "disc", "rim"]
const STEERING_WHEEL: PackedStringArray = ["steeringwheel", "_sw"]
const LCD: PackedStringArray = ["lcd"]
## 以下只有產生精簡車模（tools/bake_rival_cars.gd）時用到，不是必要的材質。
## 只在駕駛艙視角看得到的零件，精簡車模不要
const COCKPIT_ONLY: PackedStringArray = ["steeringwheel", "sw_decals", "vehicle_revs", "indicator_lights", "clearled"]
## 貼圖只是細紋（碳纖維、安全帶），精簡車模改用平均色
const FINE_PATTERN: PackedStringArray = ["carbon", "cinture"]


static func is_tyre(mat: Material) -> bool:
	return matches(mat, TYRE)


## 跟著輪子滾動的材質（輪胎、輪圈、碟盤）。
static func is_wheel(mat: Material) -> bool:
	return matches(mat, TYRE) or matches(mat, RIM)


static func matches(mat: Material, keywords: PackedStringArray) -> bool:
	if mat == null:
		return false
	var n := mat.resource_name.to_lower()
	for k in keywords:
		if n.contains(k):
			return true
	return false


## 車模缺少的零件名稱；空的代表都有。
static func missing(model: Node) -> PackedStringArray:
	var needed := {"tyre": TYRE, "rim": RIM, "steering wheel": STEERING_WHEEL, "lcd": LCD}
	for x in model.find_children("*", "MeshInstance3D", true, false):
		var mi := x as MeshInstance3D
		for s in mi.mesh.get_surface_count() if mi.mesh else 0:
			for part in needed.keys():
				if matches(mi.get_active_material(s), needed[part]):
					needed.erase(part)
	return PackedStringArray(needed.keys())
