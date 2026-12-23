class_name SplitPlayer
extends RefCounted
## 分割畫面的一位玩家在入座頁選好的東西。

## P1 ~ P4 的代表色，入座頁和比賽畫面共用
const COLORS: Array[Color] = [Color("ff7a1a"), Color("4db5ff"), Color("ffd400"), Color("b45cff")]

var device := -1
var car: CarDefinition
var tyre: TyreCompound
var ready := false
