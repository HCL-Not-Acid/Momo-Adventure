class_name ChestNormalWinter
extends Node2D
## 普通宝箱交互脚本
##
## 挂载节点：chest_normal.tscn 的根节点 ChestNormalWinter
## 子节点结构：
##   - Area2D（子节点 CollisionShape2D，交互触发区域）
##   - Sprite2D（显示宝箱精灵）
## 素材：res://game/assets/backgrounds/chest.png（横向精灵表，共 4 帧）
##   帧 0 = 关闭 | 帧 1 = 准备打开 | 帧 2 = 打开 | 帧 3 = 打开发光
##
## 机制：
##   1) 玩家进入 Area2D 范围 → 显示【按E打开】提示；
##   2) 玩家1在范围内按 E（interact）或玩家2按拾取键（p2_pickup：小键盘模式=小键盘4，无小键盘模式=P）
##      → 顺序播放 4 帧开启动画；
##   3) 只能打开一次，开完不再响应交互；
##   4) 开完动画后按全局固定奖池发放奖励：3~5 个彩虹瓶、8 个血瓶、12 个经验瓶
##      随机分配给 new_forest 的 8 个宝箱；每箱 2~4 个且至少含 1 血瓶 + 1 经验瓶，
##      掉落物之间水平间距随机 -4~-1px（允许小幅覆盖），底部不超过宝箱底部 4px；
##      弹起和落地都会被 layer 2 地形挡住，不会穿过碰撞体。
##      复用 pickup.tscn，生成逻辑见 _give_reward()。

signal opened(chest: ChestNormalWinter)

const FRAME_CLOSED := 0
const FRAME_READY := 1
const FRAME_OPEN := 2
const FRAME_GLOW := 3

@export var hint_text: String = "按E打开"
@export var hint_offset: Vector2 = Vector2(0, -44)
## 每帧动画时长（秒）
@export var frame_duration: float = 0.18
## 交互感应区尺寸（自动贴着 Sprite 中心摆放）
@export var sensor_size: Vector2 = Vector2(48, 48)

@onready var _area: Area2D = $Area2D
@onready var _sprite: Sprite2D = $Sprite2D

var _is_opened := false
var _player1_in_range := false
var _player2_in_range := false
var _hint: Label
## 全局随机只初始化一次，保证每次进关卡的 -4~-1px 间距都不同
static var _rng_ready := false


func _ready() -> void:
	if not _rng_ready:
		randomize()
		_rng_ready = true

	# 横向精灵表：4 帧
	_sprite.hframes = 4
	_sprite.frame = FRAME_CLOSED

	# 让交互感应区贴着 Sprite，而不是留在默认原点
	_fit_sensor()

	_hint = _create_hint()
	_hint.visible = false

	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)


func _unhandled_input(event: InputEvent) -> void:
	if _is_opened:
		return
	if _player1_in_range and event.is_action_pressed("interact"):
		open()
		return
	# 玩家2的开箱键跟随 Player2Keys 模式：小键盘模式=小键盘4，无小键盘模式=P
	if _player2_in_range and event.is_action_pressed("p2_pickup"):
		open()


## 打开宝箱（只会生效一次）
func open() -> void:
	if _is_opened:
		return
	_is_opened = true
	_hint.visible = false
	SfxManager.play("chest_open", global_position, 1.0, 3.0)
	_play_open_animation()


func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("players"):
		return
	if body.is_in_group("player_two"):
		_player2_in_range = true
	else:
		_player1_in_range = true
	if not _is_opened:
		_hint.visible = true


func _on_body_exited(body: Node2D) -> void:
	if not body.is_in_group("players"):
		return
	if body.is_in_group("player_two"):
		_player2_in_range = false
	else:
		_player1_in_range = false
	_hint.visible = not _is_opened and (_player1_in_range or _player2_in_range)


## 播放开启动画：顺序播放 4 帧（关闭 → 准备打开 → 打开 → 打开发光）
func _play_open_animation() -> void:
	var tween := create_tween()
	tween.tween_callback(_set_frame.bind(FRAME_CLOSED))
	tween.tween_interval(frame_duration)
	tween.tween_callback(_set_frame.bind(FRAME_READY))
	tween.tween_interval(frame_duration)
	tween.tween_callback(_set_frame.bind(FRAME_OPEN))
	tween.tween_interval(frame_duration)
	tween.tween_callback(_set_frame.bind(FRAME_GLOW))
	tween.tween_callback(_on_open_animation_finished)


func _set_frame(frame: int) -> void:
	_sprite.frame = frame


func _on_open_animation_finished() -> void:
	opened.emit(self)
	_give_reward()


