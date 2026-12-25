class_name BoarEnemy
extends CharacterBody2D
## 棘背野猪（forest_boar）：直线冲锋型地面小怪。
## 数值（需求表）：
##   生命40（旧铁剑 10/刀 → 4 刀死）；接触10；冲锋20；低头警告0.6s；冲完停顿0.6s；冷却3s；画布 32x32。
##   帧规格 待机4 / 移动6 / 冲锋4 / 受击2 / 死亡4，
##   全部取自 assets/sprites/enemies/boar_sheet.png（AtlasTexture 取 region，没有切图）。
##
## 行为（需求表「直线冲锋」）：
##   发现玩家 → 低头警告 0.15s（锁方向）→ 朝锁定方向直线猛冲一段
##   → 冲完停顿 0.6s → 回头进入冷却 3s → 冷却结束后才能再次冲锋。
##   冲锋中撞墙 / 前方没有地面会提前收住，绝不冲下平台。
##
## 状态机：IDLE -> WARN -> CHARGE -> SKID -> IDLE(冷却)
##         受击进 HURT（可打断警告/冲锋）；死亡进 DEATH，0.15s 后发 drop_requested 和 died。
##
## 信号约定（enemy-rules.md §12.2 / §8.2）：
##   drop_requested(drop_table_id, 死亡位置, enemy_id, is_boss) -> 掉落生成器
##   died(enemy_id, is_boss)                                    -> 关卡统计

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "forest_boar"
const DROP_TABLE_ID := "drop_boar_forest_01"

# --- 数值 ---
@export var max_hp: int = 40   # 4 刀死（旧铁剑 10 点/刀）
@export var touch_damage: int = 10           # 贴身接触伤害
@export var charge_damage: int = 20          # 冲锋撞中伤害
@export var warn_time: float = 0.15          # 低头警告（前摇）；只做"转身+低头"的起手，别拖
@export var charge_speed: float = 190.0      # 冲锋速度
@export var charge_distance: float = 230.0   # 一次冲锋最多冲多远
@export var charge_max_time: float = 1.4     # 冲锋兜底时长（防卡住）
@export var skid_time: float = 0.6           # 冲完停顿
@export var attack_cooldown: float = 3.0     # 两次冲锋间隔
@export var hurt_stun: float = 0.15          # 受击硬直（泛红的持续时间，短一点动作更连贯）
@export var detect_range: float = 240.0      # 进这个距离就低头警告
@export var aggro_range: float = 800.0       # 追击范围
@export var chase_speed: float = 34.0        # 距离还远时走近玩家
@export var patrol_speed: float = 16.0       # 玩家不在同平台时巡逻
@export var patrol_pause: float = 0.6        # 折返停顿
@export var gravity: float = 980.0

# --- 本体尺寸与地形探测 ---
# 脚底规则与玩家 / 史莱姆一致：碰撞体居中，脚底 = 节点 y + 半高（48/2 = 24）
const BODY_HALF_W := 24.0
const BODY_HEIGHT := 48.0
const FOOT_OFFSET := 24.0
# 精灵下压量：贴住可视草地上边缘（碰撞顶面比草地高约 4px）
const SPRITE_SINK := 4.0
# 各状态按"本体高度"归一：让待机/冲锋/受击/死亡的野猪显示高度都和走路一致，
# 消除"待机比走路小一圈、冲锋更小"的问题。
# 归一基准 = walk 帧内容高（源像素 93~96，取均值 94.5）→ 显示 28.35px。
# 各状态内容高均值（源像素，取自 boar_sheet.png 实测）：
#   idle 82.75 / walk 94.5 / charge 96.5 / hurt 97.0 / death 96.0（死亡逐帧缩小是美术动作）
# 注意：冲锋帧带尘土，尘土属于特效不参与本体测量，charge 的 0.85 旧系数已取消。
const BODY_DISPLAY_H := 28.35      # 目标显示高度（= walk 帧的显示高度）
const STATE_SCALE := {
	"idle": 0.3426, "walk": 0.3000, "charge": 0.2938, "hurt": 0.2923, "death": 0.2953
}
const EDGE_PROBE_X := 30.0   # 冲锋/巡逻前沿探测距离（半宽 24 + 6）
const EDGE_PROBE_DOWN := 20.0
const FLOOR_MASK := 3        # 地形 layer 2（兼容 layer 1）
const PLATFORM_TOLERANCE := 16.0
const CHASE_HEIGHT_RANGE := 160.0   # 玩家跳起(约60px)或站在斜坡上，脚底高差在这个范围内也要追
const CHASE_KEEP_HEIGHT := 200.0    # 已追击的滞回范围：跳起/上坡瞬间不脱追

