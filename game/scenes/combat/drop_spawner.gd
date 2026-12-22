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
	"xp_shard": 8.64,       # 新连续帧贴图 potion-azure：64px帧*0.52≈33.3px 高，半高 16.6 → 16.6-8=8.6
	"health_potion": 8.64,  # 新连续帧贴图 potion-crimson：同规格 8.64
							# （两者帧内瓶身显示 26px 高，与旧贴图 25.9px 一致；落地静止不浮动）
}

# --- 灵宠蛋特例（enemy-rules.md §7）---
# 敌对灵宠死亡固定掉 1 个灵宠蛋，不走掉落表；保留 60s（普通掉落 30s），最后 5s 闪烁。
# 蛋的外观（贴图/缩放）由 pickup.gd 唯一定义（EGG_ATLAS/EGG_REGION/EGG_SCALE），这里不再覆盖。
const EGG_ITEM_IDS := ["pet_moss_egg", "pet_firefox_egg"]
# 注：蛋这个特例不走掉落表，敌人传来的编号会被直接当物品编号用（_spawn_egg -> pickup.setup），
# 所以掉落编号与物品编号必须同名（统一为 pet_<物种>_egg，如 pet_moss_egg / pet_firefox_egg）。
const EGG_LIFETIME := 60.0
# pickup.gd 内部"开始闪烁"计时器的默认 wait_time（LIFETIME 30 - BLINK_LAST 5），
# 用于识别并改写蛋的寿命（pickup.gd 不在本板块分工内，不能改，只能在实例上调整）
const PICKUP_BLINK_AT := 25.0

# --- 贴地投影（enemy-rules.md §4 / §8.2）---
# 敌人可能在空中被打死（史莱姆弹跳中、苔藓灵宠滚下平台等），死亡点脚底在半空，
# 掉落物直接放在那个位置会悬空。这里统一把死亡点竖直向下投影到脚下地面顶边。
const GROUND_MASK := 3           # 地形 layer 2（兼容 layer 1），与敌人 FLOOR_MASK 一致
const GROUND_MAX_FALL := 800.0   # 往下找地面的最大距离（与苔蔓投手落点射线同规格）

# 测试用计数
var coins: int = 0
var xp: int = 0
var potions: int = 0
var eggs: int = 0

## 贴地补偿微调：可站立地面的可视草丛厚度因关卡而异。
## 第一关草丛绘制边缘比碰撞顶面低约 8px，ITEM_LIFT 已按此标定；
## 第二关（winter_level）草丛更厚（可视顶面比碰撞顶低约 16px），
## 由测试场景把本值设为 8，让掉落物再上抬 8px 坐到草丛顶，不陷进土里。
## 默认 0 保持原有（第一关/正式关卡）行为不变。
@export var ground_lift_extra: float = 0.0

## 敌人死亡时由场景连接调用
func spawn(drop_table_id: String, at_pos: Vector2, _enemy_id: String = "", is_boss: bool = false) -> void:
	# 死亡点贴地投影：敌人在空中死亡时，掉落物也要落到所处地面顶边，不悬空
	at_pos = _snap_to_ground(at_pos)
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
		var lift := float(ITEM_LIFT.get(item_id, PICKUP_LIFT)) + ground_lift_extra
		p.global_position = at_pos + Vector2(randf_range(-SCATTER, SCATTER), -lift)
		# 计数
		match d["item_id"]:
			"coin": coins += d["amount"]
			"xp_shard": xp += d["amount"]
			"health_potion": potions += d["amount"]

## 掷掉落表：必掉项必出，概率项按概率出，数量取 min..max 随机整数。
## 需求：所有敌人死亡都不掉落金币——coin 条目在掷表时统一跳过；
## 宝箱(chest_normal)等非敌人来源自己生成金币、不走这里，不受影响。
func _roll(table: DropTable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in table.entries:
		if e == null:
			continue
		if e.item_id == "coin":
			continue
		var hit: bool = e.guaranteed or randf() <= e.probability
		if not hit:
			continue
		var amount := randi_range(e.min_amount, maxi(e.min_amount, e.max_amount))
		out.append({"item_id": e.item_id, "amount": amount})
	return out

## 死亡点竖直向下投影到脚下地面顶边：敌人在空中被打死时掉落物不悬空。
## 从死亡点上方 4px 起向下打射线（避开死亡点恰好嵌进地面顶面的情况），
## 命中地形即取命中点作为新的落点；下方 800px 内没有地形（坑/悬空）则回退原位置。
## 射线要排除 players 组里的玩家本体（玩家1 / 玩家2）：苔藓玩家2改到第 1 层后，
## 掉落射线（GROUND_MASK 同时检测第 1、2 层）会先命中苔藓的身体，
## 导致敌人死在苔藓正上方时掉落物挂在苔藓头顶而不是落到实际地形上。
## 这里只排除玩家本体，不改地形检测范围（仍沿用 GROUND_MASK）。
func _snap_to_ground(at_pos: Vector2) -> Vector2:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var from := at_pos + Vector2(0, -4.0)
	var params := PhysicsRayQueryParameters2D.create(from, from + Vector2(0, GROUND_MAX_FALL), GROUND_MASK)
	params.exclude = _player_bodies_rid()
	var hit := space.intersect_ray(params)
	if hit.is_empty() or not hit.has("position"):
		return at_pos
	return Vector2(at_pos.x, (hit["position"] as Vector2).y)

## 收集 players 组内所有玩家本体的 RID（玩家1 与 玩家2 都在 players 组）
## 供掉落贴地射线排除，避免掉落物挂到玩家头顶。
func _player_bodies_rid() -> Array[RID]:
	var out: Array[RID] = []
	for n in get_tree().get_nodes_in_group("players"):
		var body := n as PhysicsBody2D
		if body == null:
			continue
		out.append(body.get_rid())
	return out

## 灵宠蛋特例：固定 1 个蛋，外观走 pickup 统一定义，寿命 60s，落点公式同其他掉落物。
func _spawn_egg(item_id: String, at_pos: Vector2) -> void:
	# 同样贴地投影：灵宠（如苔藓灵宠滚动中）在空中死亡，蛋也要落在地面顶边
	at_pos = _snap_to_ground(at_pos)
	var p: Area2D = PICKUP_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(p)
	p.setup(item_id, 1)
	# 寿命 60s：改写 pickup 内部"开始闪烁"计时器（默认 25s 后闪烁）为 55s，
	# 55s + 闪烁 5s = 保留 60s；改完重启计时器让新 wait_time 生效
	for c in p.get_children():
		var t := c as Timer
		if t != null and is_equal_approx(t.wait_time, PICKUP_BLINK_AT):
			t.wait_time = EGG_LIFETIME - 5.0
			t.stop()
			t.start()
			break
	# 落点：节点直接放在死亡点脚底（= 碰撞地面顶）。蛋的精灵底边已在 pickup.setup
	# 里对齐节点原点，所以蛋底=脚底；孵化动画也在这个原点生成，天然贴地不悬空。
	# 注意不要像其他掉落物那样按半高上抬——节点原点一旦抬高，孵化动画起点也会跟着悬空。
	p.global_position = at_pos
	eggs += 1
	print("[DropSpawner] 灵宠蛋 %s 已在 (%.0f, %.0f) 掉落，保留 %.0fs" % [item_id, at_pos.x, at_pos.y, EGG_LIFETIME])
