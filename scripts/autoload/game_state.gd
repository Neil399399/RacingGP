extends Node
## 跨場景的遊戲狀態：選到的賽道、車款、輪胎、驅動方式、比賽設定。

const CATALOG_PATH := "res://resources/tracks/track_catalog.tres"
const DEFAULT_TRACK := "res://resources/tracks/test_circuit.tres"
const GARAGE_PATH := "res://resources/cars/garage_catalog.tres"

var selected_track: TrackDefinition
var selected_car: CarDefinition
var selected_tyre: TyreCompound
var drivetrain: CarSetup.Drivetrain = CarSetup.Drivetrain.RWD
## 比賽設定畫面按下開始時設定；沒經過選單（F6、測試）時是單人練習
var race_settings := RaceSettings.practice()
## 首頁選了分割畫面：選完賽道直接進 split_race.tscn
var split_screen := false
## 分割畫面入座的人，順序 = P1 ~ P4；空位是 null。空陣列 = 沒經過入座頁
var split_players: Array[SplitPlayer] = []
## 分割畫面跑幾圈；0 = 不限圈數
var split_laps := 3


func get_catalog() -> TrackCatalog:
	return load(CATALOG_PATH) as TrackCatalog


func get_garage() -> GarageCatalog:
	return load(GARAGE_PATH) as GarageCatalog


func get_selected_track() -> TrackDefinition:
	if selected_track == null:
		selected_track = load(DEFAULT_TRACK) as TrackDefinition
	return selected_track


func get_selected_car() -> CarDefinition:
	if selected_car == null:
		var garage := get_garage()
		if garage and not garage.cars.is_empty():
			selected_car = garage.cars[0]
	return selected_car


func get_selected_tyre() -> TyreCompound:
	if selected_tyre == null:
		var garage := get_garage()
		if garage and not garage.tyres.is_empty():
			selected_tyre = garage.tyres[clampi(garage.default_tyre, 0, garage.tyres.size() - 1)]
	return selected_tyre
