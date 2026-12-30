class_name PlayerNameRow
extends TextRow
## 車手名稱：打字時就存檔。


func _init() -> void:
	super()
	edit.max_length = PlayerName.MAX_LENGTH
	edit.text = PlayerName.get_saved()
	edit.text_changed.connect(PlayerName.save)


func update_text() -> void:
	label.text = I18n.t("DRIVER NAME")
	edit.placeholder_text = I18n.t("ENTER A NAME")
