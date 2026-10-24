extends CharacterBody2D
## 测试玩家（最小可玩，供验收“孢子菇攻击→掉落”流程）。
## 说明：正式 player.gd 由李雨润负责；这里只做能跑的最小版本，放在 combat 内。
## 操作：A/D 或 ←/→ 移动；空格/W 跳跃；J 攻击（伤害10，命中一次即停）。
## 受击：0.8s 无敌帧闪烁；血瓶拾取回 30 点。

const PLAYER_GROUP := "players"
const TEX_IDLE := preload("res://assets/sprites/player/player_idle.png")

@export var move_speed: float = 130.0
@export var jump_velocity: float = -260.0
@export var gravity: float = 980.0
@export var attack_damage: int = 10
@export var attack_window: float = 0.15
@export var max_hp: int = 120
@export var invuln_time: float = 0.8

@onready var sprite: Sprite2D = $Sprite
@onready var hit_area: Area2D = $HitArea
@onready var hit_shape: CollisionShape2D = $HitArea/CollisionShape2D

var hp: int = 120
var _invuln_left: float = 0.0
var _attacking: bool = false
var _attack_cd: float = 0.0
var _facing: float = 1.0
var _connected: Dictionary = {}  # pickup instance_id -> true

# 拾取统计（验收用）
var coins: int = 0
var xp: int = 0
var potions_drank: int = 0

func _ready() -> void:
	hp = max_hp
	add_to_group(PLAYER_GROUP)
	sprite.texture = TEX_IDLE
	# 源图 498x803，缩放到和 32px 小怪接近
	sprite.scale = Vector2(0.08, 0.08)
	sprite.centered = true
	hit_area.monitoring = false
	hit_area.visible = false
	($Camera2D as Camera2D).make_current()

func _physics_process(delta: float) -> void:
	# 自动连接场上拾取物（捡起更新统计）
	_connect_pickups()

	if not is_on_floor():
		velocity.y += gravity * delta
	else:
		velocity.y = 0.0

	var dir := 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		dir -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		dir += 1.0
	velocity.x = dir * move_speed
	if dir != 0.0:
		_facing = signf(dir)
		sprite.flip_h = _facing < 0.0

	if is_on_floor() and (Input.is_physical_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_W)):
		velocity.y = jump_velocity

	if _invuln_left > 0.0:
		_invuln_left -= delta
		sprite.modulate.a = 0.4 if int(_invuln_left * 20) % 2 == 0 else 1.0
	else:
		sprite.modulate.a = 1.0

	if _attack_cd > 0.0:
		_attack_cd -= delta

	if Input.is_physical_key_pressed(KEY_J) and not _attacking and _attack_cd <= 0.0:
		_start_attack()

	move_and_slide()

## 敌人/子弹对玩家的伤害入口（enemy-rules.md §12.1 约定）
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if _invuln_left > 0.0:
		return
	hp -= amount
	_invuln_left = invuln_time
	if hp <= 0:
		hp = max_hp  # 测试用：倒地后原地复活
		pass

func _start_attack() -> void:
	_attacking = true
	_attack_cd = 0.5  # 旧铁剑攻击间隔0.5s（enemy-rules.md §1）
	hit_area.position = Vector2(_facing * 22, -4)
	hit_area.visible = true
	hit_area.monitoring = true
	await get_tree().create_timer(attack_window).timeout
	hit_area.monitoring = false
	hit_area.visible = false
	_attacking = false

func _on_hit_area_body_entered(body: Node) -> void:
	if body != self and body.has_method("take_damage"):
		body.take_damage(attack_damage, global_position, "player")

func _connect_pickups() -> void:
	for p in get_tree().get_nodes_in_group("pickups"):
		var id_key := p.get_instance_id()
		if _connected.has(id_key):
			continue
		_connected[id_key] = true
		p.item_picked.connect(_on_item_picked)

func _on_item_picked(item_id: String, amount: int) -> void:
	match item_id:
		"coin":
			coins += amount
		"xp_shard":
			xp += amount
		"health_potion":
			potions_drank += amount
			hp = mini(max_hp, hp + 30 * amount)  # 血瓶回30，不超过上限

## 供 HUD 读取
func get_inventory_text() -> String:
	return "金币 %d | 经验 %d | 血瓶 %d" % [coins, xp, potions_drank]
