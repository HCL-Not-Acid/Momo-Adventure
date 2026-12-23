class_name SlimeEnemy
extends CharacterBody2D
## 苔牙史莱姆（forest_slime）：地面近战小怪。
## 数值来自 enemy-rules.md §2 / §3.1 / §4 / §5：
##   生命55；接触10；弹跳20；前摇0.45s；落地后摇0.4s；攻击冷却2s；
##   画布 32x32（按需求从 16x16 放大）；帧规格 待机4 / 移动6 / 攻击4 / 受击2 / 死亡4。
##   帧全部取自 assets/sprites/enemies/slime_sheet.png 原图（AtlasTexture 取 region），
##   没有切出任何新图片文件。
## 状态机：IDLE(巡逻/贴人) -> WINDUP(蓄力) -> LEAP(弹跳，攻击帧开判定) -> RECOVER(落地后摇) -> IDLE
##         受击进 HURT（可打断蓄力）；死亡进 DEATH，0.15s 后发 drop_requested 和 died。
##
## 信号约定（enemy-rules.md §12.2 / §8.2）：
##   drop_requested(drop_table_id, 死亡位置, enemy_id, is_boss) -> 掉落生成器
##   died(enemy_id, is_boss)                                    -> 关卡统计

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "forest_slime"
const DROP_TABLE_ID := "drop_slime_forest_01"

# --- 数值（enemy-rules.md §2 / §3.1）---
# 玩家单次攻击 10 → 25 血正好三刀（30 ≥ 25，两刀 20 < 25），前期小怪不要太肉
@export var max_hp: int = 25
@export var touch_damage: int = 10          # 贴身接触伤害
@export var leap_damage: int = 20           # 蓄力跳砸中伤害
@export var windup_time: float = 0.45       # 前摇（小怪要求 ≥0.45s，可读招）
@export var recover_time: float = 0.4       # 落地后摇
@export var attack_cooldown: float = 2.0    # 两次弹跳的间隔
@export var hurt_stun: float = 0.25         # 受击硬直
@export var detect_range: float = 150.0     # 进这个距离就开始蓄力跳
@export var aggro_range: float = 800.0      # 追击范围
@export var move_speed: float = 32.0        # 贴人移动速度
@export var stop_distance: float = 34.0     # 贴到这么近就不再挤过去
@export var patrol_speed: float = 14.0      # 玩家不在同平台时的巡逻速度
@export var patrol_pause: float = 0.6       # 到边界/撞墙折返前的停顿
@export var jump_up: float = 270.0          # 起跳竖直初速（约跳起 37px，比原来矮一半）
@export var jump_forward: float = 110.0     # 起跳水平初速（约跨 60px）
@export var gravity: float = 980.0

# --- 本体尺寸与地形探测 ---
# 脚底规则与玩家 / 孢子菇一致：碰撞体居中，脚底 = 节点 y + 半高（32/2 = 16）
const BODY_HALF_W := 16.0
const BODY_HEIGHT := 32.0
const FOOT_OFFSET := 16.0
# 显示缩放参考：帧内容约 105px 宽 → 0.3 显示成 32px（32x32 画布）
# 实际缩放值在 slime_enemy.tscn 的 Sprite.scale 上（0.3），要改体型只改那里即可
const SPRITE_SCALE := 0.3
const SPRITE_SINK := 4.0    # 精灵下压量：贴住可视草地上边缘（碰撞顶面比草地高约 4px）
# 本体 collision_layer 保持 0：玩家的攻击遮挡射线用 mask=2，敌人进了 layer 2 会把自己
# 的攻击判成"被挡住"；这里靠 _check_touch_damage() 做接触伤害，不靠物理层挡人。
const EDGE_PROBE_X := 20.0
const EDGE_PROBE_DOWN := 20.0
const FLOOR_MASK := 3        # 地形 layer 2（兼容 layer 1 的旧地形）
const PLATFORM_TOLERANCE := 16.0
const CHASE_HEIGHT_RANGE := 160.0   # 玩家跳起或站在斜坡上也要追
const CHASE_KEEP_HEIGHT := 200.0    # 已追击的滞回范围
# --- 防"斜坡交接处不停左右转向"（与孢子菇 spore_enemy.gd 同一套口径）---
# 史莱姆体宽只有 32px，比孢子菇小一半，贴上玩家后 dx 更容易在 0 附近抖动；
# 斜坡↔平地交接处的瓦片接缝/坡脚凸角又会让单帧探测结果误报"前方无地面"。
# 没有这两层去抖时，史莱姆会在交界处每 patrol_pause 秒折返一次，或每帧翻面。
const FACE_DEADZONE := 8.0          # 玩家与自身 x 差小于这个值时保持原朝向，杜绝 dx≈0 抖动导致每帧翻面
const EDGE_CONFIRM_FRAMES := 3      # 连续几帧"前方无地面"才折返：瓦片接缝/坡脚凸角的单帧误报不算
const WALL_CONFIRM_FRAMES := 10     # 单纯撞墙（有地面）要连续这么多帧才折返，避免坡脚磕一下就掉头
const CHASE_CONFIRM_FRAMES := 8     # 巡逻↔追击切换也需连续确认，避免坡上脚底高度渐变时来回切模式

