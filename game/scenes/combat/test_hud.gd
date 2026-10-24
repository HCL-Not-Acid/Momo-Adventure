extends CanvasLayer
## 演示用 HUD：显示玩家HP、拾取统计、孢子菇HP、操作提示。
## 正式 HUD 由李雨润负责（hud.gd）；这里是 combat 内可验收的最小版本。

@onready var hp_label: Label = $Margin/VBox/HpLabel
@onready var inv_label: Label = $Margin/VBox/InvLabel
@onready var spore_label: Label = $Margin/VBox/SporeLabel
@onready var help_label: Label = $Margin/VBox/HelpLabel

func _ready() -> void:
	help_label.text = "操作：A/D或←/→移动  空格跳跃  J攻击  走向掉落物自动拾取"

func _process(_delta: float) -> void:
	var p := get_tree().get_first_node_in_group("players")
	if p != null:
		hp_label.text = "玩家HP: %d / %d" % [p.hp, p.max_hp]
		inv_label.text = p.get_inventory_text()
	else:
		hp_label.text = "玩家HP: -"
	var e := get_tree().get_first_node_in_group("enemies")
	if e != null:
		spore_label.text = "孢子菇HP: %d / %d" % [e.hp, e.max_hp]
	else:
		spore_label.text = "孢子菇已死亡"