## 将 Area2D 的碰撞形状对齐到 Sprite 中心，尺寸用 sensor_size
## （运行时生成新形状，不依赖场景文件里 CollisionShape2D 的设置）
func _fit_sensor() -> void:
	var shape := _area.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape == null:
		return
	var rect := RectangleShape2D.new()
	rect.size = sensor_size
	shape.shape = rect
	shape.position = _sprite.position


## ---- 宝箱掉落奖励 ----
## 复用 combat 板块的拾取物场景 pickup.tscn（经验/血瓶/彩虹瓶的外观、缩放、
## E 键拾取交互、30s 寿命都由 pickup.gd 处理，这里只负责随机分配和摆放位置）。
## 全局奖池：8 个宝箱合计 3~5 个彩虹瓶、8 个血瓶、12 个经验瓶；
## 每箱先固定 1 血瓶 + 1 经验瓶，再随机补足到 2~4 个，三种物品总数固定。
const PICKUP_SCENE := preload("res://scenes/combat/pickup.tscn")
## 弹出效果参数：物品从箱口向上抛出后落到地面基线
## 弹起最高点相对落点的高度（px）
const POP_HEIGHT := 34.0
## 弹出全程耗时（秒）
const POP_TIME := 0.45
## 全局奖池配置
const RAINBOW_TOTAL_MIN := 3
const RAINBOW_TOTAL_MAX := 5
const HEALTH_TOTAL := 12
const XP_TOTAL := 14
## 每个宝箱掉落数量
const DROP_PER_CHEST_MIN := 2
const DROP_PER_CHEST_MAX := 4
## 掉落物之间水平间距范围（px，随机整数；负数表示可视边界互相覆盖）
const DROP_GAP_MIN := -4.0
const DROP_GAP_MAX := -1.0
## 掉落物底部最多低于宝箱底部 4px
const DROP_BOTTOM_MARGIN := 4.0
## 与地形碰撞体保持的固定间隙（px），不受掉落物互相覆盖影响
const TERRAIN_CLEARANCE := 1.0
## 地形碰撞掩码：layer 2（位掩码 1 << 1 = 2），不包含 layer 1 的玩家
const GROUND_MASK := 2
## 地形射线两端探出余量（px）
const GROUND_RAY_PAD := 4.0

## 各物品掉落权重（仅作兜底；正常走全局奖池）
const DROP_WEIGHTS: Dictionary = {
	"rainbow_potion": 1.0,
	"xp_shard": 3.0,
	"health_potion": 1.5,
}
## 各物品每次掉落的数量范围 [min, max]
## 全部固定为 1，保证奖池中的“一个瓶子”对应一个拾取物。
const AMOUNT_BY_ITEM: Dictionary = {
	"rainbow_potion": [1, 1],
	"xp_shard": [1, 1],
	"health_potion": [1, 1],
}
## 共享奖池：按当前场景构建一次，所有宝箱实例共用。
static var _reward_plan_scene: Object = null
static var _reward_plan: Array[Array] = []


## 奖励生成接口：开启动画结束后发放本箱在全局奖池中分配到的物品
func _give_reward() -> void:
	_ensure_reward_plan()
	var items: Array[String] = _items_for_this_chest()
	if items.is_empty():
		return

	# 先实例化全部拾取物并按实际显示尺寸排布，保证视觉边界之间至少留 1px，互不覆盖。
	var pickups: Array[Area2D] = []
	var sizes: Array[Vector2] = []
	for item_id in items:
		var p: Area2D = PICKUP_SCENE.instantiate() as Area2D
		var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
		parent.add_child(p)
		var amount_range: Array = AMOUNT_BY_ITEM.get(item_id, [1, 1])
		var amount: int = randi_range(amount_range[0], maxi(amount_range[0], amount_range[1]))
		p.setup(item_id, amount)
		pickups.append(p)
		sizes.append(_pickup_display_size(p))

	var layout: Array[Dictionary] = _layout_lands(sizes)
	for i in pickups.size():
		var landing: Vector2 = layout[i]["land"]
		var start: Vector2 = layout[i]["start"]
		_animate_pickup(pickups[i], landing, start)


