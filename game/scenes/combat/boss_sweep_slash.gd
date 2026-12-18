extends Area2D
## Boss 横扫：挥拳瞬间身前扇形范围的近战判定（一次性，碰到的玩家各吃一刀）。
## 视觉由 Boss 本体 sweep 动画帧自带弧光，这里只做隐形判定。

var damage: int = 20
var lifetime: float = 0.18
# 刺猬时间反伤来源：Boss 根节点，横扫生成时写入；Boss 已销毁时命中传 null
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _facing_right := true

@onready var cs: CollisionShape2D = $HitBox

func setup(at: Vector2, p_damage: int, facing_right: bool) -> void:
	global_position = at
	damage = p_damage
	# 记下朝向。setup() 在 add_child() 之后调用（_ready 已经跑过），
	# 所以朝向必须在这里再套用一次，否则判定盒永远落在 Boss 右侧。
	# 之前用 scale.x=-1 翻转：Godot 物理对负缩放碰撞体支持不可靠，
	# 朝左时判定盒实际仍停在右侧 → 扫到背后。改成正/负偏移，物理必然正确。
	_facing_right = facing_right
	_apply_facing()
	# 判定盒搬到位后补一次重叠检测（玩家可能已经站在判定带里）
	for body in get_overlapping_bodies():
		_try_hit(body)

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家
	monitoring = true
	z_index = 4
	var shape := RectangleShape2D.new()
	shape.size = Vector2(140, 100)   # 挥拳弧光判定：140×100（原 110×80，扩大一点）
	cs.shape = shape
	_apply_facing()
	body_entered.connect(_try_hit)

## 判定盒只放在面朝的一侧：背后永远没有判定
func _apply_facing() -> void:
	# 宽 140、前缘伸到 130px（中心 = 130 - 140/2 = 60），覆盖停步距离 48 处玩家身体（原 105）
	cs.position = Vector2(60.0 if _facing_right else -60.0, -16)

func _physics_process(delta: float) -> void:
	_t += delta
	if _t >= lifetime:
		queue_free()

func _try_hit(body: Node2D) -> void:
	if body in _hit:
		return
	if not body.is_in_group("players"):
		return
	# 一次命中一个标记（_hit）；刺猬时间免伤也不重试
	_hit.append(body)
	var source := damage_source if is_instance_valid(damage_source) else null
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", damage, source)
	elif body.has_method("take_damage"):
		body.call("take_damage", damage)
