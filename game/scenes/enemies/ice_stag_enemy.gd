class_name IceStagEnemy
extends CharacterBody2D
## 霜角鹿 `ice_stag`（冰雪遗迹 §3.4）：地面直线冲锋型小怪。
## 画布 48×48、生命 45、冲锋 20 / 接触 10、同屏 2–3；只沿地面平台移动，不跳平台。
##
## 动画：idle 4 / walk 6 / attack 4（帧0=低头刨雪前摇，帧1-2=冲锋，帧3=急停后摇）
##       / hurt 2 / death 4，五张独立素材图；各状态按视觉体量（轮廓面积）分别缩放，
##       体型统一到和走路一样大，再逐帧把蹄底压到地面线上。
##
## 状态机：IDLE(巡逻待机) → WALK(发现玩家后沿地面靠近对位；冷却期小范围走位)
##   → WINDUP(attack 帧0 低头刨雪 0.45s，身体微起伏/摆动，锁方向，不移动、可被受击打断)
##   → CHARGE(attack 帧1-2 直线猛冲，ChargeHitbox 只此时开、命中一次即关；
##            沿途身后留荆棘地刺(27帧动画)，踩到造成 5 伤、无减速)
##   → RECOVER(attack 帧3 急停回头 0.6s，不开判定) → 冷却 3s(walk/idle 走位) → 重复。
## 优先级：hurt 可打断前摇/冲锋（本次冲锋不放出）> death 屏蔽一切 > attack > walk > idle。
## 受击 0.3s 闪烁硬直（锤击 20 伤额外 +0.25s），单次攻击只结算一次；受击结束回 walk/idle。
## 死亡：关碰撞/判定，death 4 帧单次；0.15s 后发 drop_requested(drop_stag_ice_01) / died。
## 群体：pack_delay 让同屏 2–3 只错峰出手，不同时贴脸（集成场景设 0 / 0.2 / 0.4s）。

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "ice_stag"
const DROP_TABLE_ID := "drop_stag_ice_01"

# --- 数值 ---
@export var max_hp: int = 45
@export var touch_damage: int = 5
@export var charge_damage: int = 10
@export var windup_time: float = 0.45        # 低头刨雪预警（前摇，缩短且身体微动）
@export var charge_speed: float = 250.0      # 直线冲锋速度
@export var charge_distance: float = 230.0   # 一次冲锋最多冲多远
@export var charge_max_time: float = 1.4     # 冲锋兜底时长
@export var thorn_step: float = 42.0         # 荆棘地刺分段长度：每跑过这么远铺一块，总长不超过实际冲锋距离
@export var recover_time: float = 0.6        # 急停后摇
@export var attack_cooldown: float = 3.0     # 后摇结束后的冷却
@export var hurt_stun: float = 0.3           # 受击硬直
@export var hammer_extra_stun: float = 0.25  # 锤击（伤害≥20）额外硬直
@export var detect_range: float = 190.0      # 进这个距离就低头预警
@export var aggro_range: float = 800.0       # 超过这个距离回巡逻
@export var chase_speed: float = 60.0        # 发现后沿地面靠近对位
@export var patrol_speed: float = 26.0
@export var patrol_pause: float = 0.6
@export var pack_delay: float = 0.0          # 群体错峰：本只首次出手前的额外等待
@export var gravity: float = 980.0

