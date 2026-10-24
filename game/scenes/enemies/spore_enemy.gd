class_name SporeEnemy
extends CharacterBody2D
## 孢子菇（forest_spore）：固定远程小怪。
## 数值来自 enemy-rules.md §5.4：
##   生命50；发现距离140；射程180(子弹寿命2s*120速)；前摇0.7s；子弹伤害10；
##   冷却2.2s；后摇0.4s；受击硬直0.2s(可打断蓄力)；受击闪烁0.1s。
## 状态机：IDLE -> WINDUP -> (发射子弹) RECOVER -> IDLE；受击进 HURT，可打断 WINDUP。
## 死亡：0.15s 后发 drop_requested 和 died 通知。
##
## 信号约定（见 enemy-rules.md §12.2，与姜京杨/李雨润对接）：
##   drop_requested(drop_table_id, 死亡位置, enemy_id, is_boss)  -> 掉落生成器
##   died(enemy_id, is_boss)                                     -> 关卡统计

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "forest_spore"
const DROP_TABLE_ID := "drop_spore_forest_01"

# --- 数值（enemy-rules.md §5.4 + 本次按需求调整）---
@export var max_hp: int = 50
@export var detect_range: float = 400.0  # 攻击射程（按需求放远；子弹 220×2s=440 射程内基本都能打到）
@export var bullet_speed: float = 220.0   # 子弹速度（按需求加快）
@export var bullet_life: float = 2.0
@export var bullet_damage: int = 10
@export var windup_time: float = 0.7
@export var recover_time: float = 0.4
@export var attack_cooldown: float = 0.9
@export var hurt_stun: float = 0.3
@export var hurt_flash: float = 0.0
# --- 追击与转身（本次新增）---
@export var move_speed: float = 20.0     # 朝玩家靠近的速度
@export var aggro_range: float = 800.0   # 玩家在这个范围内就一直追
@export var stop_distance: float = 50.0    # 贴脸这个距离才停
@export var gravity: float = 980.0
@export var touch_damage: int = 10        # 玩家碰到蘑菇时受到的伤害

# --- 平台边缘保护：前方没有地面就停下，绝不走出平台掉进坑/尖刺 ---
const EDGE_PROBE_X := 12.0   # 探测点在前方多远（碰撞体半宽 8 + 4）
const EDGE_PROBE_DOWN := 28.0  # 从脚底上方 2px 往下探多深
const FLOOR_MASK := 3        # 地形 layer 2（兼容 layer 1 的旧地形），结果再按 StaticBody2D 过滤

# --- 贴图（蒋子卓正式分帧，位于 assets/sprites/enemies/）---
const TEX_IDLE := preload("res://assets/sprites/enemies/spore_idle.png")
const TEX_WINDUP := preload("res://assets/sprites/enemies/spore_windup.png")
const TEX_HURT := preload("res://assets/sprites/enemies/spore_hurt.png")
const TEX_DEATH := [
	preload("res://assets/sprites/enemies/spore_death_0.png"),
	preload("res://assets/sprites/enemies/spore_death_1.png"),
	preload("res://assets/sprites/enemies/spore_death_2.png"),
]

const BULLET_SCENE := preload("res://scenes/combat/spore_bullet.tscn")

enum State { IDLE, WINDUP, RECOVER, HURT, DEATH }

@onready var sprite: Sprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D

var hp: int = max_hp
var state: State = State.IDLE
var _cooldown_left: float = 0.0
var _state_timer: float = 0.0
var _walk_t: float = 0.0
var _alive: bool = true
var _home_pos: Vector2 = Vector2.ZERO
var _patrol_dir: float = 1.0

func _ready() -> void:
	hp = max_hp
	_home_pos = global_position
	add_to_group("enemies")
	add_to_group("attack_targets")
	_refresh_sprite()

func _physics_process(delta: float) -> void:
	if not _alive:
		return
	if _cooldown_left > 0.0:
		_cooldown_left -= delta

	# 重力：站地面时不额外加速，悬空时下落
	if not is_on_floor():
		velocity.y += gravity * delta
	else:
		velocity.y = 0.0

	var p := _nearest_player()
	var want_dir := 0.0
	if p != null:
		sprite.flip_h = p.global_position.x < global_position.x
		var d := global_position.distance_to(p.global_position)
		if d > stop_distance and d <= aggro_range:
			want_dir = signf(p.global_position.x - global_position.x)
	# 平台边缘保护：前方没有地面就停在边上不动，不会跟着玩家掉进坑/尖刺；
	# 玩家回到自己这侧平台后，前方重新有地面，自然继续走。
	if want_dir != 0.0 and _has_floor_ahead(want_dir):
		velocity.x = want_dir * move_speed
	else:
		velocity.x = 0.0

	match state:
		State.IDLE:
			_state_timer += delta
			if p != null:
				var d2 := global_position.distance_to(p.global_position)
				if d2 <= detect_range and _cooldown_left <= 0.0:
					_enter_windup()
		State.WINDUP:
			_state_timer += delta
			if _state_timer >= windup_time:
				_fire_bullet()
				_enter_recover()
		State.RECOVER:
			_state_timer += delta
			if _state_timer >= recover_time:
				_enter_idle()
		State.HURT:
			pass

	move_and_slide()

	# 撞墙就转身，不跳
	if is_on_wall():
		_patrol_dir = -_patrol_dir

	# 走路摆动
	var moving := absf(velocity.x) > 0.1
	if moving:
		_walk_t += delta * 8.0
		sprite.position.y = -absf(sin(_walk_t)) * 3.0
	else:
		_walk_t = 0.0
		sprite.position.y = lerpf(sprite.position.y, 0.0, delta * 10.0)

