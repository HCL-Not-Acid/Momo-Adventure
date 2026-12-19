extends Area2D
## 幽林古树灵·巨拳震地：双拳砸地那瞬，以 Boss 脚下为中心向外炸开的一圈冲击。
## 判定范式不变（一次性范围伤害）；视觉换成 crater-impact 17 帧动画（棕色弹坑+尘土碎块），
## 宽度按 radius 缩放到与原特效一样宽，纵向压扁贴地；动画在 blast_time 内播完。

const FRAMES := preload("res://scenes/combat/crater_impact_frames.tres")
const ANIM := &"crater"
const CRATER_VISIBLE_W := 86.0           # 弹坑帧最大可见宽度（约 x=5..91），用于按 radius 缩放宽度
const CRATER_GROUND_FROM_CENTER := 8.0   # 坑心(y≈40)相对纹理中心(y=32)的偏移：坑心贴地、下缘沉入地面
const FLATTEN := 0.6                     # 纵向压扁系数（贴地）
const CRATER_ENLARGE := 1.25             # 视觉再放大系数（判定半径不变）

var damage: int = 12
var radius: float = 120.0
var blast_time: float = 0.22
# 刺猬时间反伤来源：Boss 根节点；Boss 已销毁时命中传 null
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _cs: CollisionShape2D = null

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D

func setup(at: Vector2, p_damage: int, p_radius: float, p_blast_time: float) -> void:
	global_position = at
	damage = p_damage
	radius = p_radius
	blast_time = p_blast_time

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家（layer 1）
	monitoring = true
	z_index = 5
	_cs = CollisionShape2D.new()
	_cs.name = "BlastShape"
	var shape := CircleShape2D.new()
	shape.radius = radius
	_cs.shape = shape
	add_child(_cs)
	# 视觉：弹坑坑心贴地（节点原点=地面），下缘沉入地面，宽度按判定直径缩放，纵向压扁
	anim.sprite_frames = FRAMES
	anim.offset = Vector2(0.0, -CRATER_GROUND_FROM_CENTER)
	var sx := 2.0 * radius / CRATER_VISIBLE_W * CRATER_ENLARGE
	anim.scale = Vector2(sx, sx * FLATTEN)
	# 帧表 17 帧 / 14.29fps（≈1.19s），加速到 blast_time 内播完
	var frames_dur := float(FRAMES.get_frame_count(ANIM)) / FRAMES.get_animation_speed(ANIM)
	anim.speed_scale = frames_dur / maxf(blast_time, 0.01)
	anim.play(ANIM)
	# 先结算一次范围内玩家，后续进入者由信号补（命中一次标记）
	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

func _physics_process(delta: float) -> void:
	_t += delta
	if _t >= blast_time:
		queue_free()

func _try_hit(body: Node2D) -> void:
	if body in _hit or not body.is_in_group("players"):
		return
	_hit.append(body)
	var source := damage_source if is_instance_valid(damage_source) else null
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", damage, source)
	elif body.has_method("take_damage"):
		body.call("take_damage", damage)