# --- 本体（48×48，脚底 = 节点 y + 24）---
const BODY_HALF_W := 24.0
const BODY_HEIGHT := 48.0
const FOOT_OFFSET := 24.0
# 精灵下压量：贴住可视草地上边缘（碰撞底比草地高约 4px），所以下压 4px。
# 贴地直接对齐"墨迹底边"（逐帧算，见 _ground_y），不再有素材留白的额外补偿。
const SPRITE_SINK := 4.0
# 各状态按"视觉体量"归一（轮廓面积），让待机/攻击/受击/死亡的鹿看起来和走路一样大。
# 归一基准 = walk 第 0 帧的墨迹面积（62603 源像素）→ 显示面积约 1027px²。
# 各状态第 0 帧墨迹面积（源像素，测量自 ice_stag_*_spritesheet.png）：
#   walk 62603 / idle 109244 / attack 87760 / hurt 212464 / death 92447
# 为什么必须按状态分别缩放：素材本身各状态的鹿画得大小不同（idle/attack/hurt/death
# 的躯干比走路粗 29%~35%、面积大 38%~240%），只统一画布高只能对齐画布、没对齐体型，
# 于是"攻击时看起来突然变大一号"。面积归一后各状态躯干粗细只差 5%。
const STATE_SCALE := {
	"idle": 0.0970, "walk": 0.1281, "attack": 0.1082, "hurt": 0.0695, "death": 0.1054
}
# 各状态 region 高度（= ice_stag_frames.tres 里该状态所有帧共用的 region 高度，源像素）。
const FRAME_H := {
	"idle": 556.0, "walk": 406.0, "attack": 409.0, "hurt": 725.0, "death": 482.0
}
# 每帧 region 内的底部留白（源像素，region 底边到墨迹底边的距离）。
# region 是"内容垂直居中"切出来的，同状态各帧留白不同（death 逐帧 5→93），
# 贴地要按每帧自己的留白换算，否则脚底忽上忽下（死亡帧曾整只悬空 5px）。
# 留白取"可靠底边"：忽略 1~3px 的尖刺（鹿角/尾尖），只认宽度 ≥6px 的蹄底。
const FRAME_BOTTOM_PAD := {
	"idle": [10, 10, 5, 12],
	"walk": [5, 9, 6, 22, 9, 8],
	"attack": [16, 5, 23, 11],
	"hurt": [5, 72],
	"death": [5, 31, 67, 93],
}
const EDGE_PROBE_X := 30.0
const EDGE_PROBE_DOWN := 20.0
const FLOOR_MASK := 2 # 只打地形层：兼容 StaticBody2D 与 new_forest 的 TileMapLayer，避免误判断崖
const PLATFORM_TOLERANCE := 16.0
const CHASE_HEIGHT_RANGE := 160.0   # 玩家跳起或站在斜坡上也要追
const CHASE_KEEP_HEIGHT := 200.0    # 已追击的滞回范围

const ICE_SCENE := preload("res://scenes/combat/ice_stag_icefloor.tscn")
const FRAMES := preload("res://scenes/enemies/ice_stag_frames.tres")
const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

enum State { IDLE, WALK, WINDUP, CHARGE, RECOVER, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var charge_box: Area2D = $ChargeHitbox

var hp: int = max_hp
var state: State = State.IDLE
var _state_timer: float = 0.0
var _cooldown_left: float = 0.0
var _hurt_guard: float = 0.0
var _alive: bool = true
var _chasing: bool = false
var _patrol_dir: float = 1.0
var _facing: float = 1.0
var _engaged: bool = false # 是否已进入相机画面（入画后才允许起手攻击）
var _turn_timer: float = 0.0
var _charge_start_x: float = 0.0
var _charge_hit_bodies: Array[Node] = []
var _thorn_spawned: int = 0           # 本次冲锋已铺地刺段数（每段 thorn_step，按实际位移推进）
var _anim: String = ""
var _anim_frame: int = 0
var _anim_time: float = 0.0

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	charge_box.body_entered.connect(_on_charge_body_entered)
	_set_charge_hitbox(false)
	_play("idle")
	# 群体错峰：给本只一个错峰量，避免 2–3 只同时贴脸冲锋
	_cooldown_left = pack_delay
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(56.0, FOOT_OFFSET)
	add_child(bar)

func _physics_process(delta: float) -> void:
	if state == State.DEATH:
		_advance_anim(delta)   # 死亡帧仍要播完
		return
	if not _alive:
		return
	if _cooldown_left > 0.0:
		_cooldown_left -= delta
	if _hurt_guard > 0.0:
		_hurt_guard -= delta

	# 重力：站地面不额外加速；不跳平台，遇到断崖/墙就收住
	if not is_on_floor():
		velocity.y += gravity * delta
	else:
		velocity.y = 0.0

