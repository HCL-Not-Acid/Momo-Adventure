class_name ForestLampShroom
extends CharacterBody2D
## 灯笼菇（forest_lamp_shroom）：48px 本体、灯笼轻摆的近战小怪。
## 主招式（约 85%）：正面 44px 内灯焰横扫；冷门招式：玩家绕到背后 40px 内持续 0.3s，回身杖砸。
##
## 状态机：
##   IDLE(4帧，灯笼轻摆/伞盖呼吸) ──玩家进 180px──> CHASE(6帧，55px/s 追击)
##   CHASE ──正面距离≤44──> WINDUP(0.50s，attack1 帧1-2 慢放 + 灯笼亮一档)
##         ──> ATTACK(帧3 生成灯焰剑光 Area2D) ──> RECOVER(0.35s) ──> CHASE
##         ──冷却 1.0s 内不再出招，只绕步──
##   CHASE ──玩家绕到背后(x方向反了)且 40px 内持续 0.3s──> BACK_SWING(attack2 帧1-2→帧3 开判定)
##         用完后 0.6s 内转向玩家，避免连续背打
##   CHASE ──目标丢失 2s──> RETURN；IDLE 无目标 10s ──> RETURN（走回出生点）
##   HURT(4帧，0.25s，打断一切) / DEATH(4帧)
##
## 伤害入口 take_damage 与根缚 apply_root 按 enemy-rules.md 约定；死亡 0.15s 后发掉落与统计信号。

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "forest_lamp_shroom"
# 借用现有菌类掉落表，不改动 game/data/drop_tables（归他人所有）
const DROP_TABLE_ID := "drop_spore_forest_01"

# --- 数值（全部可导出调整）---
@export var max_hp: int = 60
@export var detect_range: float = 180.0       # 玩家进入即追击（贴身出招范围）
@export var aggro_range: float = 800.0        # 同平台察觉范围：与第一关野猪/孢子菇一致，进这个距离就从远处走来
@export var chase_speed: float = 55.0
@export var return_speed: float = 55.0
@export var attack_range: float = 44.0        # 正面出招距离
@export var back_range: float = 40.0          # 背后杖砸距离
@export var back_hold_time: float = 0.3       # 背后持续多久才出杖砸
@export var windup_time: float = 0.50         # 前摇（帧1-2 慢放）
@export var attack_time: float = 0.14         # 帧3 判定窗口
@export var recover_time: float = 0.35
@export var attack_cooldown: float = 1.0      # 冷却内只绕步，不出招
@export var back_turn_time: float = 0.6       # 杖砸后转向玩家的时间窗
@export var hurt_stun: float = 0.25
@export var idle_return_delay: float = 10.0   # 无目标多久走回出生点
@export var lost_target_delay: float = 2.0    # 追击中丢失目标多久回返
@export var slash_damage: int = 12
@export var slam_damage: int = 10
@export var gravity: float = 980.0

# --- 本体 48px（脚底 = 节点 y + 24）---
const BODY_HALF_W := 24.0
const BODY_HEIGHT := 48.0
const FOOT_OFFSET := 24.0
const SPRITE_SINK := 4.0
const FLOOR_MASK := 3
const EDGE_PROBE_X := 28.0
const CHASE_HEIGHT_RANGE := 120.0
const CHASE_KEEP_HEIGHT := 180.0
# 同平台判定的高差容差：灯笼菇不会跳，只能在同一块连续地面上追击。
# 之前传 180 会把“玩家在头顶高台上、灯笼菇在下方地面”也判成同平台，灯笼菇走到玩家正下方后
# 左右方向每帧反转、原地疯狂左右转身；收紧到 32（45° 斜坡 24px 步进高差 24、16px 台阶都仍算连续，
# 而高台/下层平台 ≥64px 的落差会被判为不同平台，不再隔着台沿追人）。
const CHASE_PLATFORM_TOLERANCE := 32.0
# 朝向死区：目标几乎在正上/正下方（水平差很小）时保持原朝向，避免 ±1px 抖动就来回翻面
const FACING_DEADZONE := 4.0

