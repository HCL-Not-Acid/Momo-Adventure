extends Area2D
## 幽林古树灵·枝横扫：朝身前横挥一根带蓝菇的粗枝。
## 视觉换成 scythe-reap 16 帧镰刀 crescent 挥砍动画（紫白剑光）；
## 判定沿用 boss_sweep_slash 的「身前一片矩形、碰到一次即关」范式，范围比旧剑光更大。
## 只判面朝一侧，背后永远没有判定；朝左用 flip_h + 负偏移（不用负缩放）。

const FRAMES := preload("res://scenes/combat/scythe_reap_frames.tres")
const ANIM := &"reap"
const VISUAL_SCALE := 2.2             # 帧源 96×92，放大到与身前判定带相当的剑光尺寸

var damage: int = 10
var lifetime: float = 0.20
var slash_time: float = 0.20
# 刺猬时间反伤来源：Boss 根节点
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _facing_right := true

@onready var anim: AnimatedSprite2D = $BranchSlashVisual

func setup(at: Vector2, p_damage: int, facing_right: bool,
		p_lifetime: float = 0.20) -> void:
	global_position = at
	damage = p_damage
	lifetime = p_lifetime
	slash_time = p_lifetime
	_facing_right = facing_right

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家
	monitoring = true
	z_index = 6
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(150, 100)   # 身前一片：宽 150、高 100（比旧 120×84 扩大）
	cs.shape = shape
	# 中心 = 前缘 143 - 150/2 = 68，覆盖贴脸 48px 的玩家并向前多伸一段
	cs.position = Vector2(68.0 if _facing_right else -68.0, -14.0)
	add_child(cs)

	# 镰刀剑光：朝右直接播，朝左 flip_h；身前横向挥出
	anim.sprite_frames = FRAMES
	anim.flip_h = not _facing_right
	anim.scale = Vector2(VISUAL_SCALE, VISUAL_SCALE)
	anim.position = Vector2(62.0 if _facing_right else -62.0, -24.0)
	# 帧表 16 帧 / 14.29fps（≈1.12s），压缩到 slash_time 内播完
	var frames_dur := float(FRAMES.get_frame_count(ANIM)) / FRAMES.get_animation_speed(ANIM)
	anim.speed_scale = frames_dur / maxf(slash_time, 0.01)
	anim.play(ANIM)

	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

func _physics_process(delta: float) -> void:
	_t += delta
	if anim != null:
		var k := clampf(_t / slash_time, 0.0, 1.0)
		# 后段轻微淡出（动画本身末帧已空，这里让收招更干净）
		anim.modulate.a = 1.0 - 0.35 * k * k
	if _t >= lifetime:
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
