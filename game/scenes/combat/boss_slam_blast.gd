extends Area2D
## Boss 砸地：落锤那一瞬，以 Boss 自身为中心向四周炸开的全向爆炸（一次性范围伤害）
## 注：按需求**不画任何预警圈/冲击环**，前摇靠 Boss 自己的举锤动作读招；这里只负责迸溅演出 + 判定。
## 爆炸贴图直接取 Boss 图集攻击连招最后一帧（火焰碎石迸溅），不切新图。
## 砸地光效：原图集砸地帧自带的紫色弧光/迸发已去掉，改用独立 2 帧素材 boss_stone_golem_lava_slash_effect.png，
## 覆盖在迸溅帧上方随爆炸一起播放（弧光 → 地面迸发）。

const SHEET := preload("res://assets/sprites/enemies/boss_stone_golem_lava_spritesheet.png")
const BLAST_REGION := Rect2(1182, 281, 310, 175)   # 攻击连招第 5 帧：砸地迸溅
const BLAST_SCALE := 0.47                          # 与 Boss 本体一致
const LAVA_FX_TEX := preload("res://assets/sprites/enemies/boss_stone_golem_lava_slash_effect.png")
## 2 帧砸地光效：两帧 region 等高（440）且内容底边贴在 region 底边，居中绘制即底边对齐地面
const LAVA_FX_REGIONS: Array[Rect2] = [
	Rect2(296, 211, 468, 440),
	Rect2(834, 223, 842, 440),
]
const LAVA_FX_SCALE := 0.30
const LAVA_FX_FPS := 11.0                          # 2 帧 ≈ 0.18s，与 blast_time 对齐

var damage: int = 40
var blast_time: float = 0.22       # 迸溅演出时长（与判定窗口一致）
var radius: float = 100.0
# 刺猬时间反伤来源：Boss 根节点，砸地生成时写入；Boss 已销毁时命中传 null
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _cs: CollisionShape2D = null   # 运行时创建的判定圈（setup 时要改半径）
var _lava_fx: AnimatedSprite2D = null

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
	if _lava_fx != null:
		_lava_fx.flip_h = not facing_right
		_lava_fx.play(&"blast")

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
	_build_lava_fx()
	# 进入判定窗口：先结算一次范围内所有玩家，后续进入者由信号补
	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

## 搭建砸地光效动画（2 帧，单次播放不循环）
func _build_lava_fx() -> void:
	_lava_fx = AnimatedSprite2D.new()
	_lava_fx.name = "LavaSlashFx"
	var frames := SpriteFrames.new()
	frames.add_animation(&"blast")
	frames.set_animation_speed(&"blast", LAVA_FX_FPS)
	frames.set_animation_loop(&"blast", false)
	for r in LAVA_FX_REGIONS:
		var tex := AtlasTexture.new()
		tex.atlas = LAVA_FX_TEX
		tex.region = r
		frames.add_frame(&"blast", tex)
	_lava_fx.sprite_frames = frames
	_lava_fx.scale = Vector2(LAVA_FX_SCALE, LAVA_FX_SCALE)
	# 底边贴地：region 底边 = 内容底边，整体压到地面线上，不悬空
	_lava_fx.position = Vector2(0, -LAVA_FX_REGIONS[0].size.y * LAVA_FX_SCALE * 0.5 + 2.0)
	add_child(_lava_fx)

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
