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
@export var move_speed: float = 30.0     # 朝玩家靠近的速度
@export var patrol_speed: float = 18.0   # 玩家不在同一平台时的巡逻速度（左右走）
@export var patrol_pause: float = 0.6    # 到边界/撞墙折返前的停顿
@export var aggro_range: float = 800.0   # 玩家在这个范围内就一直追
@export var stop_distance: float = 50.0    # 贴脸这个距离才停
@export var gravity: float = 980.0
# 注：孢子菇不做接触伤害——玩家撞上去只是被挡住（本体在 layer 2，玩家撞得到），要从上方跳过去

# --- 平台边缘保护：前方没有地面就停下，绝不走出平台掉进坑/尖刺 ---
const EDGE_PROBE_X := 30.0   # 探测点在前方多远（碰撞体半宽 24 + 6）
const EDGE_PROBE_DOWN := 20.0  # 从脚底上方 2px 往下探多深（别探太深，否则会打到下一层地面）
const FLOOR_MASK := 3        # 地形 layer 2（兼容 layer 1 的旧地形），结果再按 StaticBody2D 过滤
const PLATFORM_TOLERANCE := 16.0  # 玩家脚底与蘑菇脚底高度差在这个范围内算"同一平台"
# --- 防"左右横跳"（坡↔平地交界/玩家静止时）---
const CHASE_HEIGHT_RANGE := 160.0   # 玩家跳起(约60px)或站在斜坡上时脚底高差也能追，不再要求脚底齐平
const CHASE_KEEP_TOLERANCE := 200.0  # 已进入追击后的滞回范围：跳起/上坡瞬间不脱追
const FLAT_SLOPE_ANGLE := 0.22       # 约 12.6° 以内视为平地：陡坡只走不打，缓坡/平地才开火
const FACE_DEADZONE := 8.0          # 玩家与自身 x 差小于这个值时保持原朝向，杜绝 dx≈0 抖动导致每帧翻面
const EDGE_CONFIRM_FRAMES := 3      # 连续几帧"前方无地面"才折返：瓦片接缝/坡脚凸角的单帧误报不算
const WALL_CONFIRM_FRAMES := 10     # 单纯撞墙（有地面）要连续这么多帧才折返，避免坡脚磕一下就掉头
const CHASE_CONFIRM_FRAMES := 8     # 巡逻↔追击切换也需连续确认，避免坡上脚底高度渐变时来回切模式
const TARGET_SWITCH_HYSTERESIS := 40.0  # 目标滞回：新目标要比当前目标近这么多才切换，避免玩家/苔藓团子间反复横跳
# 本体碰撞尺寸（对应 spore_enemy.tscn 的 CollisionShape2D：48x48）
# 脚底规则和玩家保持一致：碰撞体居中放在节点原点，脚底 = 节点 y + 半高
#   （玩家是 18x40 居中 → 脚底 = 节点 y+20；蘑菇 48x48 居中 → 脚底 = 节点 y+24）
const BODY_HALF_W := 24.0
const BODY_HEIGHT := 48.0
const FOOT_OFFSET := 24.0   # 脚底相对节点原点的偏移（= BODY_HEIGHT / 2）
const SPRITE_SINK := 4.0    # 精灵下压量：贴住可视草地上边缘（碰撞顶面比草地高约 4px）
# 子弹发射高度：美术帧里两只橙色眼睛在帧内 y≈65（帧高 85~96），按
# sprite.position.y=FOOT_OFFSET−h/2*0.43+SPRITE_SINK 换算到节点坐标约 +16（脚底 +24），
# 即眼睛齐平；旧值 -7 在菌盖顶部，明显偏高。
const BULLET_EYE_OFFSET := 16.0
# 注意：本体 collision_layer 保持 0，不进 layer 2。
#   1) 玩家的攻击遮挡射线用 collision_mask=2，蘑菇在 layer 2 会把对自己的攻击全判成"被挡住"；
#   2) 孢子弹 collision_mask=3 含 layer 2，生成在蘑菇体内会立刻命中自己而消失。
# 所以"玩家不能穿过"改用下面的 _block_player() 推开实现。