## 玩家/灵宠/其他伤害统一入口（enemy-rules.md §12.1 接口约定）
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	_enter_hurt()

## 玩家攻击判定（Area2D 命中一次后由玩家侧关闭，这里只负责扣血）
func _enter_hurt() -> void:
	state = State.HURT
	_state_timer = 0.0
	sprite.texture = TEX_HURT
	sprite.modulate = Color(1.15, 0.9, 0.9)
	# 受伤帧显示 hurt_stun 秒后切回 idle
	var t := get_tree().create_timer(hurt_stun)
	t.timeout.connect(func():
		sprite.modulate = Color.WHITE
		if _alive:
			_enter_idle()
	)

func _enter_idle() -> void:
	state = State.IDLE
	_state_timer = 0.0
	sprite.modulate = Color.WHITE
	_refresh_sprite()

func _enter_windup() -> void:
	state = State.WINDUP
	_state_timer = 0.0
	sprite.texture = TEX_WINDUP
	# 蓄力发光（可读招前摇）
	sprite.modulate = Color(1.5, 1.4, 0.7)

func _enter_recover() -> void:
	state = State.RECOVER
	_state_timer = 0.0
	_cooldown_left = attack_cooldown
	sprite.modulate = Color.WHITE
	_refresh_sprite()

func _fire_bullet() -> void:
	var p := _nearest_player()
	if p == null:
		_enter_idle()
		return
	var bullet: Area2D = BULLET_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(bullet)
	bullet.global_position = global_position + Vector2(0, -8)
	# 水平发射，不随玩家高度斜射
	var dir_x := 1.0 if p.global_position.x >= global_position.x else -1.0
	bullet.setup(bullet_damage, bullet_speed, bullet_life, Vector2(dir_x, 0.0))

func _die() -> void:
	_alive = false
	state = State.DEATH
	body_collision.set_deferred("disabled", true)
	# 播放死亡帧序列
	_play_death_frames()

func _play_death_frames() -> void:
	var _i := 0
	# 0.15s 后发掉落通知（enemy-rules.md §4.3）
	var drop_timer := get_tree().create_timer(0.15)
	drop_timer.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, global_position, ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	for tex in TEX_DEATH:
		sprite.texture = tex
		await get_tree().create_timer(0.18).timeout
		_i += 1
	queue_free()

func _refresh_sprite() -> void:
	match state:
		State.WINDUP:
			sprite.texture = TEX_WINDUP
		State.HURT:
			sprite.texture = TEX_HURT
		_:
			sprite.texture = TEX_IDLE

## 前方 dir 方向一小段距离内是否还有地面（用于平台边缘保护）
func _has_floor_ahead(dir: float) -> bool:
	var space := get_world_2d().direct_space_state
	var probe_x := global_position.x + dir * EDGE_PROBE_X
	var from := Vector2(probe_x, global_position.y - 2.0)
	var to := Vector2(probe_x, global_position.y + EDGE_PROBE_DOWN)
	var query := PhysicsRayQueryParameters2D.create(from, to, FLOOR_MASK)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return false
	# 只认静态地形；别把玩家/其他角色当成地面
	return hit.get("collider") is StaticBody2D

func _nearest_player() -> Node2D:
	# 正式 player 没有 group，按节点名查找；测试场景里给 player 加了 "players" group 作为兜底
	var players := get_tree().get_nodes_in_group("players")
	if players.is_empty():
		var p := get_tree().root.find_child("Player", true, false)
		if p is Node2D:
			return p
		return null
	var best: Node2D = null
	var best_d := INF
	for n in players:
		if n is Node2D:
			var d := global_position.distance_to((n as Node2D).global_position)
			if d < best_d:
				best_d = d
				best = n
	return best

## 玩家身体碰到蘑菇：对玩家造成接触伤害（玩家有无敌帧，不会连续掉血）
func _on_touch_body_entered(body: Node) -> void:
	if not _alive:
		return
	if body.is_in_group("players") and body.has_method("take_damage"):
		body.take_damage(touch_damage)