enum State { IDLE, WINDUP, LEAP, RECOVER, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var hit_box: Area2D = $HitBox

var hp: int = 55
var state: State = State.IDLE
var _state_timer: float = 0.0
var _cooldown_left: float = 0.0
var _alive: bool = true
var _chasing: bool = false
var _patrol_dir: float = 1.0
var _facing: float = 1.0
var _turn_timer: float = 0.0
var _edge_confirm: int = 0   # 连续"前方无地面"帧数（单帧误报不折返）
var _wall_confirm: int = 0   # 连续"撞墙但仍有地面"帧数
var _chase_want: bool = false      # 当前判定的候选模式
var _chase_confirm: int = 0        # 候选模式连续保持的帧数
var _engaged: bool = false         # 是否已进入相机画面（入画后才允许起手攻击）
var _leap_hit_done: bool = false
var _anim: String = ""
var _anim_frame: int = 0
var _anim_time: float = 0.0

const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	hit_box.body_entered.connect(_on_hit_body_entered)
	_set_hitbox(false)
	_play("idle")
	# 头顶血条（与 Boss 血条同款，宽度随本体尺寸：32 宽体 → 40px）
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(40.0, FOOT_OFFSET)
	add_child(bar)

func _physics_process(delta: float) -> void:
	if not _alive:
		return
	if _cooldown_left > 0.0:
		_cooldown_left -= delta

	# 重力
	if not is_on_floor():
		velocity.y += gravity * delta
	elif state != State.LEAP:
		velocity.y = 0.0

	var p := _nearest_player()
	var d := INF
	if p != null:
		d = global_position.distance_to(p.global_position)
	_update_chase_state(p, d)

	# --- 水平移动：弹跳中保持惯性，蓄力/后摇/受击站定，其余按追击或巡逻走 ---
	if state == State.LEAP:
		# 弹跳中保持惯性：水平速度在起跳瞬间写入，若此时被根缚定身，
		# 下面的定身压制会把水平速度清零（不再横飞），但竖直速度保留，
		# 史莱姆照样受重力下落、正常落地。
		pass
	elif state == State.WINDUP or state == State.RECOVER or state == State.HURT:
		velocity.x = 0.0
	elif _turn_timer > 0.0:
		_turn_timer -= delta
		velocity.x = 0.0
	elif _chasing and p != null:
		# 追击：按"水平"距离判断是否到位（旧版用 3D 距离，玩家在上下层/斜坡上时永远停不下来，
		# 会绕着玩家的 x 反复左右冲）。朝向加死区，dx≈0 的浮点抖动不再每帧翻面。
		var dx := p.global_position.x - global_position.x
		if absf(dx) > FACE_DEADZONE:
			_facing = signf(dx)
		if absf(dx) > stop_distance and _has_floor_ahead(_facing):
			velocity.x = _facing * move_speed
		else:
			velocity.x = 0.0
	else:
		# 不在同一平面（玩家在另一层）：朝玩家 x 靠拢，到玩家附近后再来回走，
		# 而不是在出生点原地打转（需求：一旦出现就追随玩家方向移动）。
		_patrol_dir = EnemySlope.patrol_dir_toward(
			self, p, _patrol_dir, FOOT_OFFSET, FLOOR_MASK, EDGE_PROBE_X)
		# 巡逻：在自己的平台上左右走，到边缘/撞墙就折返，不主动跳坑。
		# 连续多帧确认才折返：瓦片接缝细缝、坡脚凸角会让某 1 帧的探测/撞墙短暂异常，
		# 单帧就掉头会造成"在坡↔平地交界处频繁左右转向"。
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
			velocity.x = EnemySlope.patrol_velocity(self, delta, _patrol_dir, patrol_speed)
		_facing = _patrol_dir

	sprite.flip_h = _facing < 0.0

