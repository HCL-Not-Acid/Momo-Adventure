class_name IceSporeGas
extends Area2D
## 冰雪孢子菇的远程攻击：从攻击帧里裁出的蓝色气体，会朝玩家方向移动并造成伤害。
## 行为与普通孢子弹一致：直线飞行、命中玩家调用 take_damage、命中任意地形即消失。

const TEX := preload("res://assets/sprites/enemies/ice_spore_gas.png")

@onready var sprite: Sprite2D = $Sprite

var damage: int = 10
var speed: float = 220.0
var life: float = 2.0
var dir: Vector2 = Vector2.RIGHT
# 刺猬时间反伤来源：发射者（冰雪孢子菇根节点），发射时写入；命中时传给玩家，
# 来源已销毁时玩家侧按 null 处理（免伤但不反伤）
var damage_source: Node2D


func setup(dmg: int, spd: float, life_s: float, direction: Vector2) -> void:
	damage = dmg
	speed = spd
	life = life_s
	dir = direction.normalized()


func _ready() -> void:
	add_to_group("enemy_bullets")
	sprite.texture = TEX
	# 左向时水平翻转，和孢子菇的弹道方向一致
	sprite.flip_h = dir.x < 0.0
	var t := get_tree().create_timer(life)
	t.timeout.connect(queue_free)


func _physics_process(delta: float) -> void:
	# 气体本身持续飞行，不是贴在原地的静态特效
	position += dir * speed * delta


func _on_body_entered(body: Node) -> void:
	# 命中玩家：优先 receive_enemy_hit（刺猬时间免伤+反伤），未接入时退回 take_damage；
	# 玩家脚本负责无敌帧与反伤结算，这里只通知伤害与来源
	if body.is_in_group("players"):
		var source := damage_source if is_instance_valid(damage_source) else null
		if body.has_method("receive_enemy_hit"):
			body.call("receive_enemy_hit", damage, source)
		elif body.has_method("take_damage"):
			body.call("take_damage", damage)
	queue_free()
