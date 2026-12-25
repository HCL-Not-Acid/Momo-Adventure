class_name ChestNormal
extends Node2D
## 普通宝箱交互脚本
##
## 挂载节点：chest_normal.tscn 的根节点 ChestNormal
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
##      掉落物之间水平间距随机 -4~-1px（允许小幅覆盖），
##      所有掉落物的可见像素底边对齐同一条基线（宝箱箱体可见底边 = 宝箱脚下的地面线），
##      彼此齐平且贴合地面（贴图透明留白不参与对齐，彩虹瓶也不上下浮动）；
##      弹起和落地都会被 layer 2 地形挡住，不会穿过碰撞体。
##      复用 pickup.tscn，生成逻辑见 _give_reward()。

signal opened(chest: ChestNormal)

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
const HEALTH_TOTAL := 8
const XP_TOTAL := 12
## 每个宝箱掉落数量
const DROP_PER_CHEST_MIN := 2
const DROP_PER_CHEST_MAX := 4
## 掉落物之间水平间距范围（px，随机整数；负数表示可视边界互相覆盖）
const DROP_GAP_MIN := -4.0
const DROP_GAP_MAX := -1.0
## 弹起时与地形碰撞体保持的固定间隙（px），避免穿顶
const TERRAIN_CLEARANCE := 1.0
## 地形碰撞掩码：layer 2（位掩码 1 << 1 = 2），不包含 layer 1 的玩家
const GROUND_MASK := 2
## 向上检测顶面时射线探出余量（px）
const GROUND_RAY_PAD := 4.0
## 宝箱贴图 chest.png：单帧 384×1024，箱体实心部分（alpha≥64）在帧内 y=416..676，
## 帧下方的淡光晕/火星不算箱体 → 箱体可见底边在帧内 y=676。
const CHEST_BODY_BOTTOM_RATIO := 676.0 / 1024.0
## 在宝箱正下方找地面的最大下探距离（px）
const GROUND_SEARCH_DOWN := 240.0
## 箱体可见底边与脚下地面碰撞顶面的容差（px）：
## 宝箱摆在地面上时箱底 ≈ 地面顶面（跳台砖顶部有几 px 透明留白，箱底会比碰撞顶面低 4~5px，
## 正好落在砖块可视顶边上），视为“已放在地面上”，基线直接取箱底；
## 只有箱底高出地面（悬空）或低于地面（深埋）超过容差时，基线才改用地面顶面。
const CHEST_FLOAT_TOLERANCE := 2.0
const CHEST_EMBED_TOLERANCE := 6.0
## 判定“物品正下方是和宝箱脚下同高度的实地”时的射线范围与高度容差（px）
const LEVEL_PROBE_UP := 24.0
const LEVEL_PROBE_DOWN := 24.0
const LEVEL_TOLERANCE := 1.5
## 整组物品压到缺口/高台时左右平移的步长与最远距离（px）
const SHIFT_STEP := 2.0
const SHIFT_MAX := 80.0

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

	# 先实例化全部拾取物，量出各自的可见像素尺寸（贴图透明留白不算）再排布，
	# 保证所有物品的可见底边落在同一条基线上、彼此齐平。
	var pickups: Array[Area2D] = []
	var visuals: Array[Dictionary] = []
	for item_id in items:
		var p: Area2D = PICKUP_SCENE.instantiate() as Area2D
		var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
		parent.add_child(p)
		var amount_range: Array = AMOUNT_BY_ITEM.get(item_id, [1, 1])
		var amount: int = randi_range(amount_range[0], maxi(amount_range[0], amount_range[1]))
		p.setup(item_id, amount)
		_stop_pickup_float(p)
		pickups.append(p)
		visuals.append(_pickup_visual(p))

	var layout: Array[Dictionary] = _layout_lands(visuals)
	for i in pickups.size():
		var landing: Vector2 = layout[i]["land"]
		var start: Vector2 = layout[i]["start"]
		_animate_pickup(pickups[i], landing, start, visuals[i])


## 按当前场景构建一次全局奖池：彩虹瓶 3~5、血瓶 8、经验瓶 12，
## 每箱先固定 1 血瓶 + 1 经验瓶，再随机补足到 2~4 个；
## 用节点遍历收集箱子，不依赖自定义类名过滤。
func _ensure_reward_plan() -> void:
	var scene: Object = get_tree().current_scene
	if _reward_plan_scene == scene and not _reward_plan.is_empty():
		return
	_reward_plan_scene = scene
	_reward_plan.clear()

	var chests: Array[ChestNormal] = []
	if scene is Node:
		for c in (scene as Node).find_children("*", "", true, false):
			if c is ChestNormal:
				chests.append(c as ChestNormal)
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
	var chests: Array[ChestNormal] = []
	for c in (scene as Node).find_children("*", "", true, false):
		if c is ChestNormal:
			chests.append(c as ChestNormal)
	var idx: int = chests.find(self)
	if idx < 0 or idx >= _reward_plan.size():
		idx = 0
	var result: Array[String] = []
	for item in _reward_plan[idx]:
		result.append(String(item))
	return result