const FRAMES := preload("res://scenes/enemies/forest_lamp_shroom_frames.tres")
const SLASH_SCENE := preload("res://scenes/combat/forest_lamp_flame_slash.tscn")
const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

# 各状态 region 平均高度 → 统一映射到 48px 本体高度（走路帧为准，切状态不忽大忽小）
const STATE_SCALE := {
	"idle": 0.1701, "walk": 0.1534, "attack1": 0.1114,
	"attack2": 0.1095, "hurt": 0.1643, "death": 0.1448,
}

enum State { IDLE, CHASE, WINDUP, ATTACK, RECOVER, BACK_SWING, RETURN, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var attack_box: Area2D = $AttackBox

var hp: int = max_hp
var state: State = State.IDLE
var _state_t := 0.0
var _cd := 0.0
var _no_target_t := 0.0
var _lost_t := 0.0
var _back_behind_t := 0.0
var _back_turn_t := 0.0
var _back_phase := 0            # 0 前摇 / 1 出手 / 2 后摇
var _alive := true
var _engaged := false       # 是否已进入相机画面（入画后才允许起手攻击）
var _facing := 1.0
var _sprite_facing := 1.0   # 精灵显示朝向：始终朝玩家/移动方向，不受背后判定保留旧朝向影响
var _home_pos: Vector2
var _anim := ""
var _anim_frame := 0
var _anim_t := 0.0
var _sway_t := 0.0
var _hit_bodies: Array[Node] = []
var _slash_spawned := false

func _ready() -> void:
	hp = max_hp
	_home_pos = global_position
	add_to_group("enemies")
	add_to_group("attack_targets")
	attack_box.body_entered.connect(_on_attack_body_entered)
	_set_attack_box(false)
	sprite.sprite_frames = FRAMES
	_play("idle")
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(56.0, FOOT_OFFSET)
	add_child(bar)

func _physics_process(delta: float) -> void:
	_sway_t += delta
	match state:
		State.IDLE, State.CHASE, State.RETURN, State.RECOVER, State.HURT, State.DEATH:
			_advance_anim(delta)
		_:
			pass
	if state == State.IDLE:
		_apply_frame()      # 伞盖呼吸/灯笼轻摆（每帧重算缩放与偏移）

	if state == State.DEATH or not _alive:
		return
	if _cd > 0.0:
		_cd -= delta
	if _back_turn_t > 0.0:
		_back_turn_t -= delta

	if not is_on_floor():
		velocity.y += gravity * delta
	else:
		velocity.y = 0.0

