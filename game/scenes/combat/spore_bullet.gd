class_name SporeBullet
extends Area2D
## 孢子弹：孢子菇的远程攻击。直线飞行，命中玩家后调用玩家 take_damage。
## 数值来自 enemy-rules.md §5.4：速度120，寿命2s，伤害10。
## 攻击判定只在飞行期间生效（命中一次即消失）。

const TEX := preload("res://assets/sprites/items/spore_bullet.png")

@onready var sprite: Sprite2D = $Sprite

var damage: int = 10
var speed: float = 120.0
var life: float = 2.0
var dir: Vector2 = Vector2.RIGHT
# 刺猬时间反伤来源：发射者（孢子菇根节点），发射时写入；命中时传给玩家，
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
	# 按方向翻转（左向时水平翻转）
	sprite.flip_h = dir.x < 0.0
	# 寿命结束消失
	var t := get_tree().create_timer(life)
	t.timeout.connect(queue_free)

func _physics_process(delta: float) -> void:
	position += dir * speed * delta

func _on_body_entered(body: Node) -> void:
	# 命中玩家：优先走 receive_enemy_hit（刺猬时间免伤+反伤），未接入时退回 take_damage；
	# 玩家脚本负责无敌帧与反伤结算，这里只通知伤害与来源
	if body.is_in_group("players"):
		var source := damage_source if is_instance_valid(damage_source) else null
		if body.has_method("receive_enemy_hit"):
			body.call("receive_enemy_hit", damage, source)
		elif body.has_method("take_damage"):
			body.call("take_damage", damage)
	queue_free()
