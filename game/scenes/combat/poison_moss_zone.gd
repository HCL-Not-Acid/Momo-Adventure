class_name PoisonMossZone
extends Area2D
## 毒苔圈：藤团落地展开的地面持续伤害区（苔蔓投手 forest_vine_lobber 专属）。
## 数值（需求）：
##   停留 2s；玩家站在圈内每 0.5s 扣 10 点（走玩家 take_damage，无敌帧由玩家侧管）；
##   逼走位用：只伤玩家，不伤敌人；最后 0.5s 渐隐提示即将消失。

const ZONE_SHEET := preload("res://assets/sprites/enemies/forest_vine_lobber_sheet.png")
# 毒苔贴图：forest_vine_lobber_sheet.png 第 3 行最右的"落地溅开毒苔"帧（AtlasTexture 取 region，不切图）
const ZONE_REGION := Rect2(1211, 620, 228, 115)
const ZONE_SCALE := 0.22         # 228x115 -> 约 50x25px 的地面圈（缩小版，原来 91x46 比玩家还大）

@export var duration: float = 2.0       # 停留时长
@export var tick_interval: float = 0.5  # 伤害结算间隔
@export var tick_damage: int = 10       # 每跳伤害（需求：玩家受到它的伤害 10）
@export var radius: float = 20.0        # 伤害判定半径（随毒圈缩小同步收紧）
# 刺猬时间反伤来源：由藤团(vine_ball)落地时从投手处接力传入；来源已销毁时传 null
var damage_source: Node2D

var _elapsed := 0.0
var _tick_left := 0.0
var _expired := false

@onready var sprite: Sprite2D = $Sprite
@onready var col: CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	add_to_group("enemy_zones")
	var tex := AtlasTexture.new()
	tex.atlas = ZONE_SHEET
	tex.region = ZONE_REGION
	sprite.texture = tex
	sprite.scale = Vector2(ZONE_SCALE, ZONE_SCALE)
	# 毒苔贴图底边就是地面，把节点原点对到地面：sprite 中心上抬半高
	sprite.position = Vector2(0, -ZONE_REGION.size.y * ZONE_SCALE * 0.5 + 4.0)
	var shape := CircleShape2D.new()
	shape.radius = radius
	col.shape = shape
	_tick_left = tick_interval   # 踩进圈里立刻吃第一跳，不用先等 0.5s

func _physics_process(delta: float) -> void:
	if _expired:
		return
	_elapsed += delta
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left = tick_interval
		_damage_players_in_zone()
	# 最后 0.5s 渐隐，提示圈要消失了
	if _elapsed >= duration - 0.5:
		var k := clampf((duration - _elapsed) / 0.5, 0.0, 1.0)
		sprite.modulate.a = k
	if _elapsed >= duration:
		_expired = true
		queue_free()

## 圈内所有玩家各吃一跳（同一跳内不重复结算；玩家有无敌帧/刺猬时间免伤反伤由玩家侧管）
func _damage_players_in_zone() -> void:
	for body in get_overlapping_bodies():
		if not body.is_in_group("players"):
			continue
		var source := damage_source if is_instance_valid(damage_source) else null
		if body.has_method("receive_enemy_hit"):
			body.call("receive_enemy_hit", tick_damage, source)
		elif body.has_method("take_damage"):
			body.call("take_damage", tick_damage)
