class_name VineLobberEnemy
extends CharacterBody2D
## 苔蔓投手（forest_vine_lobber）：中程抛物线炮台小怪。
## 数值（需求）：
##   生命 50；停下锁定玩家 → 撕下藤团（前摇 0.6s）→ 抛弧线砸过去；
##   藤团落地展开成毒苔圈（停留 2s，进圈持续扣 5/0.5s，见 poison_moss_zone）；
##   攻击冷却 2.2s，后摇 0.5s；受击可打断前摇（enemy-rules.md §3.2 同孢子菇）。
## 应对：看弧线落点跳开/拉开，别踩进毒圈（弧线弹道 + 地面持续伤害区，逼走位）。
## 定位：固定炮台，不巡逻不追击（同孢子菇的"撞墙就转身"固定远程位）。
##
## 帧规格（vine_lobber_frames.tres）：待机4 / 移动6 / 攻击3（撕藤→举起→甩出）/ 受击2 / 死亡4。
## 素材默认朝右（待机/移动/攻击帧脸都朝右、攻击帧手臂往右甩），朝左时 flip_h。
##
## 信号约定（enemy-rules.md §8，与姜京杨/李雨润对接）：
##   drop_requested(drop_table_id, 死亡位置, enemy_id, is_boss)  -> 掉落生成器
##   died(enemy_id, is_boss)                                     -> 关卡统计

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "forest_vine_lobber"
const DROP_TABLE_ID := "drop_vine_lobber_forest_01"

# --- 数值 ---
@export var max_hp: int = 50
@export var detect_range: float = 340.0     # 中程：进这个距离就停下锁定并起手
@export var min_range: float = 60.0         # 贴脸也照砸（毒圈盖自己脚边，逼玩家离开）
@export var windup_time: float = 0.6        # 前摇：撕下藤团举过头顶（可读招）
@export var recover_time: float = 0.5       # 后摇
@export var attack_cooldown: float = 2.2    # 两次投掷间隔
@export var hurt_stun: float = 0.3          # 受击硬直（可打断前摇）
@export var flight_speed: float = 260.0     # 弹道基准速度（换算飞行时长）
@export var gravity: float = 980.0

# --- 本体尺寸 ---
# 脚底规则与玩家/其他小怪一致：碰撞体居中，脚底 = 节点 y + 半高（48/2 = 24）
const BODY_HALF_W := 24.0
const BODY_HEIGHT := 48.0
const FOOT_OFFSET := 24.0
# 待机帧内容约 187px 高 → 0.25 显示成 47px（48x48 画布）；改体型只改 tscn 里的 scale
const SPRITE_SCALE := 0.25
const SPRITE_SINK := 4.0    # 精灵下压量：贴住可视草地上边缘（碰撞顶面比草地高约 4px）
const FLOOR_MASK := 3        # 地形 layer 2（兼容 layer 1），结果再按 StaticBody2D 过滤
const GROUND_PROBE_DOWN := 800.0  # 落点往下找地面的探测深度

const FRAMES := preload("res://scenes/enemies/vine_lobber_frames.tres")
const BALL_SCENE := preload("res://scenes/combat/vine_ball.tscn")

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
var _facing: float = 1.0     # 素材默认朝右
var _engaged: bool = false   # 是否已进入相机画面（入画后才允许起手攻击）

const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	_play("idle")
	# 头顶血条（与 Boss 血条同款，宽度随本体尺寸：48 宽体 → 56px）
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
	velocity.x = 0.0   # 固定炮台：不移动

	var p := _nearest_player()
	if p != null:
		_face_towards(p.global_position.x)

	match state:
		State.IDLE:
			# 玩家/灵宠不在同一平台：固定炮台保持待机，不锁定不投掷
			if p != null and _cooldown_left <= 0.0 and _can_attack() \
					and EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
				var d := global_position.distance_to(p.global_position)
				if d <= detect_range:
					_enter_windup()
		State.WINDUP:
			_state_timer += delta
			if _state_timer >= windup_time:
				if p != null and EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK):
					_throw_ball(p)
					_enter_recover()
				else:
					_enter_idle()
		State.RECOVER:
			_state_timer += delta
			if _state_timer >= recover_time:
				_enter_idle()

	# 根缚定身：压制主动水平移动（巡逻/追击/冲锋不再横冲）。
	# 放在 move_and_slide() 之前、且在所有速度写入之后，
	# 这样重力与竖直速度不受影响——空中的敌人中招后仍会正常落地。
	EnemyRoot.clamp_movement(self)

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

	# 身体挡人：玩家撞上来会被挤回（不掉血），想过去只能跳（同孢子菇）
	_block_player(p)

	# 动画：待机播 idle（固定炮台不走动，move 帧留给将来若要加挪位）
	if state == State.IDLE:
		_play("idle")

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 只压制水平速度：重力、落地判定、受伤与死亡流程都照常，空中的敌人中招后仍会落地。
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)