## 按当前场景构建一次全局奖池：彩虹瓶 3~5、血瓶 8、经验瓶 12，
## 每箱先固定 1 血瓶 + 1 经验瓶，再随机补足到 2~4 个；
## 用节点遍历收集箱子，不依赖自定义类名过滤。
func _ensure_reward_plan() -> void:
	var scene: Object = get_tree().current_scene
	if _reward_plan_scene == scene and not _reward_plan.is_empty():
		return
	_reward_plan_scene = scene
	_reward_plan.clear()

	var chests: Array[ChestNormalWinter] = []
	if scene is Node:
		for c in (scene as Node).find_children("*", "", true, false):
			if c is ChestNormalWinter:
				chests.append(c as ChestNormalWinter)
	if chests.is_empty():
		chests.append(self)

	var pool: Array[String] = []
	var rainbow_count: int = randi_range(RAINBOW_TOTAL_MIN, RAINBOW_TOTAL_MAX)
	for i in rainbow_count:
		pool.append("rainbow_potion")
	for i in HEALTH_TOTAL:
		pool.append("health_potion")
	for i in XP_TOTAL:
		pool.append("xp_shard")
	pool.shuffle()

	# 先决定每箱总数：基础 2 个，再把剩余数量随机追加到各箱（最多 4 个）。
	var counts: Array[int] = []
	for i in chests.size():
		counts.append(DROP_PER_CHEST_MIN)
	var extra: int = clampi(
		pool.size() - DROP_PER_CHEST_MIN * chests.size(),
		0,
		chests.size() * (DROP_PER_CHEST_MAX - DROP_PER_CHEST_MIN)
	)
	var order: Array[int] = []
	for i in chests.size():
		order.append(i)
	order.shuffle()
	for i in extra:
		counts[order[i % order.size()]] += 1

	# 每箱基础奖励固定为血瓶 + 经验瓶各 1 个，剩余奖池再随机分配。
	var remaining: Array[String] = pool.duplicate()
	for i in chests.size():
		var plan: Array[String] = []
		var health: String = _take_from_pool(remaining, "health_potion")
		var xp: String = _take_from_pool(remaining, "xp_shard")
		if not health.is_empty():
			plan.append(health)
		if not xp.is_empty():
			plan.append(xp)
		_reward_plan.append(plan)

	remaining.shuffle()
	for i in chests.size():
		while _reward_plan[i].size() < counts[i] and not remaining.is_empty():
			_reward_plan[i].append(String(remaining.pop_back()))


## 从剩余奖池中取走一个指定物品；取不到时返回空字符串。
func _take_from_pool(pool: Array[String], item_id: String) -> String:
	var idx: int = pool.find(item_id)
	if idx < 0:
		return ""
	return String(pool.pop_at(idx))


## 返回当前箱子分配到的物品列表；用节点遍历顺序做稳定索引。
func _items_for_this_chest() -> Array[String]:
	var scene: Object = get_tree().current_scene
	if scene == null or not (scene is Node) or _reward_plan.is_empty():
		return []
	var chests: Array[ChestNormalWinter] = []
	for c in (scene as Node).find_children("*", "", true, false):
		if c is ChestNormalWinter:
			chests.append(c as ChestNormalWinter)
	var idx: int = chests.find(self)
	if idx < 0 or idx >= _reward_plan.size():
		idx = 0
	var result: Array[String] = []
	for item in _reward_plan[idx]:
		result.append(String(item))
	return result


## 读取拾取物当前贴图的实际显示尺寸（跟随 pickup.gd 设置的缩放）
func _pickup_display_size(p: Area2D) -> Vector2:
	var sprite: Sprite2D = p.get_node_or_null("Sprite") as Sprite2D
	if sprite == null or sprite.texture == null:
		return Vector2(20.0, 26.0)
	var texture_size: Vector2 = sprite.texture.get_size()
	return Vector2(
		texture_size.x * absf(sprite.scale.x),
		texture_size.y * absf(sprite.scale.y)
	)


## 宝箱精灵底部的世界 y 坐标（宝箱贴图 hframes=4，取当前帧高度）
func _chest_bottom_y() -> float:
	if _sprite.texture == null:
		return global_position.y
	var frame_rect: Rect2 = _sprite.get_rect()
	var half_h: float = frame_rect.size.y * 0.5 * absf(_sprite.scale.y)
	return _sprite.global_position.y + half_h


