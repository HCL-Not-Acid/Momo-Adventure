class_name FoxSpiritEnemy
extends CharacterBody2D
## 灵宠·火狐（敌人形态，pet_firefox）：会释放蓝色火球的远程怪。
## 定位：地面站桩/小步逼近，不主动近战扑击、不做接触伤害（身体挡人用推开实现）。
##
## 数值（需求）：
##   生命 40；火球伤害 10；发现/仇恨 400、攻击距离 180（贴近到 180 就停下，不再挤身）；
##   火球速度 220、寿命 2s（射程约 440）；攻击动画 0.7s（0.5s 帧序 3 火焰离手时发火球）、
##   攻击冷却 0.9s、受击硬直 0.3s。
## 状态机：IDLE(待机/巡逻) -> WINDUP(attack 动画按 0→1→2→3 顺序播放，蓝色灵光素材自带；
##        帧序 3(火焰离手)出现瞬间从手中水平发出火球，火球就是素材里的那团火焰在空中移动)
##        -> IDLE(冷却 0.9s，冷却结束且玩家仍在射程才再蓄力)；
##   受击进 HURT(0.3s 硬直，可打断蓄力) -> 硬直结束回 IDLE（仇恨按距离重算，不保留中断状态）；
##   已入画后：生命归零进 DEATH(4 帧灵火飘散)：死亡期间不移动、不攻击、本体判定关闭，
##   0.15s 后原地掉落火狐灵宠蛋（蛋外观/拾取在 fox_egg.gd，本板块自管，不改他人文件）。
##   画外进场：尚未入画、玩家在同平台附近（APPROACH_RANGE 内）但还没进 detect_range 时，
##   会先朝玩家方向小步走过来，进入 detect_range 后转为正常追击/攻击（入画前仍不会起手攻击）。
##
## 帧全部取自 assets/sprites/enemies/fox_spirit_sheet_transparent.png（透明背景图集，
## AtlasTexture region 见 fox_spirit_frames.tres），不另切图片文件。
##
## 本体 collision_layer=0（同孢子菇：不进 layer 2，避免把玩家的攻击判成"被挡住"，
## 也避免火球生成在体内立刻命中自己）；碰撞体居中，脚底 = 节点 y + 16。
##
## 信号约定（enemy-rules.md §8）：died(enemy_id, is_boss) -> 关卡统计；
##   火狐不掉通用掉落表，只掉 1 颗灵宠蛋，蛋由本脚本直接生成（不走 drop_spawner，
##   因为蛋的外观按分工在 pickup.gd 之外由本板块定义）。drop_requested 保留接口占位。

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "pet_firefox"

# --- 数值 ---
@export var max_hp: int = 40
@export var detect_range: float = 400.0    # 发现/仇恨范围 = 开火射程（火球 220×2s≈440 罩得住）
@export var attack_range: float = 180.0    # 攻击距离：贴近到 180 就停下蓄力，不再挤身
@export var bullet_speed: float = 220.0
@export var bullet_life: float = 2.0
@export var bullet_damage: int = 10
@export var windup_time: float = 0.7       # 前摇：足够长，给玩家读招躲避
@export var fire_delay: float = 0.5        # 出手时刻：attack 帧序 3（火焰离手）出现瞬间发火球（6fps = 0.5s）
@export var attack_cooldown: float = 0.9   # 攻击冷却
@export var hurt_stun: float = 0.3         # 受击硬直（可打断蓄力）
# --- 移动 ---
@export var move_speed: float = 30.0       # 小步逼近
@export var patrol_speed: float = 14.0     # 巡逻速度（左右走）
@export var patrol_pause: float = 0.6      # 边缘/撞墙折返前的停顿
@export var gravity: float = 980.0

# --- 本体尺寸（32）---
const BODY_HALF_W := 16.0
const BODY_HEIGHT := 32.0
const FOOT_OFFSET := 16.0
const SPRITE_SCALE := 0.30   # 待机帧高 104~107 → 显示约 31~32px（帧含头顶灵光，32 体看着合适）
const SPRITE_SINK := 3.0     # 精灵下压量：贴住可视草地上边缘
## attack 四帧（帧序 0→1→2→3）狐狸脚部落点在图集里的 x（逐帧测量值）；
## 各帧 region 宽度不同，用它把脚底/身体重心锁在节点原点，攻击全程原地不挪步
const ATTACK_BODY_CENTER_X: Array[float] = [130.0, 374.0, 641.0, 866.0]
## 出手帧素材主火球中心换算到节点原点的位置（同一火焰轨迹，见 _fire_ball）
const FIREBALL_SPAWN_OFFSET := Vector2(64.6, 0.0)
const FLOOR_MASK := 3        # 地形 layer 2（兼容 layer 1），结果再按 StaticBody2D 过滤
const PLATFORM_TOLERANCE := 16.0   # 玩家脚底与火狐脚底高度差在此范围内算"同一平台"
const CHASE_HEIGHT_RANGE := 160.0  # 玩家跳起或站在斜坡上也要追，不再要求脚底几乎齐平
const CHASE_KEEP_HEIGHT := 200.0   # 已追击的滞回范围
const APPROACH_RANGE := 600.0      # 未入画时的进场走近范围（比 detect_range 大：从画外先走进仇恨范围）
const EDGE_PROBE_X := 30.0
const EDGE_PROBE_DOWN := 20.0

