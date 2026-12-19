class_name SpriteBullet
extends Area2D
## 林精专属弹丸：幽林古树灵召唤的林精吐出的等离子弹。
## 视觉换成 plasma-bolt-flight 的 8 帧循环动画（蓝色弹头朝右、拖尾朝左）。
## 玩法数值（伤害/速度/寿命）与命中逻辑和孢子菇的 spore_bullet 完全一致，由林精 setup() 传入；
## 因 spore_bullet 为孢子菇与林精共用，单独做这一份，避免改到孢子菇的外观。

const BULLET_SCALE := 0.55   # 帧源 72×28 → 显示约 40×15px（原孢子弹 24×24，观感接近但更扁长）

@onready var sprite: AnimatedSprite2D = $Sprite

var damage: int = 10
var speed: float = 180.0
var life: float = 2.0
var dir: Vector2 = Vector2.RIGHT
# 刺猬时间反伤来源：发射者（林精根节点），发射时写入；命中时传给玩家
var damage_source: Node2D

func setup(dmg: int, spd: float, life_s: float, direction: Vector2) -> void:
	damage = dmg
	speed = spd
	life = life_s
	dir = direction.normalized()
	# setup() 在 add_child() 之后调用（_ready 已跑过），朝向在这里再套用一次
	_apply_dir()

func _ready() -> void:
	add_to_group("enemy_bullets")
	sprite.scale = Vector2(BULLET_SCALE, BULLET_SCALE)
	sprite.play("fly")
	_apply_dir()
	# 寿命结束消失
	var t := get_tree().create_timer(life)
	t.timeout.connect(queue_free)

func _apply_dir() -> void:
	if sprite != null:
		sprite.flip_h = dir.x < 0.0

func _physics_process(delta: float) -> void:
	position += dir * speed * delta

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("players"):
		var source := damage_source if is_instance_valid(damage_source) else null
		if body.has_method("receive_enemy_hit"):
			body.call("receive_enemy_hit", damage, source)
		elif body.has_method("take_damage"):
			body.call("take_damage", damage)
	queue_free()
