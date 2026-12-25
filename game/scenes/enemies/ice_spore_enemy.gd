class_name IceSporeEnemy
extends CharacterBody2D
## 冰雪孢子菇：攻击逻辑与普通孢子菇完全一致（探测/追击/前摇/后摇/冷却/受击/死亡），
## 唯一区别是远程攻击从孢子弹换成攻击帧里的蓝色气体，气体会朝玩家移动并造成伤害。
## 数值沿用 enemy-rules.md §5.4：生命50、射程400、前摇0.7s、伤害10、冷却0.9s。

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "ice_spore"
const DROP_TABLE_ID := "drop_spore_forest_01"

@export var max_hp: int = 50
@export var detect_range: float = 400.0
@export var bullet_speed: float = 140.0   # 蓝色云飞行速度：比普通孢子弹(220)减慢，2s 寿命射程 280，
                                          # 玩家有更多反应时间（射程 400 探测不变）
@export var bullet_life: float = 2.0
@export var bullet_damage: int = 10
@export var windup_time: float = 0.7
@export var recover_time: float = 0.4
@export var attack_cooldown: float = 0.9
@export var hurt_stun: float = 0.3
@export var hurt_flash: float = 0.0
@export var move_speed: float = 20.0
@export var patrol_speed: float = 12.0
@export var patrol_pause: float = 0.6
@export var aggro_range: float = 800.0
@export var stop_distance: float = 50.0
@export var gravity: float = 980.0

const EDGE_PROBE_X := 30.0
const EDGE_PROBE_DOWN := 20.0
const FLOOR_MASK := 3
const PLATFORM_TOLERANCE := 16.0
const CHASE_HEIGHT_RANGE := 160.0   # 玩家跳起或站在斜坡上也要追
const CHASE_KEEP_HEIGHT := 200.0    # 已追击的滞回范围
const FLAT_SLOPE_ANGLE := 0.22      # 约 12.6° 以内视为平地，陡坡只走不打
const BODY_HALF_W := 24.0
const BODY_HEIGHT := 48.0
const FOOT_OFFSET := 24.0
const SPRITE_SINK := 10.0   # 精灵下压：素材每帧底部有 2px 留白(×0.43≈1px)，且草地绘制边缘在
                            # 碰撞顶面(y=290)下方约 8px，压 10px 才能贴住可视草地上边缘不悬空
# 素材攻击帧里云朵相对敌人原点的位置：气体从这里开始向前飞，
# 这样画面里只有素材里那一朵云，不会再额外多出一朵。
const GAS_MUZZLE_OFFSET := Vector2(28.0, 5.0)

const FRAMES := preload("res://scenes/enemies/ice_spore_frames.tres")
const GAS_SCENE := preload("res://scenes/combat/ice_spore_gas.tscn")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

enum State { IDLE, WINDUP, RECOVER, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D

var hp: int = max_hp
var state: State = State.IDLE
var _cooldown_left: float = 0.0
var _state_timer: float = 0.0
var _anim: String = ""
var _anim_frame: int = 0
var _anim_time: float = 0.0
var _alive: bool = true
var _home_pos: Vector2 = Vector2.ZERO
var _patrol_dir: float = 1.0
var _chasing: bool = false
var _turn_timer: float = 0.0
var _facing: float = 1.0
var _engaged: bool = false # 是否已进入相机画面（入画后才允许起手攻击）

const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")

func _ready() -> void:
	hp = max_hp
	_home_pos = global_position
	add_to_group("enemies")
	add_to_group("attack_targets")
	_refresh_sprite()
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(56.0, FOOT_OFFSET)
	add_child(bar)

func _physics_process(delta: float) -> void:
	_advance_anim(delta)
	if not _alive:
		return
	if _cooldown_left > 0.0:
		_cooldown_left -= delta

	if not is_on_floor():
		velocity.y += gravity * delta
	else:
		velocity.y = 0.0

	var p := _nearest_player()
	var d := INF
	if p != null:
		d = global_position.distance_to(p.global_position)
	_update_chase_state(p, d)

	if _turn_timer > 0.0:
		_turn_timer -= delta
		velocity.x = 0.0
	elif _chasing:
		var want_dir := signf(p.global_position.x - global_position.x)
		if want_dir != 0.0:
			_facing = want_dir
		sprite.flip_h = _facing < 0.0
		if d > stop_distance and _has_floor_ahead(want_dir):
			velocity.x = want_dir * move_speed
		else:
			velocity.x = 0.0
	else:
		if not _has_floor_ahead(_patrol_dir) or (is_on_wall() and signf(get_wall_normal().x) == -_patrol_dir):
			_patrol_dir = -_patrol_dir
			_turn_timer = patrol_pause
			velocity.x = 0.0
		else:
			velocity.x = EnemySlope.patrol_velocity(self, delta, _patrol_dir, patrol_speed)
		_facing = _patrol_dir
		sprite.flip_h = _facing < 0.0