const FRAMES := preload("res://scenes/enemies/fox_spirit_frames.tres")
const FIREBALL_SCENE := preload("res://scenes/combat/fox_fireball.tscn")
const EGG_SCENE := preload("res://scenes/enemies/fox_egg.tscn")
const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

enum State { IDLE, WINDUP, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D

var hp: int = max_hp
var state: State = State.IDLE
var _cooldown_left: float = 0.0
var _state_timer: float = 0.0
var _fired := false   # 本次攻击是否已出手（火焰离手瞬间发火球，只发一次）
var _anim: String = ""
var _anim_frame: int = 0
var _anim_time: float = 0.0
var _alive: bool = true
var _patrol_dir: float = 1.0
var _chasing: bool = false
var _approaching: bool = false   # 未入画时朝玩家走近（画外进场）；入画/进仇恨范围后交回正常追击
var _turn_timer: float = 0.0
var _facing: float = 1.0   # 当前朝向，火球朝这个方向水平发射
var _engaged: bool = false # 是否已进入相机画面（入画后才允许起手攻击）

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	_play("idle")
	# 头顶血条（与 Boss 血条同款，宽度随本体尺寸：32 宽体 → 40px）
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(40.0, FOOT_OFFSET)
	add_child(bar)

func _physics_process(delta: float) -> void:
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
	_update_approach_state(p, d)

	# 攻击全程（含出手后）站定不动：既不边滑边播攻击动画，也不在出手后往后挪；
	# 出手帧的 SpriteFrames 也不再画静止火球，画面里只有飞出去的那颗火球
	var can_move := state == State.IDLE
	if not can_move:
		velocity.x = 0.0
	elif _turn_timer > 0.0:
		_turn_timer -= delta
		velocity.x = 0.0
	elif _chasing:
		# 追击：朝玩家小步靠近；到攻击距离就停下（不再挤身）；
		# 平台边缘保护——前方没有地面就停在边上，不跟着玩家掉坑
		var want_dir := signf(p.global_position.x - global_position.x)
		if want_dir != 0.0:
			_facing = want_dir
		sprite.flip_h = _facing < 0.0
		if d > attack_range and _has_floor_ahead(want_dir):
			velocity.x = want_dir * move_speed
		else:
			velocity.x = 0.0
	else:
		# 画外进场：玩家在同平台附近但还没进 detect_range 时先朝玩家走过去（守平台边缘，不掉坑）
		var approach_dir := 0.0
		if _approaching and p != null:
			approach_dir = signf(p.global_position.x - global_position.x)
			if approach_dir != 0.0:
				_facing = approach_dir
			sprite.flip_h = _facing < 0.0
		if _approaching and approach_dir != 0.0:
			velocity.x = approach_dir * move_speed if _has_floor_ahead(approach_dir) else 0.0
		else:
			# 巡逻：在自己平台上左右走，到边缘/撞墙折返，绝不越出平台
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
			# 待机：在仇恨范围内面向玩家方向
			if p != null and d <= detect_range:
				var fx := signf(p.global_position.x - global_position.x)
				if fx != 0.0:
					_facing = fx
					sprite.flip_h = _facing < 0.0
			if p != null and _chasing and d <= detect_range and _cooldown_left <= 0.0 and _can_attack():
				_enter_windup(p)
		State.WINDUP:
			# 攻击动画按 0→1→2→3 帧序顺序播放（蓝色灵光素材自带）；
			# 帧序 3 火焰离手瞬间从手中发火球，动画播完直接回待机，没有后摇
			_state_timer += delta
			if not _fired and _state_timer >= fire_delay:
				_fire_ball()
			if _state_timer >= windup_time:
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

	# 移动动画：走动播 walk，站定播 idle
	if state == State.IDLE:
		_play("walk" if absf(velocity.x) > 0.1 else "idle")

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 只压制水平速度：重力、落地判定、受伤与死亡流程都照常，空中的敌人中招后仍会落地。
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)