	var p := _nearest_player()
	var d := INF
	if p != null:
		d = global_position.distance_to(p.global_position)
	_update_chase_state(p, d)

	# --- 水平移动 ---
	match state:
		State.IDLE:
			if _turn_timer > 0.0:
				_turn_timer -= delta
				velocity.x = 0.0
			elif _chasing and p != null:
				var want_dir := signf(p.global_position.x - global_position.x)
				if want_dir != 0.0:
					_facing = want_dir
				# 玩家还远就走近，进了 detect_range 站住等冲锋
				if d > detect_range and _has_floor_ahead(want_dir):
					velocity.x = want_dir * chase_speed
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
		State.WALK:
			# 冷却期小范围走位：朝玩家慢慢靠近，但不过度贴脸，不跳平台
			if p != null and _has_floor_ahead(_facing) and d > 70.0:
				velocity.x = _facing * chase_speed * 0.6
			else:
				velocity.x = 0.0
		State.CHARGE:
			# 锁定方向直线猛冲，冲锋中不再拐弯
			velocity.x = _facing * charge_speed
		_:
			# 前摇/后摇/受击：站定
			velocity.x = 0.0
	sprite.flip_h = _facing < 0.0

	# --- 状态推进 ---
	match state:
		State.IDLE:
			_state_timer += delta
			if _chasing and p != null and _cooldown_left <= 0.0 and is_on_floor() \
					and absf(p.global_position.x - global_position.x) <= detect_range:
				_enter_walk()
		State.WALK:
			_state_timer += delta
			# 目标丢失或已不在同一平台：退回待机，不在 WALK 原地踏步。
			if not _chasing or p == null:
				_enter_idle()
			elif _cooldown_left <= 0.0 and is_on_floor() \
					and absf(p.global_position.x - global_position.x) <= detect_range:
				_enter_windup(p)
			elif absf(velocity.x) <= 0.1 and _state_timer >= 0.2:
				# 贴脸或前方受阻：冷却期改为待机，不原地踏步；冷却结束后仍会重新发起攻击。
				_enter_idle()
		State.WINDUP:
			_state_timer += delta
			# 低头刨雪：保持帧0但身体小幅起伏/摆动，不再一帧定死
			# 微动基准用 attack 帧0 的贴地位置，保证刨雪时脚底同样与行走齐平
			sprite.position.x = sin(_state_timer * 20.0) * 0.6
			sprite.position.y = _ground_y("attack", 0) + sin(_state_timer * 28.0) * 0.8
			sprite.rotation_degrees = sin(_state_timer * 22.0) * 0.4
			if _state_timer >= windup_time:
				_start_charge()
		State.CHARGE:
			_state_timer += delta
			_show_frame("attack", 1 if fmod(_state_timer, 0.3) < 0.15 else 2)
			# 按「实际跑过的距离」分段铺荆棘地刺：每跑过 thorn_step 铺一段、各自贴地，
			# 总覆盖长度 = 已铺段数×thorn_step ≤ 实际位移，不超出冲锋距离、彼此不重叠。
			var travelled := absf(global_position.x - _charge_start_x)
			while (_thorn_spawned + 1) * thorn_step <= travelled \
					and (_thorn_spawned + 1) * thorn_step <= charge_distance:
				# 第 n 段覆盖 [起点+n*step, 起点+(n+1)*step]，中心放在中点，首尾不超出跑过距离
				_spawn_ice(_charge_start_x + _facing * ((_thorn_spawned + 0.5) * thorn_step))
				_thorn_spawned += 1
			if absf(global_position.x - _charge_start_x) >= charge_distance \
					or _state_timer >= charge_max_time or _blocked_ahead():
				_enter_recover()
		State.RECOVER:
			_state_timer += delta
			if _state_timer >= recover_time:
				# 每轮都叠加 pack_delay，群体（2–3只）始终保持 0.6–0.8s 错峰
				_cooldown_left = attack_cooldown + pack_delay
				_enter_walk()
		State.HURT:
			pass