## 各物品可见外观的缓存（item_id → {size, top, bottom}），避免每次开箱都重新读贴图像素
static var _visual_cache: Dictionary = {}


## 测量拾取物的“可见像素”外观（贴图透明留白不算，跟随 pickup.gd 设置的缩放）：
##   size.x = 可见宽度（已乘显示缩放）
##   top    = 可见顶边相对节点原点的 y 偏移（上方为负）
##   bottom = 可见底边相对节点原点的 y 偏移（下方为正）
## 例：potion-*.png 单帧 64px，第 1 行可见像素 y=14..64（瓶底贴帧底、帧顶空 14px），
## 血瓶/经验瓶缩放 0.52 → top=-9.36、bottom=+16.64、可见高 26px；
## 彩虹瓶缩放 0.4 → top=-7.2、bottom=+12.8、可见高 20px。贴图以节点原点居中显示。
func _pickup_visual(p: Area2D) -> Dictionary:
	var item_id := str(p.get("item_id"))
	if not item_id.is_empty() and _visual_cache.has(item_id):
		return _visual_cache[item_id]
	var size := Vector2(20.0, 26.0)
	var top := -13.0
	var bottom := 13.0
	var sprite := p.get_node_or_null("Sprite") as Sprite2D
	if sprite != null and sprite.texture != null:
		var tex_size: Vector2 = sprite.texture.get_size()
		var visible := Rect2(Vector2.ZERO, tex_size)
		var img: Image = sprite.texture.get_image()
		if img != null and not img.is_empty():
			var used: Rect2i = img.get_used_rect()
			if used.size.x > 0 and used.size.y > 0:
				visible = Rect2(used)
		# 帧内像素 y 换成相对节点原点（帧中心）的偏移
		top = (visible.position.y - tex_size.y * 0.5) * absf(sprite.scale.y)
		bottom = (visible.end.y - tex_size.y * 0.5) * absf(sprite.scale.y)
		size = Vector2(visible.size.x * absf(sprite.scale.x), bottom - top)
	var info := {"size": size, "top": top, "bottom": bottom}
	if not item_id.is_empty():
		_visual_cache[item_id] = info
	return info


## 宝箱掉落物落地后要静止贴地：停掉 pickup.gd 在 _ready 里给非 grounded 物品（彩虹瓶）启动的
## 上下浮动 tween 并复位精灵偏移，否则彩虹瓶底边会在 0~2px 间来回跳、和血瓶/经验瓶不齐平。
## （pickup.gd 不在本次改动范围内，这里只在该拾取物实例上停掉浮动。）
func _stop_pickup_float(p: Area2D) -> void:
	var tween: Variant = p.get("_float_tween")
	if tween is Tween and (tween as Tween).is_valid():
		(tween as Tween).kill()
	p.set("_float_tween", null)
	var sprite := p.get_node_or_null("Sprite") as Sprite2D
	if sprite != null:
		sprite.position.y = 0.0


## 在 x 处向下找 layer 2 地形顶面；from_y 往下 depth 内没有地形时返回 NAN。
func _terrain_y_at(x: float, from_y: float, depth: float) -> float:
	var world: World2D = get_world_2d()
	if world == null:
		return NAN
	var params := PhysicsRayQueryParameters2D.create(Vector2(x, from_y), Vector2(x, from_y + depth), GROUND_MASK)
	params.collide_with_areas = false
	var hit := world.direct_space_state.intersect_ray(params)
	if hit.is_empty() or not hit.has("position"):
		return NAN
	return (hit["position"] as Vector2).y


## 宝箱正下方的地面碰撞顶面（射线从箱体中心向下找）；找不到返回 NAN。
func _drop_ground_y() -> float:
	return _terrain_y_at(global_position.x, global_position.y, GROUND_SEARCH_DOWN)


## x 正下方是否和宝箱脚下是同一高度的实地：从地面线上方 LEVEL_PROBE_UP 往下探，
## 命中的顶面必须和 ground_y 齐平（±LEVEL_TOLERANCE）。
## 缺口/断崖（探不到地面）或高台/台阶（顶面更高）都返回 false。
func _is_level_ground_at(x: float, ground_y: float) -> bool:
	if is_nan(ground_y):
		return true
	var y: float = _terrain_y_at(x, ground_y - LEVEL_PROBE_UP, LEVEL_PROBE_UP + LEVEL_PROBE_DOWN)
	if is_nan(y):
		return false
	return absf(y - ground_y) <= LEVEL_TOLERANCE


## 宝箱箱体可见底边的世界 y 坐标：宝箱贴图 hframes=4，帧 384×1024，箱体实心部分底边在帧内
## y=676（帧下半部分其余是透明留白和淡光晕，不能拿整帧矩形当箱底，否则基线会偏低约 36px）。
func _chest_bottom_y() -> float:
	if _sprite.texture == null:
		return _sprite.global_position.y
	var frame_rect: Rect2 = _sprite.get_rect()
	var local_bottom: float = frame_rect.position.y + frame_rect.size.y * CHEST_BODY_BOTTOM_RATIO
	return _sprite.global_position.y + local_bottom * absf(_sprite.scale.y)


