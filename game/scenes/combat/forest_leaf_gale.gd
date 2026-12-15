extends Area2D
## 幽林古树灵·落叶旋风：下蹲后双臂外张，周身落叶旋成环形气浪，把近身玩家向外推开。
## 纯位移，不扣血、不定身（enemy-rules.md §4.2）：直接改玩家 global_position，
## 不写 velocity（玩家每帧读输入会覆盖），也不调用 receive_enemy_hit。
## 每个目标只推一次；蓝紫/褐绿落叶由 _draw 程序生成。

var radius: float = 130.0
var push_distance: float = 60.0
var lifetime: float = 0.45
var _pushed: Array = []
var _t := 0.0

func setup(at: Vector2, p_radius: float, p_push: float, p_lifetime: float) -> void:
	global_position = at
	radius = p_radius
	push_distance = p_push
	lifetime = p_lifetime

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1
	monitoring = true
	z_index = 6
	var cs := CollisionShape2D.new()
	var shape := CircleShape2D.new()
	shape.radius = radius
	cs.shape = shape
	add_child(cs)
	_push_overlaps()

func _physics_process(delta: float) -> void:
	_t += delta
	_push_overlaps()
	queue_redraw()
	if _t >= lifetime:
		queue_free()

func _push_overlaps() -> void:
	for body in get_overlapping_bodies():
		if not body.is_in_group("players") or body in _pushed:
			continue
		_pushed.append(body)
		var dir := signf(body.global_position.x - global_position.x)
		if is_zero_approx(dir):
			dir = 1.0
		var target := body.global_position
		target.x += dir * push_distance
		# 地形阻挡检查：射线确认落点不在墙里；不处理则保持原位
		var space := get_world_2d().direct_space_state
		var q := PhysicsShapeQueryParameters2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(18, 40)
		q.shape = rect
		q.transform = Transform2D(0.0, target)
		q.collision_mask = 2
		q.collide_with_areas = false
		if space.intersect_shape(q, 1).is_empty():
			body.global_position = target
		print("[落叶旋风] 推开玩家 %.0fpx（无伤害、无定身）" % push_distance)

## 环形落叶气浪：褐绿叶片 + 蓝紫叶片双环向外旋，中心留空（玩家被推出去）
func _draw() -> void:
	var k := clampf(_t / lifetime, 0.0, 1.0)
	var fade := 1.0 - pow(k, 2.0)
	var r := radius * (0.35 + 0.75 * k)
	var leaf := Color(0.45, 0.58, 0.26, 0.75 * fade)
	var purple := Color(0.48, 0.34, 0.82, 0.70 * fade)
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, leaf, 6.0, true)
	draw_arc(Vector2.ZERO, r * 0.78, 0.0, TAU, 48, purple, 4.0, true)
	for i in 20:
		var ang := TAU * i / 20.0 + k * 3.0
		var p := Vector2(cos(ang), sin(ang)) * r
		var tangent := Vector2(-sin(ang), cos(ang)) * 9.0
		draw_line(p - tangent, p + tangent, leaf if i % 2 == 0 else purple, 3.0, true)