	var p := _nearest_player()
	var d := INF
	if p != null:
		d = global_position.distance_to(p.global_position)
	# 察觉范围：同平台且进入 aggro_range 即朝玩家靠近（与第一关野猪一致），从画面外刷出后会自己走进画面；
	# 出招仍由 attack_range(44) 与入画门控 _can_attack 限制。
	var aware := p != null and d <= maxf(detect_range, aggro_range)
	if aware and not EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK, CHASE_PLATFORM_TOLERANCE):
		aware = false

	var dx := 0.0
	if p != null:
		dx = p.global_position.x - global_position.x
	var behind := p != null and signf(dx) != 0.0 and signf(dx) != _facing

	match state:
		State.IDLE:
			velocity.x = 0.0
			if aware:
				_face_towards(p)
				_lost_t = 0.0
				_no_target_t = 0.0
				_enter_chase()
			else:
				_no_target_t += delta
				if _no_target_t >= idle_return_delay:
					_enter_return()

		State.CHASE:
			_state_t += delta
			if not aware:
				_lost_t += delta
				if _lost_t >= lost_target_delay:
					_enter_return()
			else:
				_lost_t = 0.0
				_no_target_t = 0.0
				# 背后判定：x 方向反了（玩家绕背）且 40px 内持续 0.3s
				if behind and absf(dx) <= back_range and _back_turn_t <= 0.0:
					_back_behind_t += delta
					if _back_behind_t >= back_hold_time:
						_enter_back_swing(p)
				else:
					_back_behind_t = 0.0
			if state == State.CHASE:
				var dir := signf(dx)
				# 玩家在正面时更新朝向；绕背时保持原朝向，等杖砸再回身
				if dir != 0.0 and not behind and absf(dx) > 4.0:
					_facing = dir
				sprite.flip_h = _sprite_facing > 0.0
				if d > attack_range:
					# 水平已对齐（目标近乎在正上方/正下方）时停步，不为了 1px 偏差左右来回折返
					velocity.x = dir * chase_speed if absf(dx) > FACING_DEADZONE * 0.5 and _has_floor_ahead(dir) else 0.0
				elif _cd > 0.0 and absf(dx) > FACING_DEADZONE:
					# 冷却内只绕步：贴身小步来回，不出招；台沿方向没有地面时不再往外挪步。
					# 目标已在朝向死区内（贴身重合）时原地站住，绕步幅度（约 3px）不会越过目标 x 导致来回翻面
					var strafe := sin(_state_t * 6.0)
					velocity.x = strafe * chase_speed * 0.35 if _has_floor_ahead(signf(strafe)) else 0.0
				else:
					velocity.x = 0.0
				# 正面 44px 内出主招式（占比约 85%）
				if aware and not behind and d <= attack_range and _cd <= 0.0:
					_enter_windup(p)
				_play("walk" if absf(velocity.x) > 0.1 else "idle")

		State.WINDUP:
			velocity.x = 0.0
			_state_t += delta
			# 帧1-2 慢放：前半帧1、后半帧2；灯笼亮一档
			_set_frame_index(1 if _state_t < windup_time * 0.5 else 2)
			sprite.modulate = Color(1.35, 1.18, 0.72)
			if _state_t >= windup_time:
				_enter_attack()

		State.ATTACK:
			velocity.x = 0.0
			_state_t += delta
			_set_frame_index(3)
			if not _slash_spawned:
				_spawn_slash()
			if _state_t >= attack_time:
				_enter_recover()

		State.RECOVER:
			velocity.x = 0.0
			_state_t += delta
			if _state_t >= recover_time:
				_enter_chase()

		State.BACK_SWING:
			velocity.x = 0.0
			_state_t += delta
			if _back_turn_t > 0.0 and p != null:
				_face_towards(p)    # 用完后 0.6s 内转向玩家，避免连续背打
			match _back_phase:
				0:
					_set_frame_index(1 if _state_t < windup_time * 0.5 else 2)
					if _state_t >= windup_time:
						_back_phase = 1
						_state_t = 0.0
						_set_frame_index(3)
						_hit_bodies.clear()
						_apply_attack_box_facing()
						_set_attack_box(true)
				1:
					if _state_t >= attack_time:
						_back_phase = 2
						_state_t = 0.0
						_set_attack_box(false)
				2:
					if _state_t >= recover_time:
						_enter_chase()

		State.RETURN:
			_lost_t = 0.0
			if aware:
				_enter_chase()
			else:
				var dx_home := _home_pos.x - global_position.x
				if absf(dx_home) <= 4.0:
					velocity.x = 0.0
					_enter_idle()
				else:
					var dir := signf(dx_home)
					_facing = dir
					sprite.flip_h = _sprite_facing > 0.0
					velocity.x = dir * return_speed if _has_floor_ahead(dir) else 0.0
					_play("walk" if absf(velocity.x) > 0.1 else "idle")

		State.HURT:
			velocity.x = 0.0
			_state_t += delta
			if _state_t >= hurt_stun:
				_enter_chase()

	# 精灵显示朝向始终面向玩家/移动方向：玩家绕背时 _facing 保留旧值用于杖砸判定，
	# 但身体在走路/待机/受击等所有状态下都要正对玩家，不能背着走
	var visual_dir := 0.0
	if state in [State.WINDUP, State.ATTACK, State.RECOVER, State.BACK_SWING]:
		# 出招期间朝向锁死在起手方向，玩家绕到另一侧也不能让身体反过来
		visual_dir = _facing
	elif aware and p != null and absf(dx) > FACING_DEADZONE:
		# 目标在正上/正下方（水平差在死区内）时不改朝向，避免围绕 0 抖动导致疯狂左右翻面
		visual_dir = signf(dx)
	if is_zero_approx(visual_dir):
		visual_dir = signf(velocity.x)
	if not is_zero_approx(visual_dir):
		_sprite_facing = visual_dir
	sprite.flip_h = _sprite_facing > 0.0

	EnemyRoot.clamp_movement(self)
	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须）：只压制水平移动，重力/落地/受伤照常
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)

