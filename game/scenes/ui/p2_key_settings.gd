extends Control


func _ready() -> void:
	$PreviousButton.pressed.connect(Player2Keys.toggle)
	$NextButton.pressed.connect(Player2Keys.toggle)
	Player2Keys.mode_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	$ModeLabel.text = "无小键盘模式" if Player2Keys.compact else "数字小键盘"
	$KeyDescription.text = "拾取  %s       攻击  %s       合作  %s" % [
		Player2Keys.key_text(&"p2_pickup", false),
		Player2Keys.key_text(&"p2_attack", false),
		Player2Keys.key_text(&"p2_skill", false)]