# --- 贴图（美术整张 sheet，帧用 AtlasTexture 取 region，见 spore_frames.tres）---
# 动画：idle 4 / walk 7 / attack 3（射击第 1、2、4 幅，第 3 幅自带子弹不用） / hurt 2 / death 4
const FRAMES := preload("res://scenes/enemies/spore_frames.tres")

const BULLET_SCENE := preload("res://scenes/combat/spore_bullet.tscn")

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
var _facing: float = 1.0   # 当前朝向（= 移动方向），子弹就往这边发射
var _edge_confirm: int = 0   # 连续"前方无地面"帧数（单帧误报不折返）
var _wall_confirm: int = 0   # 连续"撞墙但仍有地面"帧数
var _chase_want: bool = false      # 当前判定的候选模式
var _chase_confirm: int = 0        # 候选模式连续保持的帧数
var _engaged: bool = false         # 是否已进入相机画面（入画后才允许起手攻击）
var _target: Node2D = null         # 当前锁定目标（玩家1 / 苔藓团子玩家2），带滞回避免来回切

const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

func _ready() -> void:
	hp = max_hp
	_home_pos = global_position
	add_to_group("enemies")
	add_to_group("attack_targets")
	_refresh_sprite()
	# 头顶血条（与 Boss 血条同款，宽度随本体尺寸：48 宽体 → 56px）
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(56.0, FOOT_OFFSET)
	add_child(bar)

func _physics_process(delta: float) -> void:
	# 帧动画由脚本自己推进；死亡动画也要播，所以放在 _alive 判断之前
	_advance_anim(delta)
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
	var d := INF
	if p != null:
		d = global_position.distance_to(p.global_position)
	_update_chase_state(p, d)

	var moving := false  # 移动意图：走路动画按它判定，不依赖 move_and_slide 后可能被清零的 velocity.x
	if _turn_timer > 0.0:
		# 折返转身的停顿
		_turn_timer -= delta
		velocity.x = 0.0
	elif _chasing:
		# 追击：按"水平"距离判断是否到位（旧版用 3D 距离，玩家在上下层时永远停不下来，
		# 会绕着玩家的 x 反复左右冲）。朝向加死区，dx≈0 的浮点抖动不再每帧翻面。
		var dx := p.global_position.x - global_position.x
		if absf(dx) > FACE_DEADZONE:
			_facing = signf(dx)
		sprite.flip_h = _facing < 0.0
		moving = absf(dx) > stop_distance and _has_floor_ahead(_facing)
		velocity.x = _facing * move_speed if moving else 0.0
	else:
		# 不在同一平面（玩家在另一层）：朝玩家 x 靠拢，到玩家附近后再来回走，
		# 而不是在出生点原地打转（需求：一旦出现就追随玩家方向移动）。
		_patrol_dir = EnemySlope.patrol_dir_toward(
			self, p, _patrol_dir, FOOT_OFFSET, FLOOR_MASK, EDGE_PROBE_X)
		# 巡逻：连续多帧确认才折返。瓦片接缝细缝、坡脚凸角会让某 1 帧的探测/撞墙
		# 短暂异常，单帧就掉头会造成"在交界处频繁左右转向"。
		var no_floor := not _has_floor_ahead(_patrol_dir)
		var wall_block := is_on_wall() and signf(get_wall_normal().x) == -_patrol_dir
		_edge_confirm = _edge_confirm + 1 if no_floor else 0
		_wall_confirm = _wall_confirm + 1 if (wall_block and not no_floor) else 0
		if _edge_confirm >= EDGE_CONFIRM_FRAMES or _wall_confirm >= WALL_CONFIRM_FRAMES:
			_patrol_dir = -_patrol_dir
			_edge_confirm = 0
			_wall_confirm = 0
			_turn_timer = patrol_pause
			velocity.x = 0.0
		else:
			moving = true
			velocity.x = EnemySlope.patrol_velocity(self, delta, _patrol_dir, patrol_speed)
		_facing = _patrol_dir
		sprite.flip_h = _facing < 0.0

	match state:
		State.IDLE:
			_state_timer += delta
			# 斜坡上只移动不开火；下了坡、根节点转回水平才进入蓄力
			if p != null and _chasing and _on_flat_ground() and _can_attack():
				var d2 := global_position.distance_to(p.global_position)
				if d2 <= detect_range and _cooldown_left <= 0.0:
					_enter_windup()
		State.WINDUP:
			_state_timer += delta
			if _state_timer >= windup_time:
				if _chasing and _on_flat_ground():
					_fire_bullet()
					_enter_recover()
				else:
					# 蓄力途中走上斜坡：取消这次射击，等到了平地再重新起手
					_enter_idle()
		State.RECOVER:
			_state_timer += delta
			if _state_timer >= recover_time:
				_enter_idle()
		State.HURT:
			pass

	# 根缚定身：压制主动水平移动（巡逻/追击/冲锋不再横冲）。
	# 放在 move_and_slide() 之前、且在所有速度写入之后，
	# 这样重力与竖直速度不受影响——空中的敌人中招后仍会正常落地。
	EnemyRoot.clamp_movement(self)

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

	# 身体挡人：玩家撞上来会被挤回（不掉血），想过去只能跳
	_block_player(p)

	# 动画：走动时一律播 walk（7 帧循环），停下来才播 idle / 定格攻击姿态。
	# 旧版只要进入 WINDUP/RECOVER 就一直定格攻击帧，导致"边走边滑"且几乎看不到走路帧。
	if state == State.IDLE:
		_play("walk" if moving else "idle")
	elif state == State.WINDUP or state == State.RECOVER:
		if moving:
			_play("walk")
		elif _anim != "attack":
			# 从走路切回站定射击：恢复起手/发射姿态（后摇的 0.12s 切帧计时器照常生效）
			_show_frame("attack", 0 if state == State.WINDUP else 1)

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 只压制水平速度：重力、落地判定、受伤与死亡流程都照常，空中的敌人中招后仍会落地。
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)


