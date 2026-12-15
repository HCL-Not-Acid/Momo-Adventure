extends Area2D
## 幽林古树灵·枝横扫：朝身前横挥一根带蓝菇的粗枝。
## 蓝菇枝条无专用美术素材 → 用项目现成的剑光贴图 sword_slash_effect.png 代替，
## 判定沿用 boss_sweep_slash 的「身前一片矩形、碰到一次即关」范式。
## 只判面朝一侧，背后永远没有判定；朝左用 flip_h + 负偏移（不用负缩放）。

const SLASH_TEX := preload("res://assets/sprites/player/sword_slash_effect.png")

var damage: int = 10
var lifetime: float = 0.20
var slash_time: float = 0.20
# 刺猬时间反伤来源：Boss 根节点
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _facing_right := true
var _sprite: Sprite2D = null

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
	shape.size = Vector2(120, 84)   # 身前一片：宽 120、高 84（横扫判定帧 2~3）
	cs.shape = shape
	# 中心 = 前缘 115 - 120/2 = 55，覆盖贴脸 48px 的玩家
	cs.position = Vector2(55.0 if _facing_right else -55.0, -14.0)
	add_child(cs)

	# 剑光代替枝条：蓝紫调（贴合主题"带蓝菇的粗枝"），身前横向挥出
	_sprite = Sprite2D.new()
	_sprite.name = "BranchSlashVisual"
	_sprite.texture = SLASH_TEX
	_sprite.centered = true
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.flip_h = not _facing_right
	_sprite.position = Vector2(62.0 if _facing_right else -62.0, -16.0)
	_sprite.scale = Vector2(0.115, 0.115)
	_sprite.modulate = Color(0.62, 0.70, 1.0)   # 蓝紫，避免白光破坏森林配色
	add_child(_sprite)

	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

func _physics_process(delta: float) -> void:
	_t += delta
	if _sprite != null:
		var k := clampf(_t / slash_time, 0.0, 1.0)
		# 前段张开、后段淡出
		_sprite.modulate.a = 1.0 - k
		_sprite.scale = Vector2(0.09 + 0.05 * k, 0.09 + 0.05 * k)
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
