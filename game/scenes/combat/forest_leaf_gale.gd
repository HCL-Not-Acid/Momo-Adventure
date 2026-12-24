extends Area2D
## 幽林古树灵·落叶旋风：周身环形气浪把近身玩家向外推开。
## 纯位移，不扣血、不定身（enemy-rules.md §4.2）：直接改玩家 global_position，
## 不写 velocity，也不调用 receive_enemy_hit；每个目标只推一次。
## 视觉换成 crater-impact 17 帧动画（棕色弹坑+尘土碎块），宽度按 radius 缩放，
## 与原落叶气浪一样宽，纵向压扁贴地；动画在 lifetime 内播完。

const FRAMES := preload("res://scenes/combat/crater_impact_frames.tres")
const ANIM := &"crater"
const CRATER_VISIBLE_W := 86.0           # 弹坑帧最大可见宽度（约 x=5..91），用于按 radius 缩放宽度
const CRATER_GROUND_FROM_CENTER := 8.0   # 坑心(y≈40)相对纹理中心(y=32)的偏移：坑心贴地、下缘沉入地面
const FLATTEN := 0.6                     # 纵向压扁系数（贴地）
const CRATER_ENLARGE := 1.25             # 视觉再放大系数（判定半径不变）

var radius: float = 130.0
var push_distance: float = 60.0
var lifetime: float = 0.45
var _pushed: Array = []
var _t := 0.0

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D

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
	# 视觉：弹坑坑心贴地（节点原点=地面），下缘沉入地面，宽度按推退半径缩放，纵向压扁
	anim.sprite_frames = FRAMES
	anim.offset = Vector2(0.0, -CRATER_GROUND_FROM_CENTER)
	var sx := 2.0 * radius / CRATER_VISIBLE_W * CRATER_ENLARGE
	anim.scale = Vector2(sx, sx * FLATTEN)
	var frames_dur := float(FRAMES.get_frame_count(ANIM)) / FRAMES.get_animation_speed(ANIM)
	anim.speed_scale = frames_dur / maxf(lifetime, 0.01)
	anim.play(ANIM)
	_push_overlaps()

func _physics_process(delta: float) -> void:
	_t += delta
	_push_overlaps()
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
		var probe := _push_probe(body)
		var space := get_world_2d().direct_space_state
		var q := PhysicsShapeQueryParameters2D.new()
		var rect := RectangleShape2D.new()
		# 探测框按目标自身碰撞盒推算：底边离脚底留 10px、宽度收窄 2px，只挡真正的墙体。
		# 玩家1原点在身体中心、火狐（玩家2）原点在脚底，不能统一用“上移 6px”的固定偏移，
		# 否则火狐在平地上也会被地面挡住而推不开。
		rect.size = probe[1]
		q.shape = rect
		q.transform = Transform2D(0.0, target + probe[0])
		q.collision_mask = 2
		q.collide_with_areas = false
		q.exclude = [body.get_rid()]
		if space.intersect_shape(q, 1).is_empty():
			body.global_position = target
		print("[落叶旋风] 推开玩家 %.0fpx（无伤害、无定身）" % push_distance)

## 返回 [探测框相对目标原点的中心偏移, 探测框尺寸]：取目标本体的矩形碰撞盒（排除攻击 Area），
## 底边离脚底留 10px 余量、顶部略高于头顶，避免把脚下地面误判成墙。
func _push_probe(body: Node2D) -> Array:
	for c in body.find_children("*", "CollisionShape2D", true, false):
		var bcs := c as CollisionShape2D
		if bcs == null or bcs.disabled or not bcs.shape is RectangleShape2D:
			continue
		if bcs.get_parent() is Area2D:
			continue
		var bs := (bcs.shape as RectangleShape2D).size
		if bs.x <= 0.0 or bs.y <= 0.0:
			continue
		var bottom_rel := bcs.position.y + bs.y * 0.5
		var top_rel := bcs.position.y - bs.y * 0.5
		var probe_bottom := bottom_rel - 10.0
		var probe_top := minf(top_rel - 2.0, probe_bottom - 6.0)
		var probe_size := Vector2(maxf(bs.x - 2.0, 8.0), probe_bottom - probe_top)
		return [Vector2(bcs.position.x, (probe_bottom + probe_top) * 0.5), probe_size]
	return [Vector2(0.0, -6.0), Vector2(18.0, 32.0)]