## 玩家/灵宠/其他伤害统一入口（enemy-rules.md §8.1）；受击可打断蓄力
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	SfxManager.play("fox_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	_enter_hurt()

# --- 状态切换 ---
func _enter_idle() -> void:
	state = State.IDLE
	_state_timer = 0.0
	sprite.modulate = Color.WHITE
	_play("idle")

## 攻击开始：锁定玩家（朝向定死），attack 动画按 0→1→2→3 帧序顺序播放，没有后摇
func _enter_windup(p: Node2D) -> void:
	state = State.WINDUP
	_state_timer = 0.0
	_fired = false
	velocity.x = 0.0
	# 锁定玩家：出手方向定死为蓄力瞬间的玩家方位
	var fx := signf(p.global_position.x - global_position.x)
	if fx != 0.0:
		_facing = fx
	sprite.flip_h = _facing < 0.0
	# 顺序播放攻击动画（蓝色灵光素材里自带，不再额外染色）
	_play("attack", true)
	SfxManager.play("fox_charge", global_position, 1.0, -5.0)
	print("[火狐 %s] 锁定玩家，攻击动画 %.1fs（朝%s）" % [name, windup_time, "右" if _facing > 0.0 else "左"])

## 出手：帧序 3 的火焰离手瞬间，从手中发出火球在空中水平移动；
## 火球贴图就是素材攻击第 4 帧那团火焰（见 fox_fireball.gd），不生成任何多余火焰
func _fire_ball() -> void:
	_fired = true
	_cooldown_left = attack_cooldown
	var ball: Area2D = FIREBALL_SCENE.instantiate()
	# 刺猬时间反伤来源：写入发射者，命中时由玩家侧结算（add_child 前写入）
	ball.set("damage_source", self)
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(ball)
	# 火球出现在素材主火球原来的位置、沿同一条火焰轨迹飞出：
	# 图集主火球中心 (1081.5, 554.5)，相对出手帧脚部落点 x=866、region 中心线 y=543 换算——
	# x = (1081.5-866)*0.30 ≈ 64.6，y = (554.5-543)*0.30 - 3.5 ≈ 0（纹理中心显示在 -3.5），
	# 即火球正好在原先静止火焰的高度出现，再水平飞向玩家（朝左时 x 取反）
	ball.global_position = global_position + Vector2(_facing * FIREBALL_SPAWN_OFFSET.x, FIREBALL_SPAWN_OFFSET.y)
	ball.setup(bullet_damage, bullet_speed, bullet_life, Vector2(_facing, 0.0))
	SfxManager.play("fox_fire", global_position, 1.0, -3.0)
	print("[火狐 %s] 蓝色火球离手（伤害 %d，速度 %.0f，寿命 %.1fs）" % [name, bullet_damage, bullet_speed, bullet_life])

func _enter_hurt() -> void:
	# 受击打断蓄力（火球没出手就被打掉）
	state = State.HURT
	_state_timer = 0.0
	velocity.x = 0.0
	_play("hurt", true)
	sprite.modulate = Color(1.15, 0.9, 0.9)
	print("[火狐 %s] 受击，剩余 HP %d" % [name, hp])
	var t := get_tree().create_timer(hurt_stun)
	t.timeout.connect(func():
		sprite.modulate = Color.WHITE
		if _alive:
			_enter_idle()   # 硬直结束回待机，仇恨按距离重新计算
	)

## 死亡：4 帧灵火飘散；期间不移动/不攻击/本体判定关闭；0.15s 后原地掉落灵宠蛋
func _die() -> void:
	_alive = false
	state = State.DEATH
	velocity = Vector2.ZERO
	body_collision.set_deferred("disabled", true)
	SfxManager.play("fox_death", global_position, 1.0, -1.0)
	_play("death", true)
	print("[火狐 %s] 死亡，0.15s 后掉落 pet_firefox_egg" % name)
	var drop_timer := get_tree().create_timer(0.15)
	drop_timer.timeout.connect(func():
		_spawn_egg(global_position + Vector2(0, FOOT_OFFSET))
		died.emit(ENEMY_ID, false)
	)
	# 死亡 4 帧 @8fps = 0.5s，播完再销毁
	await get_tree().create_timer(0.6).timeout
	queue_free()

## 生成火狐灵宠蛋（贴地投影到脚下地面顶边，不悬空；蛋外观见 fox_egg.gd）
func _spawn_egg(at_pos: Vector2) -> void:
	var pos := _snap_to_ground(at_pos)
	var egg: Area2D = EGG_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(egg)
	egg.global_position = pos
	print("[火狐 %s] 灵宠蛋已在 (%.0f, %.0f) 掉落" % [name, pos.x, pos.y])

## 死亡点竖直向下投影到脚下地面顶边（同 drop_spawner 规则：角色本体不当地面）
func _snap_to_ground(at_pos: Vector2) -> Vector2:
	var space := get_world_2d().direct_space_state
	var exclude: Array[RID] = [get_rid()]
	var cur_from := at_pos + Vector2(0, -4.0)
	var to_y := at_pos.y + 800.0
	for _i in 6:
		var query := PhysicsRayQueryParameters2D.create(cur_from, Vector2(at_pos.x, to_y), FLOOR_MASK)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty() or not hit.has("position"):
			return at_pos
		var col = hit.get("collider")
		if col is StaticBody2D:
			return Vector2(at_pos.x, (hit["position"] as Vector2).y)
		if col is CollisionObject2D:
			exclude.append((col as CollisionObject2D).get_rid())
			cur_from = (hit["position"] as Vector2) + Vector2(0, 2.0)
			continue
		return at_pos
	return at_pos

## 是否进入"追击"：玩家在同平台上且进入发现范围才追；离开则回到巡逻
func _update_chase_state(p: Node2D, d: float) -> void:
	var was_chasing := _chasing
	# 玩家/灵宠在另一层平台：只待机巡逻、边界折返，不追也不进入攻击状态
	if p == null or d > detect_range or not EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
		_chasing = false
	else:
		var dy := _foot_y(p) - _self_foot_y()
		if _chasing:
			# 已经追着：玩家跳起来仍算在平台上，掉到更低处才放弃
			_chasing = dy <= CHASE_KEEP_HEIGHT
		else:
			_chasing = absf(dy) <= CHASE_HEIGHT_RANGE
	if _chasing != was_chasing:
		print("[火狐 %s] %s -> %s" % [name,
			"巡逻" if not was_chasing else "追击",
			"追击" if _chasing else "巡逻"])

## 画外进场：还没入画、也还没进仇恨范围，但玩家在同平台 APPROACH_RANGE 内时先朝玩家方向走近；
## 走进 detect_range 后由 _update_chase_state 接管为正常追击，入画后此分支不再生效。
func _update_approach_state(p: Node2D, d: float) -> void:
	_approaching = false
	if p == null or _engaged or _chasing or d > APPROACH_RANGE:
		return
	if absf(_foot_y(p) - _self_foot_y()) > CHASE_HEIGHT_RANGE:
		return
	if not EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
		return
	_approaching = true

# --- 工具 ---
## 前方 dir 方向一小段距离内是否还有地面（平台边缘保护，不跳坑）
## 斜坡感知的前方地面探测（交给 EnemySlope 统一处理，避免把坡面误判成断崖）
func _has_floor_ahead(dir: float) -> bool:
	return EnemySlope.has_floor_ahead(self, dir, EDGE_PROBE_X, FOOT_OFFSET, FLOOR_MASK)

## 自己的脚底世界 y（碰撞体居中：脚底 = 节点 y + FOOT_OFFSET）
func _self_foot_y() -> float:
	return global_position.y + FOOT_OFFSET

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

## 取角色脚底的世界 y
func _foot_y(body: Node2D) -> float:
	var r := _body_rect(body)
	return r.position.y + r.size.y

## 玩家不能穿过火狐：不做接触伤害，身体重叠时把玩家挤回自己这一侧
func _block_player(p: Node2D) -> void:
	if p == null or not _alive:
		return
	var mine := Rect2(global_position.x - BODY_HALF_W, _self_foot_y() - BODY_HEIGHT, BODY_HALF_W * 2.0, BODY_HEIGHT)
	var pr := _body_rect(p)
	if not pr.intersects(mine):
		return
	if pr.position.y + pr.size.y <= mine.position.y + 2.0:
		return
	var dir := signf(p.global_position.x - global_position.x)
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

# --- 帧动画（AnimatedSprite2D 只当画布用，播放由脚本控制）---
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

## 设帧并把该帧内容底边压到脚底（帧高不一致也不会上下跳）
func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var tex := FRAMES.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex == null:
		return
	var h := tex.region.size.y
	sprite.offset = Vector2.ZERO
	sprite.position.x = 0.0
	if _anim == "attack" and _anim_frame < ATTACK_BODY_CENTER_X.size():
		# 居中绘制时纹理中心落在节点原点；把狐狸身体中心对齐原点，
		# 各帧 region 宽度不同也不会让身体左右跳（水平镜像时方向相反）
		var body_in_region: float = ATTACK_BODY_CENTER_X[_anim_frame] - tex.region.position.x
		var drift: float = (body_in_region - tex.region.size.x * 0.5) * sprite.scale.x
		sprite.position.x = drift if sprite.flip_h else -drift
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

## 供测试 HUD 显示行为状态
func get_behavior_name() -> String:
	match state:
		State.WINDUP:
			return "攻击(喷火)"
		State.HURT:
			return "受击"
		State.DEATH:
			return "死亡"
		_:
			return "追击" if _chasing else "巡逻"