enum State { IDLE, WARN, CHARGE, SKID, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var hit_box: Area2D = $HitBox

var hp: int = 40
var state: State = State.IDLE
var _state_timer: float = 0.0
var _cooldown_left: float = 0.0
var _alive: bool = true
var _chasing: bool = false
var _patrol_dir: float = 1.0
var _facing: float = 1.0
var _turn_timer: float = 0.0
var _charge_start_x: float = 0.0
var _charge_hit_done: bool = false
var _engaged: bool = false         # 是否已进入相机画面（入画后才允许起手攻击）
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
	# 头顶血条（与 Boss 血条同款，宽度随本体尺寸：48 宽体 → 56px）
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(56.0, FOOT_OFFSET)
	add_child(bar)

func _physics_process(delta: float) -> void:
	# 死亡后只推进动画帧（_alive 已 false，移动/伤害/状态机全部跳过），
	# 否则死亡动画会定格在第 1 帧，0.6s 后直接消失、看不出播放过程
	if state == State.DEATH:
		_advance_anim(delta)
		return
	if not _alive:
		return
	if _cooldown_left > 0.0:
		_cooldown_left -= delta

	# 重力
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
	if state == State.CHARGE:
		# 直线猛冲：方向在警告阶段就锁死，冲锋中不再拐弯
		velocity.x = _facing * charge_speed
	elif state == State.IDLE:
		if _turn_timer > 0.0:
			_turn_timer -= delta
			velocity.x = 0.0
		elif _chasing and p != null:
			var want_dir := signf(p.global_position.x - global_position.x)
			if want_dir != 0.0:
				_facing = want_dir
			# 还够不着就先靠近，进了 detect_range 站住等冲锋；
			# 但还没入画时（例如玩家贴着画面边缘，屏外出生点就在 detect_range 内）
			# 必须继续朝玩家走，否则会永远停在画外既不入画也不起手。
			if (d > detect_range or not _can_attack()) and _has_floor_ahead(want_dir):
				velocity.x = want_dir * chase_speed
			else:
				velocity.x = 0.0
		else:
			## 不在同一平面（玩家在另一层）：朝玩家 x 靠拢，到玩家附近后再来回走，
			## 而不是在出生点原地打转（需求：一旦出现就追随玩家方向移动）。
			_patrol_dir = EnemySlope.patrol_dir_toward(
				self, p, _patrol_dir, FOOT_OFFSET, FLOOR_MASK, EDGE_PROBE_X)
			## 巡逻：在自己的平台上左右走，到边缘/撞墙折返，不主动跳坑
			if not _has_floor_ahead(_patrol_dir) or (is_on_wall() and signf(get_wall_normal().x) == -_patrol_dir):
				_patrol_dir = -_patrol_dir
				_turn_timer = patrol_pause
				velocity.x = 0.0
			else:
				velocity.x = EnemySlope.patrol_velocity(self, delta, _patrol_dir, patrol_speed)
			_facing = _patrol_dir
	else:
		# WARN / SKID / HURT：站定
		velocity.x = 0.0

	sprite.flip_h = _facing < 0.0

