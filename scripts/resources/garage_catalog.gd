class_name GarageCatalog
extends Resource
## 賽前選單的車款與輪胎清單。

@export var cars: Array[CarDefinition] = []
@export var tyres: Array[TyreCompound] = []
## 預設選到的輪胎索引
@export var default_tyre := 1
