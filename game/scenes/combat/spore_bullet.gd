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
	# 命中玩家（玩家脚本负责无敌帧，这里只通知伤害）
	if body.is_in_group("players") and body.has_method("take_damage"):
		body.take_damage(damage, global_position, "spore_bullet")
	queue_free()