## 玩家/灵宠统一伤害入口：受击打断一切（含前摇与杖砸）
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	_enter_hurt()

# --- 状态切换 ---
func _enter_idle() -> void:
	state = State.IDLE
	_state_t = 0.0
	_no_target_t = 0.0
	_lost_t = 0.0
	_back_behind_t = 0.0
	velocity.x = 0.0
	sprite.modulate = Color.WHITE
	_set_attack_box(false)
	_play("idle")

func _enter_chase() -> void:
	state = State.CHASE
	_state_t = 0.0
	_back_behind_t = 0.0
	sprite.modulate = Color.WHITE
	_set_attack_box(false)
	_play("idle")

func _enter_return() -> void:
	state = State.RETURN
	_state_t = 0.0
	_lost_t = 0.0
	_back_behind_t = 0.0
	sprite.modulate = Color.WHITE
	_set_attack_box(false)
	_play("walk")

func _enter_windup(p: Node2D) -> void:
	if not _can_attack():
		return
	state = State.WINDUP
	_state_t = 0.0
	velocity.x = 0.0
	_face_towards(p)             # 前摇开始锁定玩家方向
	sprite.flip_h = _sprite_facing > 0.0
	SfxManager.play("lamp_shroom_windup", global_position, 1.0, -5.0)
	_play("attack1", true)

func _enter_attack() -> void:
	state = State.ATTACK
	_state_t = 0.0
	_slash_spawned = false
	_set_frame_index(3)          # 帧3 才开判定/出剑光

func _enter_recover() -> void:
	state = State.RECOVER
	_state_t = 0.0
	_cd = attack_cooldown        # 冷却从出手后开始，1.0s 内只绕步
	sprite.modulate = Color.WHITE
	_play("idle")

func _enter_back_swing(p: Node2D) -> void:
	state = State.BACK_SWING
	_state_t = 0.0
	_back_phase = 0
	_back_behind_t = 0.0
	_back_turn_t = back_turn_time
	_cd = attack_cooldown
	velocity.x = 0.0
	_face_towards(p)             # 立刻回身面向玩家
	sprite.flip_h = _sprite_facing > 0.0
	sprite.modulate = Color(1.45, 1.15, 0.75)
	_set_attack_box(false)
	_play("attack2", true)