	# --- 状态推进 ---
	match state:
		State.IDLE:
			_state_timer += delta
			if _chasing and p != null and _cooldown_left <= 0.0 and is_on_floor() and _can_attack() \
					and absf(p.global_position.x - global_position.x) <= detect_range:
				_enter_warn(p)
		State.WARN:
			_state_timer += delta
			if _state_timer >= warn_time:
				_start_charge()
		State.CHARGE:
			_state_timer += delta
			if absf(global_position.x - _charge_start_x) >= charge_distance \
					or _state_timer >= charge_max_time or _blocked_ahead():
				_enter_skid()
		State.SKID:
			_state_timer += delta
			if _state_timer >= skid_time:
				_enter_idle()
		State.HURT:
			pass

	# 根缚定身：压制主动水平移动（巡逻/追击/冲锋不再横冲）。
	# 放在 move_and_slide() 之前、且在所有速度写入之后，
	# 这样重力与竖直速度不受影响——空中的敌人中招后仍会正常落地。
	EnemyRoot.clamp_movement(self)

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

	# 贴身接触伤害（冲锋期间只认冲锋判定，避免 10 和 20 叠在一起）
	if state != State.CHARGE:
		_check_touch_damage(p)

	# --- 动画 ---
	if state == State.IDLE:
		var moving := absf(velocity.x) > 0.1
		_play("walk" if moving else "idle")
	# 警告帧要定格在"低头"，不推进
	if state != State.WARN:
		_advance_anim(delta)

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 只压制水平速度：重力、落地判定、受伤与死亡流程都照常，空中的敌人中招后仍会落地。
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
	SfxManager.play("boar_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	_enter_hurt()

# --- 状态切换 ---
func _enter_idle() -> void:
	state = State.IDLE
	_state_timer = 0.0
	sprite.modulate = Color.WHITE
	_play("idle")

func _enter_warn(p: Node2D) -> void:
	state = State.WARN
	_state_timer = 0.0
	velocity.x = 0.0
	# 锁定方向：警告时朝玩家，之后冲锋不再拐弯
	var dir := signf(p.global_position.x - global_position.x)
	if dir != 0.0:
		_facing = dir
	# 冲锋第 1 帧：低头蓄势
	_play("charge")
	SfxManager.play("boar_warn", global_position, 1.0, -4.0)
	# 蓄力发光（可读前摇）
	sprite.modulate = Color(1.5, 1.35, 0.7)
	print("[野猪 %s] 低头警告 %.2fs，朝%s" % [name, warn_time, "右" if _facing > 0.0 else "左"])

func _start_charge() -> void:
	state = State.CHARGE
	_state_timer = 0.0
	_charge_start_x = global_position.x
	_charge_hit_done = false
	sprite.modulate = Color.WHITE
	_set_hitbox(true)
	_play("charge", true)
	SfxManager.play("boar_charge", global_position, 1.0, -2.0)
	print("[野猪 %s] 冲锋（%d 伤害，方向 %s）" % [name, charge_damage, "右" if _facing > 0.0 else "左"])

func _enter_skid() -> void:
	state = State.SKID
	_state_timer = 0.0
	velocity.x = 0.0
	_set_hitbox(false)
	_cooldown_left = attack_cooldown
	sprite.modulate = Color.WHITE
	_play("idle")
	print("[野猪 %s] 冲锋结束，停顿 %.2fs，冷却 %.1fs" % [name, skid_time, attack_cooldown])

func _enter_hurt() -> void:
	# 受击打断警告/冲锋（冲锋会立刻收住）
	state = State.HURT
	_state_timer = 0.0
	velocity.x = 0.0
	_set_hitbox(false)
	_play("hurt", true)
	sprite.modulate = Color(1.25, 0.85, 0.85)
	print("[野猪 %s] 受击，剩余 HP %d" % [name, hp])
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
	SfxManager.play("boar_death", global_position, 1.0, -1.0)
	_play("death", true)
	print("[野猪 %s] 死亡，0.15s 后走掉落表 %s" % [name, DROP_TABLE_ID])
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

## 冲锋撞中玩家（判定只在冲锋期间开着，命中一次即关闭）
func _on_hit_body_entered(body: Node) -> void:
	if not _alive or _charge_hit_done:
		return
	if not body.has_method("receive_enemy_hit") and not body.has_method("take_damage"):
		return
	_charge_hit_done = true
	_set_hitbox(false)
	# 兼容伤害入口：刺猬时间免伤+等额反伤由玩家侧结算，self=敌人根节点
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", charge_damage, self)
	elif body.has_method("take_damage"):
		body.call("take_damage", charge_damage)

## 贴身接触伤害（挨着就掉 10，玩家有无敌帧不会连扣）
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

## 冲锋途中撞墙或前方断崖 → 收住
func _blocked_ahead() -> bool:
	if is_on_wall():
		return true
	return not _has_floor_ahead(_facing)

## 自己推进帧动画：帧高不一致（冲锋帧带尘土、死亡帧摊平），
## 手动设 frame 并按每帧 region 高度补 offset，让内容底边永远压在脚底。
func _play(anim: String, restart := false) -> void:
	if sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim):
		return
	if anim == _anim and not restart:
		return
	_anim = anim
	_anim_frame = 0
	_anim_time = 0.0
	sprite.animation = anim
	# 各状态按本体高度归一（STATE_SCALE），待机/冲锋/受击与走路一样大；
	# 脚底对齐公式用的是同一个 scale，换缩放不会错位
	var s := float(STATE_SCALE.get(anim, 0.3))
	sprite.scale = Vector2(s, s)
	sprite.pause()
	_apply_frame()

func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var tex := sprite.sprite_frames.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex == null:
		return
	var h := tex.region.size.y
	# 用 position 不用 offset：AnimatedSprite2D 的 offset 会被节点自身的 scale 再缩一次，
	# 结果脚底整体上飘、看着悬空。position 在父节点坐标系，不受自身 scale 影响，底边能真正落在脚底。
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
	# 按 SpriteFrames 里每帧自己的 duration 算时长（duration / fps）。
	# charge 的第 1 幅是"低头蓄势"，duration 调小后它只在起跑前一闪，奔跑衔接更连贯。
	var step := _frame_step(_anim, _anim_frame, fps)
	_anim_time += delta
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
		step = _frame_step(_anim, _anim_frame, fps)

## 某帧的停留秒数（duration / fps），duration 缺失时退回 1/fps
func _frame_step(anim: String, idx: int, fps: float) -> float:
	var d := sprite.sprite_frames.get_frame_duration(anim, idx)
	if d <= 0.0:
		return 1.0 / fps
	return d / fps

## 前方 dir 方向一小段距离内是否还有地面（巡逻/冲锋不跳坑）。
## 注意：new_forest 的主地面是 TileMapLayer，射线命中的 collider 是 TileMapLayer 节点
## 而不是 StaticBody2D；若用 "is StaticBody2D" 判定，所有地面探测都返回 false——
## 表现为巡逻原地折返、追击站住不动、冲锋起步即被"前方断崖"收住。
## exclude 已排除自己；只排除角色（CharacterBody2D），TileMapLayer/StaticBody2D 都算地面。
## 斜坡感知的前方地面探测（交给 EnemySlope 统一处理，避免把坡面误判成断崖）
func _has_floor_ahead(dir: float) -> bool:
	return EnemySlope.has_floor_ahead(self, dir, EDGE_PROBE_X, FOOT_OFFSET, FLOOR_MASK)

## 只有玩家站在同一平台上才追；掉下去或在对面平台就回巡逻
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
		State.WARN:
			return "低头警告"
		State.CHARGE:
			return "冲锋"
		State.SKID:
			return "冲完停顿"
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
