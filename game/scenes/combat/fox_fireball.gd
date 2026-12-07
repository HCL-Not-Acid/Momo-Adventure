class_name FoxFireball
extends Area2D
## 火狐的蓝色火球：直线匀速飞行，命中玩家扣一次血后消失；
## 撞到地形/飞到寿命(2s)也消失。贴图取 fox_spirit_sheet_transparent.png
## 攻击第 4 帧右侧的蓝色火焰（AtlasTexture region，不另切图片文件）。
## 碰撞约定（同孢子弹）：collision_mask=3（地形 layer 2 + 玩家 layer 1），
## 命中任意 body 后立刻消失；伤害结算只认 "players" 组。

const SHEET := preload("res://assets/sprites/enemies/fox_spirit_sheet_transparent.png")
const FLAME_REGION := Rect2(1014, 514, 135, 81)  # 新图集攻击第 4 帧最右侧主火焰团（单团，不含拖尾小簇）
const FLAME_SCALE := 0.30                        # 135×81 → 约 40×24px，与 0.30 的狐狸显示比例一致

var damage: int = 10
var speed: float = 220.0
var life: float = 2.0
var dir: Vector2 = Vector2.RIGHT
# 刺猬时间反伤来源：发射者（火狐根节点），发射时写入；命中时传给玩家，
# 来源已销毁时玩家侧按 null 处理（免伤但不反伤）
var damage_source: Node2D

@onready var sprite: Sprite2D = $Sprite

## 火狐在出手帧调用：给定伤害/速度/寿命/水平方向。
## 注意：setup 在 add_child 之后调用，贴图朝向必须在这里按实际方向翻转——
## 素材火焰尖端（彗星尾）在左侧、亮头在右，朝左飞行时水平翻转，
## 让尖端始终拖在火狐嘴部一侧、亮头朝飞行方向（指向玩家）
func setup(dmg: int, spd: float, life_s: float, direction: Vector2) -> void:
	damage = dmg
	speed = spd
	life = life_s
	dir = Vector2(signf(direction.x), 0.0)   # 水平方向发射
	if is_zero_approx(dir.x):
		dir = Vector2.RIGHT
	if sprite != null:
		sprite.flip_h = dir.x < 0.0

func _ready() -> void:
	add_to_group("enemy_bullets")
	var tex := AtlasTexture.new()
	tex.atlas = SHEET
	tex.region = FLAME_REGION
	sprite.texture = tex
	sprite.scale = Vector2(FLAME_SCALE, FLAME_SCALE)
	# 寿命结束消失
	var t := get_tree().create_timer(life)
	t.timeout.connect(queue_free)

func _physics_process(delta: float) -> void:
	position += dir * speed * delta

func _on_body_entered(body: Node) -> void:
	# 命中玩家：优先 receive_enemy_hit（刺猬时间免伤+反伤），未接入时退回 take_damage；
	# 玩家脚本负责无敌帧与反伤结算，这里只通知伤害与来源。撞地形也消失
	if body.is_in_group("players"):
		var source := damage_source if is_instance_valid(damage_source) else null
		if body.has_method("receive_enemy_hit"):
			body.call("receive_enemy_hit", damage, source)
		elif body.has_method("take_damage"):
			body.call("take_damage", damage)
	queue_free()