## 玩家/灵宠/其他伤害统一入口（enemy-rules.md §8.1）；受击可打断前摇
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	SfxManager.play("vine_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	_enter_hurt()

# --- 状态切换 ---
func _enter_idle() -> void:
	state = State.IDLE
	_state_timer = 0.0
	sprite.modulate = Color.WHITE
	_play("idle")

## 前摇 0.6s：撕下藤团（第1幅）→ 举过头顶（第2幅），可读招；被受击打断
func _enter_windup() -> void:
	state = State.WINDUP
	_state_timer = 0.0
	_show_frame("attack", 0)
	SfxManager.play("vine_windup", global_position, 1.0, -5.0)
	sprite.modulate = Color(1.4, 1.4, 0.8)   # 蓄力微发光
	var t := get_tree().create_timer(windup_time * 0.5)
	t.timeout.connect(func():
		if _alive and state == State.WINDUP:
			_show_frame("attack", 1)
	)
	print("[苔蔓投手 %s] 锁定玩家，撕下藤团（前摇 %.1fs）" % [name, windup_time])

## 出手：第3幅甩出，藤团按抛物线飞向"玩家正下方的地面"
## 注意落点必须落到地面：玩家跳起时不能按他的脚底高度算，否则毒苔圈会停在空中。
func _throw_ball(p: Node2D) -> void:
	_show_frame("attack", 2)
	sprite.modulate = Color.WHITE
	var foot := p.global_position + Vector2(0, _foot_offset_of(p))
	# 落点必须是"真实地面"：从目标上方（同时高于投手与目标）向下只打地形层(layer2)。
	# 玩家/苔藓团子本体都在 layer1，不会被误当成落点；斜坡/平台边缘用多点偏移跨瓦片缝。
	# 旧版用 FLOOR_MASK=3 且只排除 2 次 CharacterBody2D，目标恰好叠在玩家/灵宠身上时
	# 会打到角色本体或返回 NAN，导致团子落在空中甚至投掷取消。
	# 起点只抬到目标脚底上方一点：起手点(投手)在更高的平台上，若从更高处往下打，
	# 可能先命中目标头顶的另一块平台，落点就错了。地形层射线不受角色本体干扰。
	var ray_top := foot.y - 60.0
	var ground_y := _terrain_ground_y(foot.x, ray_top, ray_top + GROUND_PROBE_DOWN)
	if is_nan(ground_y):
		# 目标悬空在坑上方，下方没有可落地的地形：本次不投，直接进后摇（避免毒圈悬空）
		print("[苔蔓投手 %s] 落点下方 800px 内没有地面，本次投掷取消" % name)
		return
	var target := Vector2(foot.x, ground_y)   # 水平锁玩家，竖直锁地面
	SfxManager.play("vine_throw", global_position, 1.0, -3.0)
	# 出手点 = 面朝方向的前手位置（正面掷出，不从身体中心凭空出现）
	var from := global_position + Vector2(_facing * 18.0, -14.0)
	var dist := absf(target.x - from.x)
	var flight := clampf(dist / flight_speed, 0.55, 1.1)
	var arc := clampf(dist * 0.4, 60.0, 130.0)
	var ball: Area2D = BALL_SCENE.instantiate()
	# 刺猬时间反伤来源：写入发射者，藤团落地时接力传给毒苔圈（add_child 前写入）
	ball.set("damage_source", self)
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(ball)
	ball.setup(from, target, flight, arc)
	print("[苔蔓投手 %s] 甩出藤团，落点 (%.0f, %.0f)，飞行 %.2fs" % [name, target.x, target.y, flight])

func _enter_recover() -> void:
	state = State.RECOVER
	_state_timer = 0.0
	_cooldown_left = attack_cooldown
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		if _alive and state == State.RECOVER:
			_play("idle")
	)

