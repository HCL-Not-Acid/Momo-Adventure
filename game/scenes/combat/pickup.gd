class_name Pickup
extends Area2D
## 地上拾取物：玩家走过即捡起。由掉落生成器 drop_spawner 生成。
## 接口约定（enemy-rules.md §12.2）：setup(item_id, amount)；捡起后发 item_picked。
## 掉落保留 30s，最后 5s 闪烁（enemy-rules.md §2）。
## 注：正式 pickup.tscn 由姜京杨负责，这里是为可验收做的简化版本（放 combat 内）。

signal item_picked(item_id: String, amount: int)

const TEX_BY_ITEM := {
	"coin": preload("res://assets/sprites/items/item_coin.png"),
	"xp_shard": preload("res://assets/sprites/items/item_xp.png"),
	"health_potion": preload("res://assets/sprites/items/item_potion.png"),
}
# 各物品显示缩放（源图尺寸不一，统一显示到 ~16~20px）
const SCALE_BY_ITEM := {
	"coin": 0.12,
	"xp_shard": 0.1,
	"health_potion": 0.12,
}
const LIFETIME := 30.0
const BLINK_LAST := 5.0

@onready var sprite: Sprite2D = $Sprite
@onready var col: CollisionShape2D = $CollisionShape2D

var item_id: String = ""
var amount: int = 1

func _ready() -> void:
	add_to_group("pickups")
	# 小浮动动画
	var tween := create_tween().set_loops()
	tween.tween_property(sprite, "position:y", -3.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(sprite, "position:y", 0.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 寿命与最后闪烁
	await get_tree().create_timer(LIFETIME - BLINK_LAST).timeout
	var blink := create_tween().set_loops()
	blink.tween_property(sprite, "modulate:a", 0.2, 0.25)
	blink.tween_property(sprite, "modulate:a", 1.0, 0.25)
	await get_tree().create_timer(BLINK_LAST).timeout
	queue_free()

func setup(item: String, amt: int = 1) -> void:
	item_id = item
	amount = amt
	# 注意：setup 可能在节点挂树前被调用，@onready 的 sprite 尚为 null，故用 $Sprite 直接取
	var s := $Sprite as Sprite2D
	if TEX_BY_ITEM.has(item):
		s.texture = TEX_BY_ITEM[item]
	if SCALE_BY_ITEM.has(item):
		s.scale = Vector2(SCALE_BY_ITEM[item], SCALE_BY_ITEM[item])

func _on_body_entered(body: Node) -> void:
	# 只被玩家捡起
	if body.is_in_group("players"):
		item_picked.emit(item_id, amount)
		queue_free()
