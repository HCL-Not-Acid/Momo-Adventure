extends Node2D
## 尖刺藤蔓陷阱（Trap.tscn 根节点脚本）
## 挂载位置：Trap.tscn 根节点（Node2D），检测用其子节点 Area2D
##
## ============================================================
## 玩家接口速查（提取自 game/scenes/player/player.gd）
## ============================================================
## 分组        ："players"（player.gd 第 52 行 add_to_group("players")，注意是复数）
## 信号        ：
##   health_changed(current: int, maximum: int)  —— 血量变化
##   died                                        —— 玩家死亡
##   notice_requested(message: String)           —— 提示消息
##   inventory_changed(coins, xp, potions_used)  —— 物品栏变化
## 关键属性    ：
##   health: int          —— 当前血量（_ready 时 = max_health）
##   max_health: int = 120
##   dead: bool           —— 死亡标记
## 统一受伤接口：
##   take_damage(amount: int) -> bool
##   - 返回 false：已死亡或处于无敌帧，本次伤害未生效；
##   - 返回 true ：伤害已结算；
##   - 内部已处理：受击无敌帧（hurt_invulnerability = 0.8s）、
##     冲刺无敌（dash_invulnerability = 0.18s）、受击动画、
##     血量归零时置 dead 并发出 died 信号（死亡无需外部调用）；
## 其他可用方法：
##   is_invulnerable() -> bool  —— 是否处于无敌帧
##   heal(amount: int) -> int   —— 治疗（陷阱用不到）
## ============================================================

## 单次伤害数值
@export var damage: int = 20
## 受伤冷却时长（秒）：冷却期内再次进入不生效，防止贴脸瞬间连续扣血。
## 玩家 take_damage 自带 0.8s 受击无敌帧，本冷却只作为额外保险，
## 不重复实现无敌逻辑。
@export var damage_cooldown: float = 0.8

## 玩家分组名（提取自 player.gd 第 52 行，注意是复数）
const PLAYER_GROUP := &"players"
## 统一受伤接口名（提取自 player.gd 第 239 行）
const PLAYER_HURT_METHOD := &"take_damage"

## 受伤生效时抛出，外部可绑定受伤特效、音效（参数：玩家节点、本次伤害）
signal hurt(player: Node2D, amount: int)

## 当前剩余冷却时间
var _cooldown_left: float = 0.0

@onready var _area: Area2D = $Area2D


func _ready() -> void:
	# 运行时把检测掩码对准玩家所在碰撞层：
	# Trap.tscn 里 Area2D 的 collision_mask 是 2，而玩家在 layer1，
	# 不对准的话 body_entered 永远不会触发（与 BossEnter 相同的坑）
	var p := _find_player_node()
	if p != null:
		_area.collision_mask = p.collision_layer
	else:
		_area.collision_mask = 1
	_area.body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	# 冷却倒计时
	if _cooldown_left > 0.0:
		_cooldown_left -= delta


func _on_body_entered(body: Node2D) -> void:
	# 只识别 "players" 分组的 CharacterBody2D（玩家本体）
	if not (body is CharacterBody2D):
		return
	if not body.is_in_group(PLAYER_GROUP):
		return
	_try_hurt(body)


## 尝试对玩家造成伤害（带冷却保护）
func _try_hurt(player: Node2D) -> void:
	# 冷却期内忽略，防止贴脸瞬间连续扣血
	if _cooldown_left > 0.0:
		return
	# 进入冷却
	_cooldown_left = damage_cooldown

	# 玩家处于无敌帧（受击/冲刺）时本次不结算，也不占用伤害：
	# 不提前进入冷却，等无敌帧过后再触发才有意义
	if player.has_method(&"is_invulnerable") and player.call(&"is_invulnerable"):
		_cooldown_left = 0.0
		return

	# 通知外部（受伤特效、音效在此绑定）
	hurt.emit(player, damage)

	# 调用玩家统一受伤接口（提取自 player.gd 第 239 行）。
	# 死亡由 take_damage 内部处理（health<=0 时置 dead 并发 died 信号），
	# 本脚本无需再调用死亡函数。
	player.call(PLAYER_HURT_METHOD, damage)


## 按 "players" 分组查找玩家；分组未配置时退回查找场景中的 CharacterBody2D
func _find_player_node() -> CollisionObject2D:
	var p := get_tree().get_first_node_in_group(PLAYER_GROUP) as CollisionObject2D
	if p != null:
		return p
	var scene := get_tree().current_scene
	if scene == null:
		return null
	return scene.find_children("*", "CharacterBody2D", true, false).front() as CollisionObject2D
