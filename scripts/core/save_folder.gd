class_name SaveFolder
extends RefCounted
## 玩家的設定、按鍵、方向盤校正與圈速紀錄放在哪個資料夾。所有存檔都從 file() 拿路徑，
## 所以把 path 指到別處，就完全不會碰到玩家的檔案（檢查就是這樣做，見 tests/check.gd）。

static var path := "user://"


static func file(file_name: String) -> String:
	return path.path_join(file_name)