	# --- 状态推进 ---
	match state:
		State.IDLE:
			_state_timer += delta
			# 攻击距离按水平距离算：史莱姆是水平跳砸，斜坡上双方脚底高差会让 3D 距离虚高，
			# 用 3D 距离会漏判"已经够得着"（表现为站住不跳）。
			var atk_dx := INF
			if p != null:
				atk_dx = absf(p.global_position.x - global_position.x)
			if _chasing and p != null and atk_dx <= detect_range and _cooldown_left <= 0.0 and is_on_floor() and _can_attack():
				_enter_windup()
		State.WINDUP:
			_state_timer += delta
			if _state_timer >= windup_time:
				_start_leap()
		State.LEAP:
			_state_timer += delta
			# 起跳瞬间 is_on_floor 仍为 true，等 0.12s 再判落地
			if _state_timer > 0.12 and is_on_floor() and velocity.y >= 0.0:
				_enter_recover()
		State.RECOVER:
			_state_timer += delta
			if _state_timer >= recover_time:
				_enter_idle()
		State.HURT:
			pass

	# 根缚定身：压制主动水平移动（巡逻/追击不再横冲）。
	# 放在 move_and_slide() 之前、且在所有速度写入之后，
	# 这样重力与竖直速度不受影响——跳跃中的史莱姆中招后仍会正常落地。
	EnemyRoot.clamp_movement(self)

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

	# 贴身接触伤害（玩家有无敌帧，不会连续扣血）
	_check_touch_damage(p)

	# --- 动画 ---
	if state == State.IDLE:
		var moving := absf(velocity.x) > 0.1
		_play("move" if moving else "idle")
	_advance_anim(delta)

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 只压制水平速度：重力、落地判定、受伤与死亡流程都照常，跳跃中的史莱姆仍会落地。
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)

## 玩家/灵宠/其他伤害统一入口（enemy-rules.md §1 / §8.1）
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	SfxManager.play("slime_hurt", global_position)
	_enter_hurt()

# --- 状态切换 ---
func _enter_idle() -> void:
	state = State.IDLE
	_state_timer = 0.0
	sprite.modulate = Color.WHITE
	_play("idle")

func _enter_windup() -> void:
	state = State.WINDUP
	_state_timer = 0.0
	velocity.x = 0.0
	_play("attack")
	# 蓄力发光，给玩家可读的前摇
	sprite.modulate = Color(1.45, 1.4, 0.75)
	print("[史莱姆 %s] 蓄力，%.2fs 后弹跳" % [name, windup_time])

func _start_leap() -> void:
	state = State.LEAP
	_state_timer = 0.0
	sprite.modulate = Color.WHITE
	_leap_hit_done = false
	_set_hitbox(true)
	velocity = Vector2(_facing * jump_forward, -jump_up)
	_play("move")
	print("[史莱姆 %s] 弹跳（方向 %s，判定已开）" % [name, "右" if _facing > 0 else "左"])

func _enter_recover() -> void:
	state = State.RECOVER
	_state_timer = 0.0
	_cooldown_left = attack_cooldown
	velocity.x = 0.0
	_set_hitbox(false)
	sprite.modulate = Color.WHITE
	_play("idle")
	print("[史莱姆 %s] 落地后摇 %.2fs，冷却 %.1fs" % [name, recover_time, attack_cooldown])

func _enter_hurt() -> void:
	state = State.HURT
	_state_timer = 0.0
	velocity.x = 0.0
	_set_hitbox(false)
	_play("hurt")
	sprite.modulate = Color(1.2, 0.85, 0.85)
	print("[史莱姆 %s] 受击，剩余 HP %d" % [name, hp])
	var t := get_tree().create_timer(hurt_stun)
	t.timeout.connect(func():
		if _alive:
			_enter_idle()
	)