func _enter_hurt() -> void:
	# 受击打断前摇（藤团没出手就被打掉）
	state = State.HURT
	_state_timer = 0.0
	_play("hurt", true)
	sprite.modulate = Color(1.2, 0.85, 0.85)
	print("[苔蔓投手 %s] 受击，剩余 HP %d" % [name, hp])
	var t := get_tree().create_timer(hurt_stun)
	t.timeout.connect(func():
		if _alive:
			_enter_idle()
	)

func _die() -> void:
	_alive = false
	state = State.DEATH
	body_collision.set_deferred("disabled", true)
	velocity = Vector2.ZERO
	sprite.modulate = Color.WHITE
	SfxManager.play("vine_death", global_position, 1.0, -1.0)
	_play("death", true)
	print("[苔蔓投手 %s] 死亡，0.15s 后掉落 %s" % [name, DROP_TABLE_ID])
	var drop_timer := get_tree().create_timer(0.15)
	drop_timer.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	# 死亡 4 帧 @8fps = 0.5s，播完再销毁
	await get_tree().create_timer(0.6).timeout
	queue_free()

# --- 工具 ---
func _face_towards(x: float) -> void:
	var dir := signf(x - global_position.x)
	if dir != 0.0:
		_facing = dir
	# 素材默认朝右：朝左时才翻转（之前写反了，导致攻击帧朝背后甩藤团）
	sprite.flip_h = _facing < 0.0

## 取角色脚底相对节点原点的偏移（取不到碰撞体就按 20 兜底，同玩家）
func _foot_offset_of(body: Node2D) -> float:
	for c in body.find_children("*", "CollisionShape2D", true, false):
		var cs := c as CollisionShape2D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		if cs.shape is RectangleShape2D:
			return (cs.position.y + (cs.shape as RectangleShape2D).size.y * 0.5)
	return 20.0

## 只认地形层(layer2)的向下射线：从 from_y 找到 to_y 之间的第一条地面顶面。
## 用多点 x 偏移跨过 TileMap 瓦片接缝；打不到返回 NAN。
## 关键点：collision_mask 只给 layer2，玩家/灵宠/其它敌人(layer1/0)根本不会被命中，
## 所以落点永远是地面，不会停在角色身上这种"半空"。
func _terrain_ground_y(x: float, from_y: float, to_y: float) -> float:
	var space := get_world_2d().direct_space_state
	for off: float in [0.0, -4.0, 4.0, -8.0, 8.0]:
		var query := PhysicsRayQueryParameters2D.create(
			Vector2(x + off, from_y), Vector2(x + off, to_y), 2)
		query.collide_with_areas = false
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var col: Object = hit.get("collider")
		# 万一 layer2 上还有别的动态体，继续跳过；只要地形顶面
		if col is CharacterBody2D:
			continue
		return (hit["position"] as Vector2).y
	return NAN

## 玩家不能穿过投手：不做接触伤害，身体重叠时把玩家挤回自己这一侧（同孢子菇）
func _block_player(p: Node2D) -> void:
	if p == null or not _alive:
		return
	var mine := Rect2(global_position.x - BODY_HALF_W, global_position.y + FOOT_OFFSET - BODY_HEIGHT, BODY_HALF_W * 2.0, BODY_HEIGHT)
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

# --- 帧动画（同孢子菇：AnimatedSprite2D 只当画布用，播放由脚本控制）---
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

## 设帧并把该帧内容底边压到脚底（帧高不一致也不会上下跳）
func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var tex := FRAMES.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex == null:
		return
	var h := tex.region.size.y
	sprite.offset = Vector2.ZERO
	# SPRITE_SINK：碰撞顶面比可视草地上边缘高约 4px，精灵整体下压贴住草地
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

## 供测试 HUD 显示状态
func get_behavior_name() -> String:
	match state:
		State.WINDUP:
			return "锁定撕藤(前摇)"
		State.RECOVER:
			return "投掷后摇"
		State.HURT:
			return "受击"
		State.DEATH:
			return "死亡"
		_:
			return "待机"

## 入画门控：高台藤蔓投手就位后需在相机视野内才允许起手；入画后永久解除（见 EnemyEngagement）。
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