## 所有掉落物默认对齐同一条底部基线（宝箱底部 + DROP_BOTTOM_MARGIN），不悬空。
## 按每个拾取物的实际显示尺寸从左到右摆放，视觉边界随机覆盖 1~4px；
## 若该位置上方有 layer 2 地形，就把落点停在碰撞体上方。
## 返回每个物品的起点与落点：起点与落点共享同一水平间距，弹出过程中间距不变。
func _layout_lands(sizes: Array[Vector2]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var count: int = sizes.size()
	if count == 0:
		return result

	var bottom: float = _chest_bottom_y() + DROP_BOTTOM_MARGIN
	var gaps: Array[float] = []
	var total_width: float = 0.0
	for i in count:
		total_width += sizes[i].x
		if i < count - 1:
			var gap := float(randi_range(int(DROP_GAP_MIN), int(DROP_GAP_MAX)))
			gaps.append(gap)
			total_width += gap

	var x: float = global_position.x - total_width * 0.5
	for i in count:
		var size: Vector2 = sizes[i]
		var land := Vector2(x + size.x * 0.5, bottom - size.y * 0.5)
		land = _clamp_land_to_terrain(land, size.y)
		result.append({
			"land": land,
			"start": Vector2(land.x, global_position.y),
		})
		x += size.x + (gaps[i] if i < gaps.size() else 0.0)
	return result


## 让拾取物从箱口向上抛出后落到同一条底部基线；x 固定，水平间隔在动画全程保留
func _animate_pickup(p: Area2D, land: Vector2, start: Vector2) -> void:
	p.global_position = start
	var height: float = _pickup_display_size(p).y
	var apex_y: float = _clamp_apex_to_terrain(start, land.y - POP_HEIGHT, height)
	var t := p.create_tween()
	t.set_parallel(true)
	t.tween_property(p, "global_position:y", apex_y, POP_TIME * 0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.chain().tween_property(p, "global_position:y", land.y, POP_TIME * 0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## 向下检测地形：若默认落点上方有 layer 2 碰撞体，就把落点停在它上方。
## 常规地面与默认落点只差 DROP_BOTTOM_MARGIN，视为正常贴地而不是障碍。
func _clamp_land_to_terrain(land: Vector2, height: float) -> Vector2:
	var world: World2D = get_world_2d()
	if world == null:
		return land
	var half_h: float = height * 0.5
	var from := Vector2(land.x, minf(global_position.y, land.y) - GROUND_RAY_PAD)
	var to := Vector2(land.x, land.y + half_h + GROUND_RAY_PAD)
	var params := PhysicsRayQueryParameters2D.create(from, to, GROUND_MASK)
	params.collide_with_areas = false
	var hit := world.direct_space_state.intersect_ray(params)
	if hit.is_empty() or not hit.has("position"):
		return land
	var surface_y: float = (hit["position"] as Vector2).y
	# 草皮装饰瓦片高于碰撞顶面时，落点同步上抬到可视地表，避免瓶底埋进草皮/地里
	var art_lift: float = DropSpawner.visual_ground_lift(_scene_root(), land.x, surface_y)
	if surface_y >= land.y + half_h - DROP_BOTTOM_MARGIN:
		var bottom_y: float = land.y + half_h
		var target_bottom: float = surface_y - art_lift
		if target_bottom < bottom_y:
			return Vector2(land.x, land.y - (bottom_y - target_bottom))
		return land
	return Vector2(land.x, minf(land.y, surface_y - half_h - TERRAIN_CLEARANCE - art_lift))

func _scene_root() -> Node:
	return get_tree().current_scene if get_tree().current_scene != null else self


## 向上检测地形：弹起时若碰到 layer 2 碰撞体，就压低最高点，避免穿顶。
func _clamp_apex_to_terrain(start: Vector2, apex_y: float, height: float) -> float:
	var world: World2D = get_world_2d()
	if world == null:
		return apex_y
	var half_h: float = height * 0.5
	var from := Vector2(start.x, start.y - half_h)
	var to := Vector2(start.x, apex_y - half_h - GROUND_RAY_PAD)
	if to.y >= from.y:
		return apex_y
	var params := PhysicsRayQueryParameters2D.create(from, to, GROUND_MASK)
	params.collide_with_areas = false
	var hit := world.direct_space_state.intersect_ray(params)
	if hit.is_empty() or not hit.has("position"):
		return apex_y
	var underside_y: float = (hit["position"] as Vector2).y
	return maxf(apex_y, underside_y + half_h + TERRAIN_CLEARANCE)


## 运行时创建【按E打开】提示 Label（无需在编辑器中手动添加节点）
## 提示以 Sprite 正上方为中心，hint_offset 为相对 Sprite 的偏移
func _create_hint() -> Label:
	var label := Label.new()
	label.name = "InteractHint"
	label.text = hint_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(160, 20)
	label.position = _sprite.position + Vector2(
		hint_offset.x - label.size.x * 0.5,
		hint_offset.y - label.size.y * 0.5)

	var settings := LabelSettings.new()
	settings.font_size = 12
	settings.outline_size = 4
	settings.outline_color = Color.BLACK
	label.label_settings = settings

	add_child(label)
	return label
