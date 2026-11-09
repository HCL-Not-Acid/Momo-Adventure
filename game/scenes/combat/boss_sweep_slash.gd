extends Area2D
## Boss 横扫：挥拳瞬间身前扇形范围的近战判定（一次性，碰到的玩家各吃一刀）
## 视觉上由 Boss 的 sweep 动画帧自带火焰弧光，这里只做隐形判定。

var damage: int = 20
var lifetime: float = 0.18

var _t := 0.0
var _hit: Array = []

func setup(at: Vector2, p_damage: int, facing_right: bool) -> void:
	global_position = at
	damage = p_damage
	scale.x = -1.0 if not facing_right else 1.0   # 判定盒跟着朝向翻

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家
	monitoring = true
	z_index = 4
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(110, 80)    # 挥拳弧光判定：收紧到贴身一小段，玩家拉开一步就躲得掉
	cs.shape = shape
	cs.position = Vector2(65, -16)   # 中心偏向前方（节点原点 = Boss 中心）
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
	if body.is_in_group("players") and body.has_method("take_damage"):
		_hit.append(body)
		body.take_damage(damage)
