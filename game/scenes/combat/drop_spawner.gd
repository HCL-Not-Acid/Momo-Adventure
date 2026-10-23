class_name DropSpawner
extends Node2D
## 掉落生成器（简化版）：接收敌人 drop_requested，读掉落表掷随机，在地面生成拾取物。
## 正式版由姜京杨的关卡侧负责；这里是放 combat 内、供可验收用的实现。
## 数值约定见 enemy-rules.md §4.3/§7：±12px 散开、每小怪最多 2~3 个拾取物。

const PICKUP_SCENE := preload("res://scenes/combat/pickup.tscn")
const MAX_PICKUPS_PER_KILL := 3
const SCATTER := 12.0

## 敌人死亡时由场景连接调用
func spawn(drop_table_id: String, at_pos: Vector2, _enemy_id: String = "", _is_boss: bool = false) -> void:
	var table := load("res://data/drop_tables/%s.tres" % drop_table_id)
	if table == null or not table is DropTable:
		push_warning("找不到掉落表: %s" % drop_table_id)
		return
	var drops: Array[Dictionary] = _roll(table as DropTable)
	if drops.is_empty():
		return
	# 每小怪最多 2~3 个拾取物，超过丢弃
	drops = drops.slice(0, MAX_PICKUPS_PER_KILL)
	for d in drops:
		var p: Area2D = PICKUP_SCENE.instantiate()
		var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
		parent.add_child(p)
		p.setup(d["item_id"] as String, d["amount"] as int)
		p.global_position = at_pos + Vector2(randf_range(-SCATTER, SCATTER), 0.0)

## 掷掉落表：必掉项必出，概率项按概率出，数量取 min..max 随机整数。
func _roll(table: DropTable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in table.entries:
		if e == null:
			continue
		var hit: bool = e.guaranteed or randf() <= e.probability
		if not hit:
			continue
		var amount := randi_range(e.min_amount, maxi(e.min_amount, e.max_amount))
		out.append({"item_id": e.item_id, "amount": amount})
	return out