	match state:
		State.IDLE:
			_state_timer += delta
			# 与普通孢子菇一致：斜坡上只走不打，平地才起手
			if p != null and _chasing and _on_flat_ground():
				var d2 := global_position.distance_to(p.global_position)
				if d2 <= detect_range and _cooldown_left <= 0.0:
					_enter_windup()
		State.WINDUP:
			_state_timer += delta
			if _state_timer >= windup_time:
				if _chasing and _on_flat_ground():
					_fire_gas()
					_enter_recover()
				else:
					_enter_idle()
		State.RECOVER:
			_state_timer += delta
			if _state_timer >= recover_time:
				_enter_idle()
		State.HURT:
			pass

	# 和普通孢子菇一样，攻击时身体保持原位，不后移也不额外抖动
	sprite.position.x = 0.0

	# 根缚定身：压制主动水平移动（巡逻/追击/冲锋不再横冲）。
	# 放在 move_and_slide() 之前、且在所有速度写入之后，
	# 这样重力与竖直速度不受影响——空中的敌人中招后仍会正常落地。
	EnemyRoot.clamp_movement(self)

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)
	# 阻挡判定对范围内所有玩家生效（玩家1与火狐灵宠同在 players 组）
	for target in get_tree().get_nodes_in_group("players"):
		if target is Node2D:
			_block_player(target as Node2D)

	if state == State.IDLE:
		_play("walk" if absf(velocity.x) > 0.1 else "idle")

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 只压制水平速度：重力、落地判定、受伤与死亡流程都照常，空中的敌人中招后仍会落地。
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)


func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	_enter_hurt()

