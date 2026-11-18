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
##   2) 在范围内按下 E（输入动作 interact）→ 顺序播放 4 帧开启动画；
##   3) 只能打开一次，开完不再响应交互；
##   4) 开完动画后随机掉落 3~5 个奖励物品（金币概率最高，其次经验、血瓶），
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
var _player_in_range := false
var _hint: Label


func _ready() -> void:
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
	if _is_opened or not _player_in_range:
		return
	if event.is_action_pressed("interact"):
		open()


## 打开宝箱（只会生效一次）
func open() -> void:
	if _is_opened:
		return
	_is_opened = true
	_hint.visible = false
	_play_open_animation()


func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("players"):
		return
	_player_in_range = true
	if not _is_opened:
		_hint.visible = true


func _on_body_exited(body: Node2D) -> void:
	if not body.is_in_group("players"):
		return
	_player_in_range = false
	_hint.visible = false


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
## 复用 combat 板块的拾取物场景 pickup.tscn（金币/经验/血瓶的贴图、缩放、
## E 键拾取交互、30s 寿命都由 pickup.gd 处理，这里只负责掷随机和摆放位置）。
## 掉落数量：每次开箱随机 3~5 个物品；
## 概率权重：金币 > 经验 > 血瓶（金币约 57%，经验约 29%，血瓶约 14%）。
const PICKUP_SCENE := preload("res://scenes/combat/pickup.tscn")
const DROP_COUNT_MIN := 3
const DROP_COUNT_MAX := 5
## 弹出效果参数：物品从箱口沿抛物线弹出
## 落点水平距离范围（px），最远弹出半径不超过 32px。
## 最小距离取 12px 的原因：掉 5 个物品、每段间隔最大 5px 时，
## 4 段间隔合计 20px，12 + 20 = 32，恰好能保证最远落点不越界。
const POP_DISTANCE_MIN := 12.0
const POP_DISTANCE_MAX := 32.0
## 弹起最高点相对落点的高度（px）
const POP_HEIGHT := 34.0
## 弹出全程耗时（秒）
const POP_TIME := 0.45
## 弹出后最终落点整体下移量（px）：物品落地位置在贴地位置的基础上再往下压 16px
const POP_LAND_DROP := 16.0
## 地形碰撞层位掩码：Walls/Floors 所在的 layer 1+2（与玩家 collision_mask=3 一致）
const TERRAIN_MASK := 3
## 弹出被墙/地板挡住时，落点沿弹出方向回缩的间距（px），避免物品贴进碰撞体内部
const POP_WALL_MARGIN := 6.0
## 各物品掉落权重（金币最高）
const DROP_WEIGHTS: Dictionary = {
	"coin": 6.0,
	"xp_shard": 3.0,
	"health_potion": 1.5,
}
## 各物品每次掉落的数量范围 [min, max]
const AMOUNT_BY_ITEM: Dictionary = {
	"coin": [1, 3],
	"xp_shard": [1, 2],
	"health_potion": [1, 1],
}
## 各物品掉落后的统一高度：全部与金币同高（金币上抬量 2.0 = 半高 10 - 草地边缘 8px）。
## 注意：不再按各物品贴图半高分别上抬，金币/经验/血瓶最终落点 y 完全一致，
## 三种物品在地面上排成同一水平线（再叠加 POP_LAND_DROP 整体下移）。
const ITEM_LIFT: Dictionary = {
	"coin": 2.0,
	"xp_shard": 2.0,
	"health_potion": 2.0,
}


## 奖励生成接口：开启动画结束后随机掉落 3~5 个物品
func _give_reward() -> void:
	var count := randi_range(DROP_COUNT_MIN, DROP_COUNT_MAX)
	# 先为本次开箱生成 count 个互不相同（带最小间隔）的弹出距离，再逐个发放，
	# 避免两个物品弹出半径相等而完全重叠
	var distances := _roll_pop_distances(count)
	for i in count:
		var item_id := _roll_item_id()
		var amount_range: Array = AMOUNT_BY_ITEM.get(item_id, [1, 1])
		var amount: int = randi_range(amount_range[0], maxi(amount_range[0], amount_range[1]))
		_spawn_pickup(item_id, amount, distances[i])


## 相邻两个物品弹出距离的间隔范围（px）：每种物品的间距差随机取 3~5px，
## 保证互不相等又彼此贴近（间距最小 3px，物品贴图约 16~20px 宽，落点不会完全重叠）。
const POP_DISTANCE_GAP_MIN := 3.0
const POP_DISTANCE_GAP_MAX := 5.0


