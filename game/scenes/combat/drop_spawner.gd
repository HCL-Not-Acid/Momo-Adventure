class_name DropSpawner
extends Node2D
## 掉落生成器（简化版）：接收敌人 drop_requested，读掉落表掷随机，在地面生成拾取物。
## 正式版由姜京杨的关卡侧负责；这里是放 combat 内、供可验收用的实现。
## 数值约定见 enemy-rules.md §4.3/§7：±12px 散开、每小怪最多 2~3 个拾取物。

const PICKUP_SCENE := preload("res://scenes/combat/pickup.tscn")
const MAX_PICKUPS_PER_KILL := 3
const SCATTER := 12.0
# 掉落物要做贴地：死亡点 at_pos 是敌人脚底(=地面顶)，而 pickup 贴图以中心对齐该点，
# 直接放下去会有一半陷进草地，故按各物品显示半高上抬一点。
const PICKUP_LIFT := 10.0
const ITEM_LIFT: Dictionary = {
	"coin": 10.0,        # 169px * 0.12 ≈ 20px 高，半高 10
	"xp_shard": 12.0,    # 235px * 0.10 ≈ 23.5px 高，半高 12
	"health_potion": 14.0,  # 235px * 0.12 ≈ 28px 高，半高 14
	"pet_egg_moss": 0.0,    # 蛋贴图底边已对齐节点原点，节点直接放地面
}

# 测试用计数
var coins: int = 0
var xp: int = 0
var potions: int = 0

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
		var item_id := d["item_id"] as String
		p.setup(item_id, d["amount"] as int)
		var lift := float(ITEM_LIFT.get(item_id, PICKUP_LIFT))
		p.global_position = at_pos + Vector2(randf_range(-SCATTER, SCATTER), -lift)
		# 计数
		match d["item_id"]:
			"coin": coins += d["amount"]
			"xp_shard": xp += d["amount"]
			"health_potion": potions += d["amount"]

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
