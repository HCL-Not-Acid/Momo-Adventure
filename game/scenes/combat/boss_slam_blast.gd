extends Area2D
## Boss 砸地：落锤那一瞬，以 Boss 自身为中心向四周炸开的全向爆炸（一次性范围伤害）
## 注：按需求**不画任何预警圈/冲击环**，前摇靠 Boss 自己的举锤动作读招；这里只负责迸溅演出 + 判定。
## 爆炸贴图直接取 Boss 图集攻击连招最后一帧（火焰碎石迸溅），不切新图。

const SHEET := preload("res://assets/sprites/enemies/boss_stone_golem_lava_spritesheet.png")
const BLAST_REGION := Rect2(1182, 281, 310, 175)   # 攻击连招第 5 帧：砸地迸溅
const BLAST_SCALE := 0.47                          # 与 Boss 本体一致

var damage: int = 40
var blast_time: float = 0.22       # 迸溅演出时长（与判定窗口一致）
var radius: float = 100.0
# 刺猬时间反伤来源：Boss 根节点，砸地生成时写入；Boss 已销毁时命中传 null
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _cs: CollisionShape2D = null   # 运行时创建的判定圈（setup 时要改半径）

@onready var sprite: Sprite2D = $Sprite

func setup(at: Vector2, p_damage: int, p_radius: float, p_blast_time: float,
		facing_right := true) -> void:
	global_position = at
	damage = p_damage
	radius = p_radius
	blast_time = p_blast_time
	# 判定圈半径必须跟着传进来的半径一起变（原来按名字找节点会找不到）
	if _cs == null:
		_cs = _find_circle_shape()
	if _cs != null and _cs.shape is CircleShape2D:
		(_cs.shape as CircleShape2D).radius = radius
	if sprite != null:
		sprite.flip_h = not facing_right
		sprite.visible = true

func _find_circle_shape() -> CollisionShape2D:
	for child in get_children():
		if child is CollisionShape2D and (child as CollisionShape2D).shape is CircleShape2D:
			return child as CollisionShape2D
	return null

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
	var tex := AtlasTexture.new()
	tex.atlas = SHEET
	tex.region = BLAST_REGION
	sprite.texture = tex
	sprite.scale = Vector2(BLAST_SCALE, BLAST_SCALE)
	# 底边贴地：迸溅帧底边 = 地面线，整体压在地面上，不悬空
	sprite.position = Vector2(0, -BLAST_REGION.size.y * BLAST_SCALE * 0.5 + 2.0)
	sprite.visible = true
	# 进入判定窗口：先结算一次范围内所有玩家，后续进入者由信号补
	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

func _physics_process(delta: float) -> void:
	_t += delta
	if _t >= blast_time:
		queue_free()

func _try_hit(body: Node2D) -> void:
	if body in _hit:
		return
	if not body.is_in_group("players"):
		return
	# 一次命中一个标记（_hit）；无敌帧/刺猬时间免伤+反伤由玩家侧管
	_hit.append(body)
	var source := damage_source if is_instance_valid(damage_source) else null
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", damage, source)
	elif body.has_method("take_damage"):
		body.call("take_damage", damage)
# 演出只由爆炸贴图承担：画冲击环/余波/灼烧残影的 _draw() 已按需求移除，场上不再出现黄色大圈。
