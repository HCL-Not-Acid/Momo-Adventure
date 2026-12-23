extends Area2D
## 灯笼菇·灯焰横扫的剑光：暖色灯焰弧形剑光，出手帧生成，一次性命中判定。
## 弧光由脚本直接绘制（橙红外焰 + 金黄内焰 + 白热刃口），不复用已取消的血刃斩击素材。
## 朝左用绘制镜像 + 判定盒负偏移（不用负缩放），物理判定和视觉都只在面朝一侧。

# 尺寸贴合灯笼菇手杖：剑光在手杖前端一小段展开，不再远远甩在身前
const HIT_SIZE := Vector2(52.0, 44.0)
# 剑光原点放在手杖前端高度（敌人节点 y+8），命中盒/弧光都以原点为中心
const HIT_Y := 0.0

var damage: int = 12
var lifetime: float = 0.22
var damage_source: Node2D

var _t := 0.0
var _dir := 1.0
var _hit := false

@onready var hit_box: CollisionShape2D = $HitBox

func setup(at: Vector2, p_damage: int, p_facing_right: bool, source: Node2D = null) -> void:
	global_position = at
	damage = p_damage
	damage_source = source
	_dir = 1.0 if p_facing_right else -1.0
	_apply_hitbox()
	queue_redraw()
	# 玩家可能已经贴身在判定带里，生成瞬间补一次重叠检测
	for body in get_overlapping_bodies():
		_try_hit(body)

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家
	monitoring = true
	monitorable = false
	z_index = 6
	_apply_hitbox()
	body_entered.connect(_try_hit)

func _apply_hitbox() -> void:
	if hit_box == null:
		return
	var shape := RectangleShape2D.new()
	shape.size = HIT_SIZE
	hit_box.shape = shape
	# 中心 = 前缘 52 - 52/2 = 26，覆盖贴脸 44px 的玩家，但不越过手杖太多
	hit_box.position = Vector2(_dir * HIT_SIZE.x * 0.5, HIT_Y)

func _physics_process(delta: float) -> void:
	_t += delta
	queue_redraw()
	if _t >= lifetime:
		queue_free()

## 灯焰剑光：前段展开弧线、后段淡出；三层焰色由外到内渐亮。
func _draw() -> void:
	var k := clampf(_t / maxf(lifetime, 0.01), 0.0, 1.0)
	var grow := 1.0 - pow(1.0 - k, 3.0)
	var span := lerpf(0.50, 1.35, grow)
	var radius := lerpf(20.0, 28.0, grow)
	var center := Vector2(0.0, HIT_Y)
	var start := -span * 0.62
	var end := span * 0.38
	var alpha := 1.0 if k < 0.55 else 1.0 - (k - 0.55) / 0.45

	# 只镜像绘制，不影响物理判定
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(_dir, 1.0))
	draw_arc(center, radius + 6.0, start, end, 24, Color(1.0, 0.26, 0.03, 0.30 * alpha), 12.0, true)
	draw_arc(center, radius + 2.0, start, end, 24, Color(1.0, 0.58, 0.06, 0.62 * alpha), 8.0, true)
	draw_arc(center, radius - 2.0, start, end, 24, Color(1.0, 0.93, 0.52, 0.95 * alpha), 4.0, true)

	# 沿弧线分布的火舌：不等长、交错外窜，让剑光像灯焰而不是纯色圆环
	var tongue_count := 4
	for i in tongue_count:
		var a := lerpf(start + 0.12, end - 0.12, float(i) / float(tongue_count - 1))
		var outward := Vector2(cos(a), sin(a))
		var tangent := Vector2(-sin(a), cos(a))
		var base := center + outward * radius
		var flick := (8.0 + 4.0 * sin(_t * 34.0 + float(i) * 2.1)) * grow
		var side := 1.0 if i % 2 == 0 else -1.0
		var tip := base + outward * flick + tangent * (3.0 * side)
		var p0 := base - tangent * 5.0
		var p1 := base + tangent * 5.0
		draw_colored_polygon(PackedVector2Array([p0, tip, p1]),
			Color(1.0, 0.82 - 0.05 * float(i), 0.24, 0.88 * alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _try_hit(body: Node2D) -> void:
	if _hit or body == null or not body.is_in_group("players"):
		return
	if body.is_in_group("player_two"):
		return
	if not body.has_method("receive_enemy_hit") and not body.has_method("take_damage"):
		return
	_hit = true
	# 在 body_entered 信号中直接改 monitoring 会被 Godot 拦下，必须延后一帧
	set_deferred("monitoring", false)
	var source := damage_source if is_instance_valid(damage_source) else null
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", damage, source)
	elif body.has_method("take_damage"):
		body.call("take_damage", damage)