## 掉落物底边的共同基线：宝箱箱体可见底边。宝箱就摆在地面上，这条线就是玩家看到的地面线，
## 物品可见底边与箱底齐平即“齐平且贴合地面”（跳台砖顶部有几 px 透明留白也一并贴合）。
## 若宝箱明显悬空或深埋（箱底与脚下地面碰撞顶面差超出容差），基线改用地面顶面。
func _drop_baseline_y(ground_y: float) -> float:
	var chest_bottom: float = _chest_bottom_y()
	if is_nan(ground_y):
		return chest_bottom
	var sink: float = chest_bottom - ground_y
	if sink < -CHEST_FLOAT_TOLERANCE or sink > CHEST_EMBED_TOLERANCE:
		return ground_y
	return chest_bottom


## 所有掉落物的可见底边对齐同一条基线（见 _drop_baseline_y），按各自的可见宽度从左到右摆放，
## 间距随机 -4~-1px（允许小幅覆盖）。整组默认以宝箱为中心；若某个物品正下方不是和宝箱脚下
## 同高度的实地（缺口、断崖、高台），整组左右平移（每次 2px、由近到远）直到每个物品正下方
## 都是同高度的实地；实在找不到才保持居中。
## 返回每个物品的起点与落点：起点在箱口（宝箱节点 y），落点 y = 基线 − 该物品可见底边偏移。
func _layout_lands(visuals: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var count: int = visuals.size()
	if count == 0:
		return result

	var ground_y: float = _drop_ground_y()
	var bottom: float = _drop_baseline_y(ground_y)

	# 每个物品中心相对“整组左边缘”的偏移，以及整组可见宽度
	var offsets: Array[float] = []
	var total_width: float = 0.0
	for i in count:
		var width: float = (visuals[i]["size"] as Vector2).x
		offsets.append(total_width + width * 0.5)
		total_width += width
		if i < count - 1:
			total_width += float(randi_range(int(DROP_GAP_MIN), int(DROP_GAP_MAX)))

	var shift: float = _find_level_shift(offsets, total_width, ground_y)
	var left: float = global_position.x - total_width * 0.5 + shift
	for i in count:
		var cx: float = left + offsets[i]
		result.append({
			"land": Vector2(cx, bottom - float(visuals[i]["bottom"])),
			"start": Vector2(cx, global_position.y),
		})
	return result


## 从居中位置开始由近到远尝试整组左右平移，返回能让每个物品正下方都是同高度实地的最小位移；
## 找不到（或地面未知）返回 0，保持居中。
func _find_level_shift(offsets: Array[float], total_width: float, ground_y: float) -> float:
	if is_nan(ground_y):
		return 0.0
	var center_left: float = global_position.x - total_width * 0.5
	var max_steps: int = int(ceil(SHIFT_MAX / SHIFT_STEP))
	for step in max_steps + 1:
		var dirs: Array[float] = []
		if step == 0:
			dirs.append(0.0)
		else:
			dirs.append(-1.0)
			dirs.append(1.0)
		for dir in dirs:
			var shift: float = dir * float(step) * SHIFT_STEP
			var all_level := true
			for off in offsets:
				if not _is_level_ground_at(center_left + shift + off, ground_y):
					all_level = false
					break
			if all_level:
				return shift
	return 0.0


## 让拾取物从箱口向上抛出后落到基线；x 固定，水平间隔在动画全程保留
func _animate_pickup(p: Area2D, land: Vector2, start: Vector2, visual: Dictionary) -> void:
	p.global_position = start
	var apex_y: float = _clamp_apex_to_terrain(start, land.y - POP_HEIGHT, float(visual["top"]))
	var t := p.create_tween()
	t.set_parallel(true)
	t.tween_property(p, "global_position:y", apex_y, POP_TIME * 0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.chain().tween_property(p, "global_position:y", land.y, POP_TIME * 0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## 向上检测地形：弹起时若碰到 layer 2 碰撞体，就压低最高点，避免物品可见顶边穿顶。
## top_offset 是物品可见顶边相对节点原点的 y 偏移（上方为负）。
func _clamp_apex_to_terrain(start: Vector2, apex_y: float, top_offset: float) -> float:
	var world: World2D = get_world_2d()
	if world == null:
		return apex_y
	var from := Vector2(start.x, start.y + top_offset)
	var to := Vector2(start.x, apex_y + top_offset - GROUND_RAY_PAD)
	if to.y >= from.y:
		return apex_y
	var params := PhysicsRayQueryParameters2D.create(from, to, GROUND_MASK)
	params.collide_with_areas = false
	var hit := world.direct_space_state.intersect_ray(params)
	if hit.is_empty() or not hit.has("position"):
		return apex_y
	var underside_y: float = (hit["position"] as Vector2).y
	# 节点原点最高只能到 underside_y - top_offset - 间隙，否则可见顶边会穿进碰撞体
	return maxf(apex_y, underside_y - top_offset + TERRAIN_CLEARANCE)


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