## 玩家/灵宠/其他伤害统一入口（enemy-rules.md §12.1 接口约定）
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	SfxManager.play("spore_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	_enter_hurt()

## 玩家攻击判定（Area2D 命中一次后由玩家侧关闭，这里只负责扣血）
func _enter_hurt() -> void:
	state = State.HURT
	_state_timer = 0.0
	_play("hurt", true)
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
	# 前摇：射击第 1 幅（起手）
	_show_frame("attack", 0)
	print("[孢子菇 %s] 射击：前摇(第1幅) → 发射(第2幅+子弹) → 后坐(第4幅)" % name)
	# 蓄力发光（可读招前摇）
	sprite.modulate = Color(1.5, 1.4, 0.7)

func _enter_recover() -> void:
	state = State.RECOVER
	_state_timer = 0.0
	_cooldown_left = attack_cooldown
	sprite.modulate = Color.WHITE
	# 先保持"射击第 2 幅 + 真实子弹"的发射姿态一小会儿，再切第 4 幅（后坐）
	_show_frame("attack", 1)
	var t := get_tree().create_timer(0.12)
	t.timeout.connect(func():
		if _alive and state == State.RECOVER:
			_show_frame("attack", 2)
	)

func _fire_bullet() -> void:
	var p := _nearest_player()
	if p == null:
		_enter_idle()
		return
	var bullet: Area2D = BULLET_SCENE.instantiate()
	# 刺猬时间反伤来源：写入发射者，命中时由玩家侧结算（add_child 前写入）
	bullet.set("damage_source", self)
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(bullet)
	# 从眼睛齐平处发射：节点局部 (0, +16) 对应美术帧里的橙色眼睛。
	# 用 to_global 让发射点在坡上也随身体一起转，始终贴着眼睛。
	bullet.global_position = to_global(Vector2(0.0, BULLET_EYE_OFFSET))
	# 水平发射，不随玩家高度斜射。
	# 方向 = 自己当前的朝向/移动方向（追击时朝玩家，巡逻时朝自己走的那边），
	# 不再按玩家位置临时算，避免贴脸或转身瞬间出现反向发射。
	var dir_x := signf(_facing)
	if is_zero_approx(dir_x):
		dir_x = 1.0
	bullet.setup(bullet_damage, bullet_speed, bullet_life, Vector2(dir_x, 0.0))
	SfxManager.play("spore_shoot", global_position, 1.0, -4.0)

func _die() -> void:
	_alive = false
	state = State.DEATH
	body_collision.set_deferred("disabled", true)
	SfxManager.play("spore_death", global_position, 1.0, -1.0)
	# 播放死亡帧序列
	_play_death_frames()

func _play_death_frames() -> void:
	_play("death", true)
	# 0.15s 后发掉落通知（enemy-rules.md §4.3）
	var drop_timer := get_tree().create_timer(0.15)
	drop_timer.timeout.connect(func():
		# 掉落位置按脚底给（和玩家/掉落生成器的对齐规则一致）
		drop_requested.emit(DROP_TABLE_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	# 死亡 4 帧 @8fps = 0.5s，播完再销毁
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

# --- 帧动画（AnimatedSprite2D 只当画布用，播放由脚本控制）---

## 从头播放某个动画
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

## 停在某个动画的指定帧（用于前摇/发射/后坐这种定格姿态）
func _show_frame(anim: String, idx: int) -> void:
	if not FRAMES.has_animation(anim):
		return
	_anim = anim
	_anim_frame = idx
	_anim_time = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

## 设帧并把该帧内容底边压到脚底（帧高不一致也不会上下跳）
func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var tex := FRAMES.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex == null:
		return
	var h := tex.region.size.y
	# 用 position 不用 offset：AnimatedSprite2D 的 offset 会被节点自身的 scale 再缩一次，
	# 结果脚底整体上飘、看着悬空。position 在父节点坐标系，不受自身 scale 影响，底边能真正落在脚底。
	sprite.offset = Vector2.ZERO
	# SPRITE_SINK：碰撞顶面比可视草地上边缘高约 4px，精灵整体下压贴住草地
	sprite.position.y = FOOT_OFFSET - h * 0.5 * sprite.scale.y + SPRITE_SINK

## 按 SpriteFrames 里配的 fps / loop 推进帧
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

## 前方 dir 方向一小段距离内是否还有地面（用于平台边缘保护）
## 斜坡感知的前方地面探测（交给 EnemySlope 统一处理，避免把坡面误判成断崖）
func _has_floor_ahead(dir: float) -> bool:
	return EnemySlope.has_floor_ahead(self, dir, EDGE_PROBE_X, FOOT_OFFSET, FLOOR_MASK)

## 是否站在平地：根节点已由 EnemySlope.align 转到坡角，角度接近 0 且着地才算平地
func _on_flat_ground() -> bool:
	return is_on_floor() and absf(rotation) <= FLAT_SLOPE_ANGLE

## 是否进入"追击"：玩家在仇恨范围内且高度差够得着就追；玩家掉到很远的下层才回巡逻
## 坡↔平地交界处脚底高度会缓慢渐变，dy 在阈值附近抖动时会每帧切换模式 → 左右横跳。
## 所以模式切换必须连续 CHASE_CONFIRM_FRAMES 帧成立才生效。
func _update_chase_state(p: Node2D, d: float) -> void:
	var want := false
	# 玩家/灵宠在另一层平台：只待机巡逻、边界折返，不追也不进入攻击状态
	if p != null and d <= aggro_range and EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
		var dy := _foot_y(p) - _self_foot_y()  # 玩家脚底 相对 蘑菇脚底
		if _chasing:
			# 已经追着：滞回范围比进入阈值宽，玩家跳起来/下坡仍保持追击
			want = dy <= CHASE_KEEP_TOLERANCE
		else:
			# 玩家进入追击范围且高度差够得着就追（跳跃/斜坡不再被当成"不同平台"）
			want = absf(dy) <= CHASE_HEIGHT_RANGE
	if want != _chase_want:
		_chase_want = want
		_chase_confirm = 0
	else:
		_chase_confirm += 1
	if _chase_confirm >= CHASE_CONFIRM_FRAMES and _chasing != want:
		var was_chasing := _chasing
		_chasing = want
		# 行为切换打日志，方便用 godot-mcp 的 get_debug_output 监测
		print("[孢子菇 %s] %s -> %s（玩家脚底 %.0f / 蘑菇脚底 %.0f）" % [
			name,
			"追击" if was_chasing else "巡逻",
			"追击" if _chasing else "巡逻",
			_foot_y(p) if p != null else -1.0,
			_self_foot_y(),
		])

## 取角色的身体矩形（世界坐标，底边＝脚底）；取不到就按 18x40 兜底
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

## 自己的脚底世界 y（和玩家一样的规则：碰撞体居中，脚底 = 节点 y + FOOT_OFFSET）
func _self_foot_y() -> float:
	return global_position.y + FOOT_OFFSET

## 取角色脚底的世界 y
func _foot_y(body: Node2D) -> float:
	var r := _body_rect(body)
	return r.position.y + r.size.y

## 玩家不能穿过蘑菇：不做接触伤害，但身体重叠时把玩家挤回自己这一侧，要过去只能跳
func _block_player(p: Node2D) -> void:
	if p == null or not _alive:
		return
	# 身体矩形：碰撞体居中，脚底 = 节点 y + FOOT_OFFSET
	var mine := Rect2(global_position.x - BODY_HALF_W, _self_foot_y() - BODY_HEIGHT, BODY_HALF_W * 2.0, BODY_HEIGHT)
	var pr := _body_rect(p)
	if not pr.intersects(mine):
		return
	# 玩家整个在蘑菇头顶上方（跳过去了 / 正踩着），不挡
	if pr.position.y + pr.size.y <= mine.position.y + 2.0:
		return
	var dx := p.global_position.x - global_position.x
	var dir := signf(dx)
	if is_zero_approx(dir):
		dir = 1.0
	p.global_position.x = global_position.x + dir * (BODY_HALF_W + pr.size.x * 0.5)
	if p is CharacterBody2D and signf((p as CharacterBody2D).velocity.x) == -dir:
		(p as CharacterBody2D).velocity.x = 0.0

## 供测试 HUD 显示行为状态
func get_behavior_name() -> String:
	return "追击" if _chasing else "巡逻"

## 入画门控：从屏外走入的敌人首次进入相机视野后才允许起手攻击，入画后永久解除（见 EnemyEngagement）。
func _can_attack() -> bool:
	if not _engaged and EnemyEngagement.is_in_camera_view(self):
		_engaged = true
	return _engaged


func _nearest_player() -> Node2D:
	# 组里既有正式玩家1，也有苔藓团子玩家2（MossPlayer2 也 add_to_group("players")）。
	# 两者都是可受伤目标：孢子菇应主动追击并攻击离得更近的那个（含苔藓团子），
	# 而不是始终只认正式玩家。为避免两人距离接近时追击方向反复横跳，
	# 加 TARGET_SWITCH_HYSTERESIS 滞回：新目标需明显更近才切换。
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
	# 当前目标仍有效且没有明显更近者时保持锁定，避免临界距离来回翻面
	if is_instance_valid(_target) and _target.is_inside_tree():
		var cur_d := global_position.distance_to(_target.global_position)
		if cur_d <= best_d + TARGET_SWITCH_HYSTERESIS:
			return _target
	_target = best
	return best
