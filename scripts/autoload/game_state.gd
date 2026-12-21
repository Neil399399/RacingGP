extends Node
## 跨場景的遊戲狀態：選到的賽道、驅動方式。

const CATALOG_PATH := "res://resources/tracks/track_catalog.tres"
const DEFAULT_TRACK := "res://resources/tracks/test_circuit.tres"

var selected_track: TrackDefinition
var drivetrain: CarSetup.Drivetrain = CarSetup.Drivetrain.RWD


func get_catalog() -> TrackCatalog:
	return load(CATALOG_PATH) as TrackCatalog


func get_selected_track() -> TrackDefinition:
	if selected_track == null:
		selected_track = load(DEFAULT_TRACK) as TrackDefinition
	return selected_track
