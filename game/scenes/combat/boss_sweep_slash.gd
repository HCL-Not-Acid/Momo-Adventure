extends Area2D
## Boss 横扫：挥拳瞬间身前扇形范围的近战判定（一次性，碰到的玩家各吃一刀）
## 视觉上由 Boss 的 sweep 动画帧自带火焰弧光，这里只做隐形判定。

var damage: int = 20
var lifetime: float = 0.18
# 刺猬时间反伤来源：Boss 根节点，横扫生成时写入；Boss 已销毁时命中传 null
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _facing_right := true

func setup(at: Vector2, p_damage: int, facing_right: bool) -> void:
	global_position = at
	damage = p_damage
	# 记下朝向，_ready 里按朝向直接摆放判定盒。
	# 之前用 scale.x=-1 翻转：Godot 物理对负缩放碰撞体支持不可靠，
	# 朝左时判定盒实际仍停在右侧 → 扫到背后。改成正/负偏移，物理必然正确。
	_facing_right = facing_right

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家
	monitoring = true
	z_index = 4
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(110, 80)    # 挥拳弧光判定：110×80（原 90×70）
	cs.shape = shape
	# 判定盒只放在面朝的一侧：宽 110、前缘伸到 105px（中心 = 105 - 110/2 = 50），
	# 覆盖停步距离 96 处玩家身体；背后永远没有判定
	cs.position = Vector2(50.0 if _facing_right else -50.0, -16)
	add_child(cs)
	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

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
