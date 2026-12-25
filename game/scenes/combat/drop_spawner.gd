class_name DropSpawner
extends Node2D
## 掉落生成器（简化版）：接收敌人 drop_requested，读掉落表掷随机，在地面生成拾取物。
## 正式版由姜京杨的关卡侧负责；这里是放 combat 内、供可验收用的实现。
## 数值约定见 enemy-rules.md §4.3/§7：±12px 散开、每小怪最多 2~3 个拾取物。

const PICKUP_SCENE := preload("res://scenes/combat/pickup.tscn")
const MAX_PICKUPS_PER_KILL := 3
const SCATTER := 12.0
# 掉落物要做贴地：死亡点 at_pos 是敌人脚底(=碰撞地面顶)，也正是玩家站立的地面线。
# 物品贴图以节点原点居中，落地后可见像素底边 = 节点 y + 底边偏移：
#   血瓶/经验瓶 potion-crimson/azure.png：64px 帧内可见像素 y=14..64（瓶底贴帧底、帧顶空 14px），
#       缩放 0.52 → 底边偏移 = 32 × 0.52 = 16.64px（帧顶的透明留白不算）；
#   金币 item_coin.png：169px 满帧，缩放 0.12 → 半高 10.14px。
# 要瓶底正好落在碰撞地面顶面（草叶从上方盖住瓶底一点是正常的，不再把瓶底埋到地面线以下）
# → 上抬量 = 底边偏移。之前按“半高 − 8px”少抬了 8px，瓶底落在地面线下方 8px，
# 在草叶较高的地表/斜坡上就嵌进地里了。
const PICKUP_LIFT := 2.0
const ITEM_LIFT: Dictionary = {
	"coin": 10.14,          # 169px*0.12≈20.28px 高，半高 10.14 → 底边贴地面顶面
	"xp_shard": 16.64,      # 新连续帧贴图 potion-azure：32px(帧中心到帧底)*0.52=16.64 → 底边贴地面顶面
	"health_potion": 16.64, # 新连续帧贴图 potion-crimson：同规格 16.64
							# （两者帧内瓶身显示 26px 高，落地静止不浮动）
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
const GROUND_MASK := 3 | (1 << 7) # 地形 layer 1/2 + 第 8 层（见下方藤蔓通行格说明）
const GROUND_MAX_FALL := 800.0   # 往下找地面的最大距离（与苔蔓投手落点射线同规格）
# 第 8 层必须一起查：合作藤蔓通行时，玩家1正在攀爬的那几格跳台瓦片会被临时换成
# “只碰撞第 8 层”的通行格（第 2 层碰撞暂时消失）。射线若只查 1/2 层就会穿过通行格，
# 把高台上藤蔓投手的掉落物放到高台下方的地面——看起来像掉落物顺着梯子藤蔓滑了下去。
# 普通跳台瓦片第 0 物理层在运行时同时登记了第 8 层，形状与第 2 层相同，不会改变落点高度。

# --- 水域避让 ---
# 河流（LakeReserves 下的水面 Sprite2D）画在实心地面层之上，单靠贴地射线会把掉落物
# 放进水面里。这里按水面 Sprite 的实际世界矩形排除：落点落在水面内时，
# 从近到远向两侧找最近的实地（通常就是河上方的石桥/堤岸），再重新贴地。
# 横向外扩量要盖过 ±SCATTER，保证散开后的物品也整个在水面之外。
const WATER_MARGIN := 26.0
const WATER_SEARCH_STEP := 8.0
const WATER_SEARCH_MAX := 720.0
const WATER_SEARCH_ABOVE := 200.0  # 找实地时从水面顶上方多高处开始向下打射线
const WATER_BANK_FLAT_TOLERANCE := 4.0 # 左右各探 8px，高差超过它视为斜坡，不选作落点
const WATER_DEPTH_EXTENT := 1.0e6      # 水域纵向延伸到水下：水面下被遮住的实心层也算水域

# 测试用计数
var coins: int = 0
var xp: int = 0
var potions: int = 0
var eggs: int = 0

# 水域矩形缓存（按当前场景缓存；水面 Sprite 的世界矩形，横向已外扩 WATER_MARGIN，
# 纵向从水面顶一直延伸到水下，用来识别“落在水域里/水面下的实心层上”的落点）
var _water_rects: Array[Rect2] = []
var _water_scene_id: int = 0
var _water_scanned: bool = false

## 贴地补偿微调：默认 0，ITEM_LIFT 已让物品可见底边正好落在碰撞地面顶面。
## 实测第二关（winter_level 的 JumpFloor 地形）可视顶面就在碰撞顶面附近：
## 土石段高出 0~4px（均值约 1px），草叶段草尖高出 7~8px；底边贴碰撞顶面时既不会悬空，
## 草叶段也只是瓶底落在草丛里。之前第二关场景把它设为 8 反而把瓶底整体抬到地表上方 5~8px
## 造成悬空，已统一改回 0；保留该值仅作个别场景的手动微调。
@export var ground_lift_extra: float = 0.0

## 敌人死亡时由场景连接调用
func spawn(drop_table_id: String, at_pos: Vector2, _enemy_id: String = "", is_boss: bool = false) -> void:
	# 死亡点贴地投影：敌人在空中死亡时，掉落物也要落到所处地面顶边，不悬空；
	# 落点若在水域里，就近挪到岸上/河面上方的实地，不让掉落物掉进河里。
	at_pos = _resolve_landing(at_pos)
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
		# 横向散开后按散开后的 x 重新贴地：斜坡/台阶上 ±12px 内地面高度可能差出一截，
		# 沿用死亡点的地面高度会让一侧陷进地面、另一侧悬空。
		var dx := randf_range(-SCATTER, SCATTER)
		var ground_y := _scatter_ground_y(at_pos, dx)
		# 可视地表补偿：草皮装饰瓦片向上探出碰撞顶面时，物品底边要落在草皮顶面而不是被埋进去
		var art_lift := visual_ground_lift(_current_scene(), at_pos.x + dx, ground_y)
		p.global_position = Vector2(at_pos.x + dx, ground_y - lift - art_lift)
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

## 贴地投影 + 水域避让：先投影到脚下地面，再保证落点不在河里。
func _resolve_landing(at_pos: Vector2) -> Vector2:
	return _avoid_water(_snap_to_ground(at_pos))

## 落点若在水域矩形内，向两侧由近到远找最近的实地（平地、不在水域内），返回新的落点；
## 找不到时退回原落点（不改变原有行为）。
func _avoid_water(at_pos: Vector2) -> Vector2:
	var rects := _get_water_rects()
	if rects.is_empty() or not _in_water(at_pos, rects):
		return at_pos
	var water_top := _water_top_at(at_pos.x, rects)
	var search_top := minf(at_pos.y, water_top - WATER_SEARCH_ABOVE)
	var dist := WATER_SEARCH_STEP
	while dist <= WATER_SEARCH_MAX:
		for side in [-1.0, 1.0]:
			var x: float = at_pos.x + side * dist
			var ground := _bank_ground_y(x, search_top, rects)
			if not is_nan(ground):
				return Vector2(x, ground)
		dist += WATER_SEARCH_STEP
	return at_pos

## 在水域 x 范围内找一处平地落点：从 search_top 向下打射线，命中后要求左右 8px 高差不超过容差，
## 并且落点本身不在水域内。找不到返回 NAN。
func _bank_ground_y(x: float, search_top: float, rects: Array[Rect2]) -> float:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var params := PhysicsRayQueryParameters2D.create(
		Vector2(x, search_top), Vector2(x, search_top + GROUND_MAX_FALL), GROUND_MASK)
	params.exclude = _player_bodies_rid()
	var hit := space.intersect_ray(params)
	if hit.is_empty() or not hit.has("position"):
		return NAN
	var gy := (hit["position"] as Vector2).y
	if _in_water(Vector2(x, gy - 1.0), rects):
		return NAN
	# 平地校验：左右各 8px 的地面高度与落点相差不超过容差（斜坡/台阶/断崖不选）
	for off in [-8.0, 8.0]:
		var side_params := PhysicsRayQueryParameters2D.create(
			Vector2(x + float(off), gy - 12.0), Vector2(x + float(off), gy + 24.0), GROUND_MASK)
		side_params.exclude = params.exclude
		var side_hit := space.intersect_ray(side_params)
		if side_hit.is_empty() or not side_hit.has("position"):
			return NAN
		if absf((side_hit["position"] as Vector2).y - gy) > WATER_BANK_FLAT_TOLERANCE:
			return NAN
	return gy

## 收集当前场景的水域矩形：LakeReserves 下所有可见水面 Sprite2D 的实际世界矩形，
## 横向外扩 WATER_MARGIN（盖过 ±SCATTER），纵向从水面顶一直延伸到水下。
## LakeReserves 的脚本 river_flow.gd 只改 region_rect 切动画帧，尺寸保持帧大小（110×55）。
func _get_water_rects() -> Array[Rect2]:
	var scene: Node = get_tree().current_scene if get_tree().current_scene != null else self
	var sid := scene.get_instance_id()
	if sid != _water_scene_id or not _water_scanned:
		_water_scene_id = sid
		_water_scanned = true
		_water_rects = _collect_water_rects(scene)
	return _water_rects

func _collect_water_rects(scene: Node) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for lake in scene.find_children("LakeReserves*", "", true, false):
		for node in lake.find_children("*", "Sprite2D", true, false):
			var sprite := node as Sprite2D
			if sprite == null or sprite.texture == null or not sprite.visible:
				continue
			var size := sprite.region_rect.size if sprite.region_enabled else sprite.texture.get_size()
			if size.x <= 0.0 or size.y <= 0.0:
				continue
			var local := Rect2(-size * 0.5 if sprite.centered else Vector2.ZERO, size)
			var world: Rect2 = sprite.get_global_transform() * local
			out.append(Rect2(world.position.x - WATER_MARGIN, world.position.y,
				world.size.x + WATER_MARGIN * 2.0, WATER_DEPTH_EXTENT))
	return out

## 某点是否在水域内：x 在水面横向范围内（已含外扩），且 y 不低于水面顶（水面以下都算）。
func _in_water(point: Vector2, rects: Array[Rect2]) -> bool:
	for r in rects:
		if point.x >= r.position.x and point.x <= r.end.x \
				and point.y >= r.position.y and point.y <= r.position.y + r.size.y:
			return true
	return false

## 给定 x 处所在水域的水面顶 y（取覆盖该 x 的水域里最高的水面顶）；不在任何水域 x 范围时返回 INF。
func _water_top_at(x: float, rects: Array[Rect2]) -> float:
	var top := INF
	for r in rects:
		if x >= r.position.x and x <= r.end.x:
			top = minf(top, r.position.y)
	return top

## 横向散开后的落点高度：在 base.x + dx 处向下重新找地面顶面。
## 射线从死亡点地面线上方 SCATTER + 4px 起（足以覆盖 ±SCATTER 内 45° 斜坡的高差，
## 又不会从上方平台/高台阶的顶上越过去）；下方找不到地面时退回 base.y。
func _scatter_ground_y(base: Vector2, dx: float) -> float:
	if is_zero_approx(dx):
		return base.y
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var from := Vector2(base.x + dx, base.y - SCATTER - 4.0)
	var params := PhysicsRayQueryParameters2D.create(from, from + Vector2(0, GROUND_MAX_FALL), GROUND_MASK)
	params.exclude = _player_bodies_rid()
	var hit := space.intersect_ray(params)
	if hit.is_empty() or not hit.has("position"):
		return base.y
	return (hit["position"] as Vector2).y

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

## 可视地表补偿上限（草皮最高约 11px，留一点余量）
const VISUAL_LIFT_MAX := 14.0
## 瓦片贴图逐列最高不透明像素缓存：key = 贴图路径 + region → {tops, min_top, region_h}
static var _tile_art_cache: Dictionary = {}

func _current_scene() -> Node:
	return get_tree().current_scene if get_tree().current_scene != null else self

## 计算 (x, collision_y) 处可视地表顶面比碰撞顶面高出的像素数（0 表示地表与碰撞顶面齐平）。
## 第二关等关卡的跳台 TileMapLayer 在碰撞瓦片正上方叠了一层无碰撞的草皮/苔藓装饰瓦片，
## 草皮美术从该格底部向上探出 2~11px：掉落物若按碰撞顶面贴地，瓶底就会落到草皮顶面以下，
## 看起来像掉进地里。这里取碰撞瓦片正上方那一格装饰瓦片，按贴图在 x 所在像素列的最高
## 不透明像素算出草皮顶面；整格实心的背景填充瓦片（顶行就有像素）不当作地表。
static func visual_ground_lift(scene: Node, x: float, collision_y: float) -> float:
	if scene == null:
		return 0.0
	var best := 0.0
	for n in scene.find_children("*", "TileMapLayer", true, false):
		var layer := n as TileMapLayer
		if layer == null or layer.tile_set == null or not layer.is_visible_in_tree():
			continue
		var ts := layer.tile_set
		if ts.tile_size.x <= 0 or ts.tile_size.y <= 0 or ts.get_physics_layers_count() <= 0:
			continue
		# 碰撞顶面往下 1px 所在格即碰撞瓦片
		var local := layer.to_local(Vector2(x, collision_y + 1.0))
		var cell := layer.local_to_map(local)
		var tile_data := layer.get_cell_tile_data(cell)
		if tile_data == null or tile_data.get_collision_polygons_count(0) <= 0:
			continue
		var above := cell + Vector2i(0, -1)
		var art := _tile_art(layer, above)
		if art.is_empty():
			continue
		var tops: PackedInt32Array = art["tops"]
		var region_h := int(art["region_h"])
		if int(art["min_top"]) <= 0 or region_h <= 0 or tops.is_empty():
			continue
		var center_local := layer.map_to_local(above)
		var scale_y := absf(layer.global_scale.y)
		var cell_top_world := (layer.global_transform * (center_local - Vector2(ts.tile_size) * 0.5)).y
		var cell_bottom_world := cell_top_world + float(ts.tile_size.y) * scale_y
		# 只认紧贴碰撞顶面上方的那一格装饰瓦片
		if absf(cell_bottom_world - collision_y) > 2.0:
			continue
		var tile_left := center_local.x - float(ts.tile_size.x) * 0.5
		var fx := clampf((local.x - tile_left) / float(ts.tile_size.x), 0.0, 0.9999)
		var col := clampi(int(floor(fx * float(tops.size()))), 0, tops.size() - 1)
		var top_row := int(tops[col])
		if top_row < 0:
			continue
		var art_top_world := cell_top_world + float(top_row) / float(region_h) * float(ts.tile_size.y) * scale_y
		best = maxf(best, collision_y - art_top_world)
	return clampf(best, 0.0, VISUAL_LIFT_MAX)

## 读取某格图集瓦片的逐列最高不透明像素（相对 region 顶部的行号；-1 表示该列全透明）
static func _tile_art(layer: TileMapLayer, cell: Vector2i) -> Dictionary:
	if layer.get_cell_tile_data(cell) == null:
		return {}
	var src_id := layer.get_cell_source_id(cell)
	var src := layer.tile_set.get_source(src_id) as TileSetAtlasSource
	if src == null or src.texture == null:
		return {}
	var coords := layer.get_cell_atlas_coords(cell)
	var region := src.get_tile_texture_region(coords)
	if region.size.x <= 0.0 or region.size.y <= 0.0:
		return {}
	var key := "%s|%s" % [src.texture.resource_path, str(region)]
	if _tile_art_cache.has(key):
		return _tile_art_cache[key]
	var img := src.texture.get_image()
	if img == null:
		return {}
	if img.is_compressed():
		img.decompress()
	var rx := int(region.position.x)
	var ry := int(region.position.y)
	var rw := mini(int(region.size.x), img.get_width() - rx)
	var rh := mini(int(region.size.y), img.get_height() - ry)
	if rw <= 0 or rh <= 0:
		return {}
	var tops := PackedInt32Array()
	tops.resize(rw)
	var min_top := rh
	for cx in range(rw):
		var top := -1
		for cy in range(rh):
			if img.get_pixel(rx + cx, ry + cy).a > 0.1:
				top = cy
				break
		tops[cx] = top
		if top >= 0 and top < min_top:
			min_top = top
	var info := {"tops": tops, "min_top": min_top, "region_h": rh}
	_tile_art_cache[key] = info
	return info

## 灵宠蛋特例：固定 1 个蛋，外观走 pickup 统一定义，寿命 60s，落点公式同其他掉落物。
## at_pos 已由 spawn() 做过贴地投影 + 水域避让（灵宠在空中死亡时蛋也落在地面顶边、不落进河里）。
func _spawn_egg(item_id: String, at_pos: Vector2) -> void:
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