## 生成 count 个互不相同的弹出距离，相邻两个的间距差随机为 3~5px：
##   1) 每段间隔单独随机取 GAP_MIN~GAP_MAX；掉 5 个物品时 4 段间隔合计
##      最多 20px，12px 起点 + 20px 间隔 = 32px，恰好不超出最远弹出半径；
##   2) 扣掉间隔占用的空间后，剩余自由空间按随机权重摊到各段间隔里，
##      让整体分布也保持随机（不会每次都是等差数列）；
##   3) 最后打乱顺序，让距离与物品的配对也随机。
func _roll_pop_distances(count: int) -> Array[float]:
	var span := POP_DISTANCE_MAX - POP_DISTANCE_MIN
	# 每段间隔随机取 3~5px
	var gaps: Array[float] = []
	var gap_total := 0.0
	for i in count - 1:
		var g := randf_range(POP_DISTANCE_GAP_MIN, POP_DISTANCE_GAP_MAX)
		gaps.append(g)
		gap_total += g
	var free := maxf(span - gap_total, 0.0)
	# 随机权重用于分配自由空间
	var weights: Array[float] = []
	var total := 0.0
	for i in count:
		var w := randf()
		weights.append(w)
		total += w
	if total <= 0.0:
		total = 1.0
		for i in count:
			weights[i] = 1.0 / count
	var out: Array[float] = []
	var d := POP_DISTANCE_MIN
	for i in count:
		d += weights[i] / total * free
		out.append(d)
		if i < count - 1:
			d += gaps[i]
	out.shuffle()
	return out


## 按权重掷一次物品：金币 > 经验 > 血瓶
func _roll_item_id() -> String:
	var total := 0.0
	for w in DROP_WEIGHTS.values():
		total += w
	var roll := randf() * total
	for item_id in DROP_WEIGHTS:
		roll -= DROP_WEIGHTS[item_id]
		if roll <= 0.0:
			return item_id
	return DROP_WEIGHTS.keys()[0]


## 生成一个拾取物并让它从箱口"弹出"：
## 从宝箱口沿抛物线飞出，左右随机方向，弹出距离由 _roll_pop_distances 预分配
## （互不相同），落点先经射线检测约束，保证不穿过 Walls/Floors 的碰撞体，
## 落地后按 ITEM_LIFT 贴地，再整体下移 POP_LAND_DROP。抛物线用两段 Tween 拟合：
## 前半程 x 匀减速前冲 + y 上升（EaseOut），后半程 x 继续冲 + y 下落（EaseIn）。
func _spawn_pickup(item_id: String, amount: int, pop_distance: float) -> void:
	var p: Area2D = PICKUP_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(p)
	p.setup(item_id, amount)
	var lift := float(ITEM_LIFT.get(item_id, 2.0))
	# 落点：箱口前方左右随机、按预分配距离摆放（y 上抬贴地后再下移 16px）
	var dir := 1.0 if randf() < 0.5 else -1.0
	var land := global_position + Vector2(dir * pop_distance, -lift + POP_LAND_DROP)
	# 约束落点：弹出路径被地形（Walls/Floors，layer 1+2）挡住时截断并回缩
	land = _clamp_land_to_terrain(global_position, land)
	p.global_position = global_position
	# 抛物线：x 全程移动，y 先升到最高点再落回地面
	var t := p.create_tween()
	t.set_parallel(true)
	t.tween_property(p, "global_position:x", land.x, POP_TIME) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	t.tween_property(p, "global_position:y", land.y - POP_HEIGHT, POP_TIME * 0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.chain().tween_property(p, "global_position:y", land.y, POP_TIME * 0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## 落点地形约束：从起点向落点做射线检测（只检测 Walls/Floors 所在的 layer 1+2，
## 不检测 Area2D）：
##   - 无命中：物品没被地形挡住，直接返回原落点；
##   - 有命中：落点截断到命中点，再沿弹出方向回缩 POP_WALL_MARGIN，
##     让物品停在墙/地板外侧而不是穿进碰撞体内部。
func _clamp_land_to_terrain(from: Vector2, land: Vector2) -> Vector2:
	var query := PhysicsRayQueryParameters2D.create(from, land)
	query.collision_mask = TERRAIN_MASK
	query.collide_with_areas = false
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return land
	var hit_pos: Vector2 = hit["position"]
	var back := (land - from).normalized() * POP_WALL_MARGIN
	return hit_pos - back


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
