class_name DropSpawner
extends Node2D
## 掉落生成器（简化版）：接收敌人 drop_requested，读掉落表掷随机，在地面生成拾取物。
## 正式版由姜京杨的关卡侧负责；这里是放 combat 内、供可验收用的实现。
## 数值约定见 enemy-rules.md §4.3/§7：±12px 散开、每小怪最多 2~3 个拾取物。

const PICKUP_SCENE := preload("res://scenes/combat/pickup.tscn")
const MAX_PICKUPS_PER_KILL := 3
const SCATTER := 12.0
# 掉落物要做贴地：死亡点 at_pos 是敌人脚底(=碰撞地面顶)，
# 实测可视草地上边缘比碰撞顶面低约 8px。物品贴图以节点原点居中，底边 = 节点y + 显示半高，
# 要底边贴住草地上边缘 → 上抬量 = 半高 − 8px（各物品显示高度不同，不能统一一个值，
# 之前统一 -8 把高个物品扎进草地里了）：
const PICKUP_LIFT := 2.0
const ITEM_LIFT: Dictionary = {
	"coin": 2.0,            # 169px*0.12≈20px 高，半高 10 → 10-8=2，底边贴草地上边缘
	"xp_shard": 4.0,        # 235px*0.10≈23.5px 高，半高 12 → 12-8=4
	"health_potion": 6.0,   # 235px*0.12≈28px 高，半高 14 → 14-8=6
	"pet_egg_moss": 0.0,    # 蛋底边已对齐节点原点：0-8 在 _spawn_egg 里单独处理
}

# --- 灵宠蛋特例（enemy-rules.md §7）---
# 敌对灵宠死亡固定掉 1 个灵宠蛋，不走掉落表；保留 60s（普通掉落 30s），最后 5s 闪烁。
# 蛋贴图取 pet_moss_egg__spritesheet.png 最左上角第 1 帧（AtlasTexture 取 region，不切图）。
const EGG_ITEM_IDS := ["pet_moss_egg", "pet_firefox_egg"]
const EGG_SHEET := preload("res://assets/sprites/enemies/pet_moss_egg__spritesheet.png")
const EGG_REGION := Rect2(71, 98, 115, 139)   # 第 1 行第 1 帧（已裁掉帧下方的地面参考线）
const EGG_SCALE := 0.12                       # 115x139 -> 约 14x17px，符合 16x16 规格
const EGG_LIFETIME := 60.0
# pickup.gd 内部"开始闪烁"计时器的默认 wait_time（LIFETIME 30 - BLINK_LAST 5），
# 用于识别并改写蛋的寿命（pickup.gd 不在本板块分工内，不能改，只能在实例上调整）
const PICKUP_BLINK_AT := 25.0

# 测试用计数
var coins: int = 0
var xp: int = 0
var potions: int = 0
var eggs: int = 0

## 敌人死亡时由场景连接调用
func spawn(drop_table_id: String, at_pos: Vector2, _enemy_id: String = "", is_boss: bool = false) -> void:
	# 灵宠蛋：固定掉 1 个，不读掉落表（pet_moss_enemy.gd 死亡时直接传蛋的物品编号）
	if drop_table_id in EGG_ITEM_IDS:
		_spawn_egg(drop_table_id, at_pos)
		return
	var table := load("res://data/drop_tables/%s.tres" % drop_table_id)
	if table == null or not table is DropTable:
		push_warning("找不到掉落表: %s" % drop_table_id)
		return
	var drops: Array[Dictionary] = _roll(table as DropTable)
	if drops.is_empty():
		return
	# 每小怪最多 2~3 个拾取物，Boss 掉落多（规则表上限 5），放宽到 5
	var limit := MAX_PICKUPS_PER_KILL if not is_boss else 5
	drops = drops.slice(0, limit)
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

## 灵宠蛋特例：固定 1 个蛋，贴图用蛋图集左上角第 1 帧，保留 60s。
func _spawn_egg(item_id: String, at_pos: Vector2) -> void:
	var p: Area2D = PICKUP_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(p)
	p.setup(item_id, 1)
	# pickup.gd 不在本板块分工内（不能改文件），蛋的外观/寿命在实例上补：
	# 1) 贴图 = pet_moss_egg__spritesheet.png 第 1 帧
	var s := p.get_node("Sprite") as Sprite2D
	var tex := AtlasTexture.new()
	tex.atlas = EGG_SHEET
	tex.region = EGG_REGION
	s.texture = tex
	s.scale = Vector2(EGG_SCALE, EGG_SCALE)
	# 2) 寿命 60s：改写 pickup 内部"开始闪烁"计时器（默认 25s 后闪烁）为 55s，
	#    55s + 闪烁 5s = 保留 60s；改完重启计时器让新 wait_time 生效
	for c in p.get_children():
		var t := c as Timer
		if t != null and is_equal_approx(t.wait_time, PICKUP_BLINK_AT):
			t.wait_time = EGG_LIFETIME - 5.0
			t.stop()
			t.start()
			break
	# 半高上抬后再下压 8px：蛋底边贴住可视草地上边缘（同其他掉落物）
	var lift := EGG_REGION.size.y * EGG_SCALE * 0.5 - 8.0
	p.global_position = at_pos + Vector2(0, -lift)
	eggs += 1
	print("[DropSpawner] 灵宠蛋 %s 已在 (%.0f, %.0f) 掉落，保留 %.0fs" % [item_id, at_pos.x, at_pos.y, EGG_LIFETIME])