func _die() -> void:
	_alive = false
	state = State.DEATH
	_set_hitbox(false)
	body_collision.set_deferred("disabled", true)
	velocity = Vector2.ZERO
	sprite.modulate = Color.WHITE
	SfxManager.play("slime_death", global_position)
	_play("death")
	print("[史莱姆 %s] 死亡，0.15s 后走掉落表 %s" % [name, DROP_TABLE_ID])
	# 0.15s 后发掉落通知（enemy-rules.md §4）
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		# 掉落位置给脚底（和玩家/掉落生成器的对齐规则一致）
		drop_requested.emit(DROP_TABLE_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	# 死亡 4 帧 × 0.125s ≈ 0.5s 后消失
	await get_tree().create_timer(0.6).timeout
	queue_free()

## 弹跳砸中玩家（判定只在攻击帧开着，命中一次即关闭）
func _on_hit_body_entered(body: Node) -> void:
	if not _alive or _leap_hit_done:
		return
	if not body.has_method("receive_enemy_hit") and not body.has_method("take_damage"):
		return
	_leap_hit_done = true
	_set_hitbox(false)
	# 兼容伤害入口：刺猬时间免伤+等额反伤由玩家侧结算，self=敌人根节点
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", leap_damage, self)
	elif body.has_method("take_damage"):
		body.call("take_damage", leap_damage)

## 贴身接触伤害（史莱姆粘着你，挨着就掉 10）
func _check_touch_damage(p: Node2D) -> void:
	if p == null or (not p.has_method("receive_enemy_hit") and not p.has_method("take_damage")):
		return
	var mine := Rect2(
		global_position.x - BODY_HALF_W,
		_self_foot_y() - BODY_HEIGHT,
		BODY_HALF_W * 2.0,
		BODY_HEIGHT
	)
	if not _body_rect(p).intersects(mine):
		return
	if p.has_method("receive_enemy_hit"):
		p.call("receive_enemy_hit", touch_damage, self)
	elif p.has_method("take_damage"):
		p.call("take_damage", touch_damage)

# --- 工具 ---
func _set_hitbox(on: bool) -> void:
	hit_box.set_deferred("monitoring", on)

## 自己推进帧动画：交给 AnimatedSprite2D 自动播放时，帧高不一致（有的帧带跳跃粒子）
## 会以各自中心对齐，导致史莱姆上下跳。这里手动设 frame，并按每帧 region 高度补 offset，
## 让内容底边永远压在脚底上。
func _play(anim: String, restart := false) -> void:
	if sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim):
		return
	if anim == _anim and not restart:
		return
	_anim = anim
	_anim_frame = 0
	_anim_time = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var tex := sprite.sprite_frames.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex == null:
		return
	var h := tex.region.size.y
	# region 紧贴内容，内容底边 = region 底边 → 把它落在节点 y + FOOT_OFFSET
	# 用 position 不用 offset：AnimatedSprite2D 的 offset 会被节点自身的 scale 再缩一次，
	# 结果脚底整体上飘、看着悬空。position 在父节点坐标系，不受自身 scale 影响。
	sprite.offset = Vector2.ZERO
	# SPRITE_SINK：碰撞顶面比可视草地上边缘高约 4px，精灵整体下压贴住草地
	sprite.position.y = FOOT_OFFSET - h * 0.5 * sprite.scale.y + SPRITE_SINK

func _advance_anim(delta: float) -> void:
	if _anim == "" or sprite.sprite_frames == null:
		return
	var count := sprite.sprite_frames.get_frame_count(_anim)
	if count <= 1:
		return
	var fps := sprite.sprite_frames.get_animation_speed(_anim)
	if fps <= 0.0:
		return
	var loop := sprite.sprite_frames.get_animation_loop(_anim)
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

## 前方 dir 方向一小段距离内是否还有地面（巡逻不跳坑）
## 斜坡感知的前方地面探测（交给 EnemySlope 统一处理，避免把坡面误判成断崖）
func _has_floor_ahead(dir: float) -> bool:
	return EnemySlope.has_floor_ahead(self, dir, EDGE_PROBE_X, FOOT_OFFSET, FLOOR_MASK)

## 只有玩家站在同一平台上才追；掉下去或在对面平台就回巡逻
## 斜坡↔平地交接处双方的脚底高差会渐变，若直接改 _chasing 会在巡逻/追击之间来回切，
## 表现为史莱姆在交界处不停左右转向。所以先算候选模式，连续确认若干帧才真正切换。
func _update_chase_state(p: Node2D, d: float) -> void:
	var want := false
	if p != null and d <= aggro_range:
		# 玩家/灵宠在另一层平台：只待机巡逻、边界折返，不追也不进入攻击状态
		if EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
			var dy := _foot_y(p) - _self_foot_y()
			if _chasing:
				want = dy <= CHASE_KEEP_HEIGHT
			else:
				want = absf(dy) <= CHASE_HEIGHT_RANGE
	if want == _chase_want:
		_chase_confirm += 1
	else:
		_chase_want = want
		_chase_confirm = 1
	if _chase_confirm >= CHASE_CONFIRM_FRAMES and _chasing != want:
		_chasing = want
		_chase_confirm = 0

## 自己的脚底世界 y
func _self_foot_y() -> float:
	return global_position.y + FOOT_OFFSET

## 取角色身体矩形（世界坐标，底边＝脚底）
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

## 供测试 HUD 显示状态
func get_behavior_name() -> String:
	match state:
		State.WINDUP:
			return "蓄力"
		State.LEAP:
			return "弹跳"
		State.RECOVER:
			return "后摇"
		State.HURT:
			return "受击"
		State.DEATH:
			return "死亡"
		_:
			return "追击" if _chasing else "巡逻"

## 入画门控：从屏外走入的敌人首次进入相机视野后才允许起手攻击，入画后永久解除（见 EnemyEngagement）。
func _can_attack() -> bool:
	if not _engaged and EnemyEngagement.is_in_camera_view(self):
		_engaged = true
	return _engaged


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
