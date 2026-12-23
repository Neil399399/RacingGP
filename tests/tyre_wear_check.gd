extends "res://tests/smoke_test.gd"
## 檢查輪胎磨耗速度：中性胎在一條車速快、後輪容易過熱的賽道上跑兩圈，看磨得最快的那顆胎每公里磨多少。
## 車速、抓地力或胎溫的改動都會影響磨耗；超出範圍時重新校準 CarController.TYRE_WEAR_PER_J。
## 用法：godot --headless --fixed-fps 120 res://tests/tyre_wear_check.tscn -- 400 rwd it-1922 gp1 medium 2

## 每公里磨耗（%）的合理範圍。目標約 0.6；2026-12 在蒙札量到 0.55
const WEAR_PER_KM := [0.4, 0.8]


func _judge() -> void:
	_expect_laps_finished()
	var wears := Array(car.tyre_wears())
	var per_km: float = wears.max() * 100.0 / (track.geometry.length * maxi(laps_done, 1) / 1000.0)
	expect(per_km >= WEAR_PER_KM[0] and per_km <= WEAR_PER_KM[1], "most worn tyre loses %.2f%% per km, expected %.1f-%.1f" % [per_km, WEAR_PER_KM[0], WEAR_PER_KM[1]])