func _enter_hurt() -> void:
	state = State.HURT
	_state_timer = 0.0
	SfxManager.play("ice_spore_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	_play("hurt", true)
	sprite.modulate = Color(1.15, 0.9, 0.9)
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
	if not _can_attack():
		return
	state = State.WINDUP
	_state_timer = 0.0
	_show_frame("attack", 0)
	SfxManager.play("ice_spore_windup", global_position, 1.0, -5.0)
	print("[冰雪孢子菇 %s] 射击：前摇 → 发射蓝色气体 → 后坐" % name)
	sprite.modulate = Color(1.5, 1.4, 0.7)

func _enter_recover() -> void:
	state = State.RECOVER
	_state_timer = 0.0
	_cooldown_left = attack_cooldown
	sprite.modulate = Color.WHITE
	_show_frame("attack", 1)
	var t := get_tree().create_timer(0.12)
	t.timeout.connect(func():
		if _alive and state == State.RECOVER:
			_show_frame("attack", 2)
	)

func _fire_gas() -> void:
	var p := _nearest_player()
	if p == null:
		_enter_idle()
		return
	var gas: Area2D = GAS_SCENE.instantiate()
	# 刺猬时间反伤来源：写入发射者，命中时由玩家侧结算（add_child 前写入）
	gas.set("damage_source", self)
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(gas)
	var dir_x := signf(_facing)
	if is_zero_approx(dir_x):
		dir_x = 1.0
	gas.global_position = global_position + Vector2(GAS_MUZZLE_OFFSET.x * dir_x, GAS_MUZZLE_OFFSET.y)
	gas.call("setup", bullet_damage, bullet_speed, bullet_life, Vector2(dir_x, 0.0))
	SfxManager.play("ice_spore_shoot", global_position, 1.0, -4.0)

func _die() -> void:
	_alive = false
	state = State.DEATH
	body_collision.set_deferred("disabled", true)
	SfxManager.play("ice_spore_death", global_position, 1.0, -1.0)
	_play_death_frames()

func _play_death_frames() -> void:
	_play("death", true)
	var drop_timer := get_tree().create_timer(0.15)
	drop_timer.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	await get_tree().create_timer(0.6).timeout
	queue_free()

func _refresh_sprite() -> void:
	match state:
		State.WINDUP:
			_show_frame("attack", 0)
		State.HURT:
			_play("hurt", true)
		State.DEATH:
			_play("death", true)
		_:
			_play("idle")

func _play(anim: String, restart := false) -> void:
	if not FRAMES.has_animation(anim):
		return
	if anim == _anim and not restart:
		return
	_anim = anim
	_anim_frame = 0
	_anim_time = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

func _show_frame(anim: String, idx: int) -> void:
	if not FRAMES.has_animation(anim):
		return
	_anim = anim
	_anim_frame = idx
	_anim_time = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var tex := FRAMES.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex == null:
		return
	var h := tex.region.size.y
	sprite.offset = Vector2.ZERO
	sprite.position.y = FOOT_OFFSET - h * 0.5 * sprite.scale.y + SPRITE_SINK

func _advance_anim(delta: float) -> void:
	if _anim == "":
		return
	var count := FRAMES.get_frame_count(_anim)
	if count <= 1:
		return
	var fps := FRAMES.get_animation_speed(_anim)
	if fps <= 0.0:
		return
	var loop := FRAMES.get_animation_loop(_anim)
	_anim_time += delta
	var step := 1.0 / fps
	while _anim_time >= step:
		_anim_time -= step
		if _anim_frame + 1 >= count:
			if not loop:
				_anim_frame = count - 1
				_apply_frame()
				return
			_anim_frame = 0
		else:
			_anim_frame += 1
		_apply_frame()

## 斜坡感知的前方地面探测（交给 EnemySlope 统一处理，避免把坡面误判成断崖）
func _has_floor_ahead(dir: float) -> bool:
	return EnemySlope.has_floor_ahead(self, dir, EDGE_PROBE_X, FOOT_OFFSET, FLOOR_MASK)

## 根节点转回水平且着地才算平地；只有平地才喷气
func _on_flat_ground() -> bool:
	return is_on_floor() and absf(rotation) <= FLAT_SLOPE_ANGLE

func _update_chase_state(p: Node2D, d: float) -> void:
	var was_chasing := _chasing
	# 玩家/灵宠在另一层平台：只待机巡逻、边界折返，不追也不进入攻击状态
	if p == null or d > aggro_range or not EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
		_chasing = false
	else:
		var dy := _foot_y(p) - _self_foot_y()
		if _chasing:
			_chasing = dy <= CHASE_KEEP_HEIGHT
		else:
			_chasing = absf(dy) <= CHASE_HEIGHT_RANGE
	if _chasing != was_chasing:
		print("[冰雪孢子菇 %s] %s -> %s" % [
			name,
			"追击" if was_chasing else "巡逻",
			"追击" if _chasing else "巡逻",
		])

func _body_rect(body: Node2D) -> Rect2:
	for c in body.find_children("*", "CollisionShape2D", true, false):
		var cs := c as CollisionShape2D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		if cs.shape is RectangleShape2D:
			var s := (cs.shape as RectangleShape2D).size
			var cx := body.global_position.x + cs.position.x
			var bottom := body.global_position.y + cs.position.y + s.y * 0.5
			return Rect2(cx - s.x * 0.5, bottom - s.y, s.x, s.y)
	return Rect2(body.global_position.x - 9.0, body.global_position.y - 20.0, 18.0, 40.0)

func _self_foot_y() -> float:
	return global_position.y + FOOT_OFFSET

func _foot_y(body: Node2D) -> float:
	var r := _body_rect(body)
	return r.position.y + r.size.y

func _block_player(p: Node2D) -> void:
	if p == null or not _alive:
		return
	var mine := Rect2(global_position.x - BODY_HALF_W, _self_foot_y() - BODY_HEIGHT, BODY_HALF_W * 2.0, BODY_HEIGHT)
	var pr := _body_rect(p)
	if not pr.intersects(mine):
		return
	if pr.position.y + pr.size.y <= mine.position.y + 2.0:
		return
	var dx := p.global_position.x - global_position.x
	var dir := signf(dx)
	if is_zero_approx(dir):
		dir = 1.0
	p.global_position.x = global_position.x + dir * (BODY_HALF_W + pr.size.x * 0.5)
	if p is CharacterBody2D and signf((p as CharacterBody2D).velocity.x) == -dir:
		(p as CharacterBody2D).velocity.x = 0.0

## 入画门控：从屏外走入的敌人首次进入相机视野后才允许起手攻击，入画后永久解除（见 EnemyEngagement）。
func _can_attack() -> bool:
	if not _engaged and EnemyEngagement.is_in_camera_view(self):
		_engaged = true
	return _engaged


func get_behavior_name() -> String:
	return "追击" if _chasing else "巡逻"

func _nearest_player() -> Node2D:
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