	# 根缚定身：压制主动水平移动（巡逻/追击/冲锋不再横冲）。
	# 放在 move_and_slide() 之前、且在所有速度写入之后，
	# 这样重力与竖直速度不受影响——空中的敌人中招后仍会正常落地。
	EnemyRoot.clamp_movement(self)

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

	# 贴身接触伤害：冲锋期间只认冲锋判定，避免 5 和 10 叠在一起
	if state != State.CHARGE:
		_check_touch_damage(p)

	if state == State.IDLE:
		var moving := absf(velocity.x) > 0.1
		_play("walk" if moving else "idle")
	elif state == State.WALK:
		# 静止时播待机帧，只有真正在走才播 walk，避免原地踏步
		_play("walk" if absf(velocity.x) > 0.1 else "idle")
	if state != State.WINDUP:
		_advance_anim(delta)

# --- 状态切换 ---
func _enter_idle() -> void:
	state = State.IDLE
	_state_timer = 0.0
	velocity.x = 0.0
	_play("idle")

func _enter_walk() -> void:
	state = State.WALK
	_state_timer = 0.0
	_face_nearest()
	_play("walk")
	print("[霜角鹿 %s] 地面靠近对位（walk）" % name)

func _enter_windup(p: Node2D) -> void:
	if not _can_attack():
		return
	state = State.WINDUP
	_state_timer = 0.0
	velocity.x = 0.0
	var dir := signf(p.global_position.x - global_position.x)
	if dir != 0.0:
		_facing = dir
	SfxManager.play("ice_stag_warn", global_position, 1.0, -5.0)
	_show_frame("attack", 0)
	print("[霜角鹿 %s] 低头刨雪 %.1fs（朝%s，可打断）" % [name, windup_time, "右" if _facing > 0.0 else "左"])

func _start_charge() -> void:
	state = State.CHARGE
	_state_timer = 0.0
	_charge_start_x = global_position.x
	_charge_hit_bodies.clear()
	_thorn_spawned = 0            # 从起点开始按跑过距离逐段铺
	_set_charge_hitbox(true)
	SfxManager.play("ice_stag_charge", global_position, 1.0, -2.0)
	_show_frame("attack", 1)
	print("[霜角鹿 %s] 直线冲锋（%d 伤，朝%s，身后留荆棘地刺5伤）" % [name, charge_damage, "右" if _facing > 0.0 else "左"])

func _enter_recover() -> void:
	state = State.RECOVER
	_state_timer = 0.0
	velocity.x = 0.0
	_set_charge_hitbox(false)
	_facing = -_facing            # 急停回头
	_show_frame("attack", 3)
	print("[霜角鹿 %s] 急停后摇 %.1fs（不开判定）" % [name, recover_time])

func _enter_hurt(extra_stun: float) -> void:
	state = State.HURT
	_state_timer = 0.0
	velocity.x = 0.0
	_set_charge_hitbox(false)
	SfxManager.play("ice_stag_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	_play("hurt", true)
	sprite.modulate = Color(1.3, 0.85, 0.85)
	print("[霜角鹿 %s] 受击，剩余 HP %d（硬直 %.2fs）" % [name, hp, hurt_stun + extra_stun])
	var t := get_tree().create_timer(hurt_stun + extra_stun)
	t.timeout.connect(func():
		if _alive:
			sprite.modulate = Color.WHITE
			_enter_recover_after_hurt()
	)

## 受击结束回 walk/idle：冷却继续走，不立即补冲锋
func _enter_recover_after_hurt() -> void:
	# 关键：必须把 state 切出 HURT。原来只调 _play("walk") 改了动画，
	# state 仍停在 HURT → 状态推进走进 `State.HURT: pass`，既不前进也不再出招，
	# 只剩走路动画在原地播（即"挨打后原地走路不再进攻"的 bug）。
	# 沿用 _cooldown_left 不重置，由 WALK/IDLE 自行决定继续对位还是等冷却后再冲锋。
	if _chasing:
		_enter_walk()
	else:
		_enter_idle()

func _die() -> void:
	_alive = false
	state = State.DEATH
	_set_charge_hitbox(false)
	body_collision.set_deferred("disabled", true)
	velocity = Vector2.ZERO
	sprite.modulate = Color.WHITE
	SfxManager.play("ice_stag_death", global_position, 1.0, -1.0)
	_play("death", true)
	var death_pos := global_position + Vector2(0.0, FOOT_OFFSET)
	print("[霜角鹿 %s] 死亡，0.15s 后走掉落表 %s" % [name, DROP_TABLE_ID])
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, death_pos, ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	await get_tree().create_timer(0.6).timeout
	queue_free()

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 只压制水平速度：重力、落地判定、受伤与死亡流程都照常，空中的敌人中招后仍会落地。
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)


## 玩家伤害统一入口；同一次攻击只结算一次，锤击(≥20)额外打断 0.25s
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive or state == State.DEATH or _hurt_guard > 0.0:
		return
	_hurt_guard = 0.08
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	_enter_hurt(hammer_extra_stun if amount >= 20 else 0.0)

# --- 攻击判定 / 荆棘地刺 ---
func _on_charge_body_entered(body: Node) -> void:
	if not _alive or state != State.CHARGE:
		return
	if not body.has_method("receive_enemy_hit") and not body.has_method("take_damage"):
		return
	# 一次冲锋对同一目标只结算一次；不同目标（玩家1与火狐灵宠）都可被撞中
	if body in _charge_hit_bodies:
		return
	_charge_hit_bodies.append(body)
	# 兼容伤害入口：刺猬时间免伤+等额反伤由玩家侧结算，self=敌人根节点
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", charge_damage, self)
	elif body.has_method("take_damage"):
		body.call("take_damage", charge_damage)
	print("[霜角鹿 %s] 冲锋命中玩家（%d 伤）" % [name, charge_damage])

## 在冲锋路径上的 x 处铺一段荆棘地刺：宽度=thorn_step（缩小且不超跑过距离），
## y 用射线取该点正下方地面顶边（沿坡/平台逐段贴各自地面），只放在玩家/鹿脚踩地平线。
func _spawn_ice(at_x: float) -> void:
	var ice := ICE_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(ice)
	ice.call("setup", thorn_step)
	# 从该 x 上方往下打射线取地形顶边，地形缺失时退回鹿当前脚底高度
	var ground_y := _ground_y_at(at_x)
	ice.global_position = Vector2(at_x, ground_y)

func _ground_y_at(x: float) -> float:
	var space := get_world_2d().direct_space_state
	var from := Vector2(x, global_position.y - 60.0)
	var to := Vector2(x, global_position.y + 400.0)
	var q := PhysicsRayQueryParameters2D.create(from, to, FLOOR_MASK)
	q.collide_with_areas = false
	var hit := space.intersect_ray(q)
	if hit.is_empty() or not hit.has("position"):
		return _self_foot_y()
	return (hit["position"] as Vector2).y

func _set_charge_hitbox(on: bool) -> void:
	charge_box.set_deferred("monitoring", on)

func _check_touch_damage(_p: Node2D) -> void:
	# 贴身接触对判定框内的所有玩家生效（玩家1与火狐灵宠同在 players 组）
	for n in get_tree().get_nodes_in_group("players"):
		if n is Node2D:
			_touch_damage_one(n as Node2D)

func _touch_damage_one(p: Node2D) -> void:
	if p == null or (not p.has_method("receive_enemy_hit") and not p.has_method("take_damage")):
		return
	var mine := Rect2(global_position.x - BODY_HALF_W, _self_foot_y() - BODY_HEIGHT,
			BODY_HALF_W * 2.0, BODY_HEIGHT)
	if not _body_rect(p).intersects(mine):
		return
	if p.has_method("receive_enemy_hit"):
		p.call("receive_enemy_hit", touch_damage, self)
	elif p.has_method("take_damage"):
		p.call("take_damage", touch_damage)

# --- 工具 ---
func _blocked_ahead() -> bool:
	if is_on_wall():
		return true
	return not _has_floor_ahead(_facing)

## 斜坡感知的前方地面探测（交给 EnemySlope 统一处理，避免把坡面误判成断崖）
func _has_floor_ahead(dir: float) -> bool:
	return EnemySlope.has_floor_ahead(self, dir, EDGE_PROBE_X, FOOT_OFFSET, FLOOR_MASK)

func _update_chase_state(p: Node2D, d: float) -> void:
	if p == null or d > aggro_range:
		_chasing = false
		return
	# 玩家/灵宠在另一层平台：只待机巡逻、边界折返，不追也不进入攻击状态
	if not EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
		_chasing = false
		return
	var dy := _foot_y(p) - _self_foot_y()
	if _chasing:
		_chasing = dy <= CHASE_KEEP_HEIGHT
	else:
		_chasing = absf(dy) <= CHASE_HEIGHT_RANGE

func _self_foot_y() -> float:
	return global_position.y + FOOT_OFFSET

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

func _face_nearest() -> void:
	var p := _nearest_player()
	if p == null:
		return
	var dir := signf(p.global_position.x - global_position.x)
	if dir != 0.0:
		_facing = dir

func _nearest_player() -> Node2D:
	var players := get_tree().get_nodes_in_group("players")
	if players.is_empty():
		var n := get_tree().root.find_child("Player", true, false)
		if n is Node2D:
			return n
		return null
	var best: Node2D = null
	var best_d := INF
	for n in players:
		if n is Node2D:
			var dd := global_position.distance_to((n as Node2D).global_position)
			if dd < best_d:
				best_d = dd
				best = n
	return best

# --- 帧动画（脚本控制，按状态缩放体型，逐帧墨迹底边压脚底）---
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

## 定格指定帧：前摇/冲锋段/急停后摇按状态精确取帧
func _show_frame(anim: String, idx: int) -> void:
	if not FRAMES.has_animation(anim):
		return
	_anim = anim
	_anim_frame = idx
	_anim_time = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

## 某帧的"蹄底"位置（sprite 节点的 y）：让该帧墨迹底边落在脚底 + SPRITE_SINK。
## region 是内容垂直居中切出来的，同状态各帧底部留白不同（death 逐帧 5→93px），
## 所以必须按每帧自己的留白换算，否则脚底忽上忽下（死亡帧曾整只悬空 5px）。
func _ground_y(anim: String, frame: int) -> float:
	var s := float(STATE_SCALE.get(anim, 0.1281))
	var h := float(FRAME_H.get(anim, 406.0))
	var pads: Array = FRAME_BOTTOM_PAD.get(anim, [])
	var pad := 0.0
	if frame >= 0 and frame < pads.size():
		pad = float(pads[frame])
	return FOOT_OFFSET + SPRITE_SINK - (h * 0.5 - pad) * s

func _apply_frame() -> void:
	sprite.frame = _anim_frame
	# 各状态按视觉体量（面积）分别缩放，体型和走路一致
	var s := float(STATE_SCALE.get(_anim, 0.1281))
	sprite.scale = Vector2(s, s)
	sprite.offset = Vector2.ZERO
	sprite.position.x = 0.0
	# 蹄底压脚底：墨迹底边落在 FOOT_OFFSET + SPRITE_SINK（草地可见上边缘）
	sprite.position.y = _ground_y(_anim, _anim_frame)
	sprite.rotation_degrees = 0.0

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

## 入画门控：从屏外走入的敌人首次进入相机视野后才允许起手攻击，入画后永久解除（见 EnemyEngagement）。
func _can_attack() -> bool:
	if not _engaged and EnemyEngagement.is_in_camera_view(self):
		_engaged = true
	return _engaged


func get_behavior_name() -> String:
	match state:
		State.WALK:
			return "地面靠近/冷却走位"
		State.WINDUP:
			return "低头刨雪(可打断)"
		State.CHARGE:
			return "冲锋"
		State.RECOVER:
			return "急停后摇"
		State.HURT:
			return "受击"
		State.DEATH:
			return "死亡"
		_:
			if _cooldown_left > 0.0:
				return "巡逻(冷却 %.1fs)" % _cooldown_left
			return "巡逻待机"