func _enter_hurt() -> void:
	state = State.HURT
	_state_t = 0.0
	_cd = maxf(_cd, 0.2)
	velocity.x = 0.0
	_set_attack_box(false)
	SfxManager.play("lamp_shroom_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	_play("hurt", true)
	sprite.modulate = Color(1.25, 0.85, 0.85)

func _die() -> void:
	_alive = false
	state = State.DEATH
	velocity = Vector2.ZERO
	_set_attack_box(false)
	body_collision.set_deferred("disabled", true)
	sprite.modulate = Color.WHITE
	SfxManager.play("lamp_shroom_death", global_position, 1.0, -1.0)
	_play("death", true)
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	await get_tree().create_timer(0.6).timeout
	queue_free()

# --- 攻击 ---
## 帧3：生成灯焰横扫剑光（自身带一次性 Area2D 命中判定）
func _spawn_slash() -> void:
	_slash_spawned = true
	SfxManager.play("lamp_shroom_slash", global_position, 1.0, -3.0)
	var slash: Area2D = SLASH_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(slash)
	slash.global_position = global_position + Vector2(_facing * 6.0, 8.0)
	slash.call("setup", slash.global_position, slash_damage, _facing > 0.0, self)

## 回身杖砸判定（只在 BACK_SWING 帧3 开启；每个目标一次杖砸只结算一次）
func _on_attack_body_entered(body: Node) -> void:
	if state != State.BACK_SWING or _back_phase != 1 or not _alive:
		return
	if not body.has_method("receive_enemy_hit") and not body.has_method("take_damage"):
		return
	if body in _hit_bodies:
		return
	_hit_bodies.append(body)
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", slam_damage, self)
	elif body.has_method("take_damage"):
		body.call("take_damage", slam_damage)

func _set_attack_box(on: bool) -> void:
	if attack_box != null:
		attack_box.set_deferred("monitoring", on)

func _apply_attack_box_facing() -> void:
	attack_box.position = Vector2(_facing * 30.0, -16.0)

# --- 工具 ---
func _face_towards(p: Node2D) -> void:
	if p == null:
		return
	var dir := signf(p.global_position.x - global_position.x)
	if dir != 0.0:
		_facing = dir
		_sprite_facing = dir
		sprite.flip_h = _sprite_facing > 0.0

func _has_floor_ahead(dir: float) -> bool:
	return EnemySlope.has_floor_ahead(self, dir, EDGE_PROBE_X, FOOT_OFFSET, FLOOR_MASK)

func _nearest_player() -> Node2D:
	# 玩家1与火狐灵宠（玩家2）都在 players 组，谁最近就选谁
	var best: Node2D = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("players"):
		if not n is Node2D:
			continue
		var d := global_position.distance_to((n as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = n
	if best != null:
		return best
	var main := get_tree().root.find_child("Player", true, false)
	if main is Node2D:
		return main
	return null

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

func _foot_y(body: Node2D) -> float:
	var r := _body_rect(body)
	return r.position.y + r.size.y

func _self_foot_y() -> float:
	return global_position.y + FOOT_OFFSET

# --- 帧动画（AnimatedSprite2D 当画布，脚本手动控帧 + 48px 归一）---
func _play(anim: String, restart := false) -> void:
	if not FRAMES.has_animation(anim):
		return
	if anim == _anim and not restart:
		return
	_anim = anim
	_anim_frame = 0
	_anim_t = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

func _set_frame_index(idx: int) -> void:
	if idx < 0 or idx >= FRAMES.get_frame_count(_anim):
		return
	_anim_frame = idx
	_apply_frame()

## 每帧 region 高度不同：按该状态统一比例缩放，并把内容底边压到脚底。
## IDLE 再叠一点伞盖呼吸（scale.y）与灯笼轻摆（position.x）。
func _apply_frame() -> void:
	if _anim == "":
		return
	var tex := FRAMES.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex == null:
		return
	sprite.frame = _anim_frame
	var h := tex.region.size.y
	var s := float(STATE_SCALE.get(_anim, 0.17))
	var breath := 1.0
	var sway := 0.0
	if _anim == "idle":
		breath = 1.0 + 0.025 * sin(_sway_t * 2.8)
		sway = sin(_sway_t * 1.7) * 1.2
	sprite.scale = Vector2(s, s * breath)
	sprite.offset = Vector2.ZERO
	sprite.position.x = sway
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
	var step := 1.0 / fps
	_anim_t += delta
	while _anim_t >= step:
		_anim_t -= step
		if _anim_frame + 1 >= count:
			if not loop:
				_anim_frame = count - 1
				_apply_frame()
				return
			_anim_frame = 0
		else:
			_anim_frame += 1
		_apply_frame()

## 入画门控：从屏外走入的敌人首次进入相机视野后才允许起手攻击，入画后永久解除（见 EnemyEngagement）。
func _can_attack() -> bool:
	if not _engaged and EnemyEngagement.is_in_camera_view(self):
		_engaged = true
	return _engaged


## 供测试 HUD 显示行为状态
func get_behavior_name() -> String:
	match state:
		State.CHASE:
			return "追击"
		State.WINDUP:
			return "灯焰前摇"
		State.ATTACK:
			return "灯焰横扫"
		State.RECOVER:
			return "收招"
		State.BACK_SWING:
			return "回身杖砸"
		State.RETURN:
			return "返回出生点"
		State.HURT:
			return "受击"
		State.DEATH:
			return "死亡"
		_:
			return "待机"
