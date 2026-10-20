extends Control
## HUD：血条 / 金币数显示。
## 接口约定：玩家脚本在生命值或金币数变化时调用 update_health / update_score。

@onready var health_label: Label = $HealthLabel
@onready var score_label: Label = $ScoreLabel


func update_health(value: int, max_value: int = 5) -> void:
	health_label.text = "HP: %d / %d" % [value, max_value]


func update_score(value: int) -> void:
	score_label.text = "Coins: %d" % value
