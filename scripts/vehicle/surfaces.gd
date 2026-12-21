class_name Surfaces
## 路面類型表。賽道上的碰撞體用 metadata "surface" 標記路面種類。

const ASPHALT := &"asphalt"
const KERB := &"kerb"
const RUNOFF := &"runoff"
const GRASS := &"grass"
const SAND := &"sand"

## grip: 抓地力倍率
## rolling: 每輪滾動阻力（N per m/s）
## speed_cap_kmh: 超過此速度時額外減速（模擬草地 / 碎石吃速度），0 = 不限
## offroad: 是否吃得到 AWD 越野抓地力加成
const DATA := {
	ASPHALT: {"grip": 1.0, "rolling": 4.0, "speed_cap_kmh": 0.0, "offroad": false},
	KERB: {"grip": 0.9, "rolling": 8.0, "speed_cap_kmh": 0.0, "offroad": false},
	RUNOFF: {"grip": 0.72, "rolling": 25.0, "speed_cap_kmh": 230.0, "offroad": true},
	GRASS: {"grip": 0.42, "rolling": 45.0, "speed_cap_kmh": 140.0, "offroad": true},
	SAND: {"grip": 0.38, "rolling": 60.0, "speed_cap_kmh": 120.0, "offroad": true},
}


static func get_params(surface: StringName) -> Dictionary:
	return DATA.get(surface, DATA[GRASS])


static func from_collider(collider: Object) -> StringName:
	if collider and collider.has_meta(&"surface"):
		return StringName(collider.get_meta(&"surface"))
	return GRASS
