class_name PetMossEnemy
extends CharacterBody2D
## 苔藓灵宠·敌对形态（pet_moss_enemy）：滚动碾压型敌对灵宠（enemy-rules.md §7.1）。
## 数值（需求表）：
##   画布 32x32；生命 40；同屏 1；碾压 20；贴身接触 5。
##   卷曲预警 0.4s（待机最后 1 帧发光）→ 滚动撞人；
##   滚动带轻微追踪修正（每 0.3s 朝玩家方向偏一下），撞墙反弹继续滚一段；
##   停下 0.5s 是输出窗口（40 血 / 旧铁剑 10 = 4 刀），攻击冷却 2.2s。
##   玩家跳起可躲（滚动判定只有贴地一小条）。
##   帧规格 待机4 / 滚动6 / 滚动攻击4 / 受击2 / 死亡4，
##   本体帧全部取自 assets/sprites/enemies/moss_minion_sheet.png
##   （AtlasTexture 取 region，已排除标注文字/分隔线/地面参考线，没有切新图）。
##   死亡掉落的灵宠蛋贴图另取 pet_moss_egg__spritesheet.png 左上角第 1 帧，
##   由 scenes/combat/drop_spawner.gd 的灵宠蛋特例负责（见 §7 约定）。
##
## 与野猪冲锋的区别（需求表 §7.1）：
##   野猪"低头警告 → 直线猛冲 → 冲完回头停"，弹道完全可预判；
##   苔藓灵宠"卷曲发光 → 追踪修正滚动 → 撞墙反弹"，弹道不可完全预判，考起跳时机。
##
## 状态机：IDLE -> WINDUP(0.4s) -> ROLL_ATK -> SKID(0.5s) -> IDLE(冷却 2.2s)
##         受击进 HURT（可打断预警/滚动）；死亡进 DEATH，
##         0.15s 后发 drop_requested 和 died（enemy-rules.md §4）。
##
## 信号约定（enemy-rules.md §8.2）：
##   drop_requested(drop_table_id, 死亡位置, enemy_id, is_boss) -> 掉落生成器
##   died(enemy_id, is_boss)                                    -> 关卡统计
## 灵宠特殊约定（§7）：
##   死亡固定掉 1 个灵宠蛋，不走掉落表 -> drop_requested 的表 id 直接传 "pet_moss_egg"，
##   由关卡侧生成蛋拾取物（保留 60s）；"pet_moss_enemy" 不参与 Boss 门"普通小怪清零"统计。

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "pet_moss_enemy"
const EGG_ITEM_ID := "pet_moss_egg"   # 死亡固定掉的灵宠蛋（不走掉落表）

# --- 数值 ---
@export var max_hp: int = 40
@export var touch_damage: int = 5            # 贴身接触伤害
@export var roll_damage: int = 20            # 滚动碾压伤害
@export var windup_time: float = 0.4         # 卷曲预警（待机最后 1 帧发光）
@export var roll_speed: float = 170.0        # 滚动速度（减速过后的中速滚动）
@export var roll_time: float = 1.2           # 一次滚动的基础时长（减速后加长，保证还能滚到玩家跟前）
@export var recoil_time: float = 0.3         # 撞到玩家后的退避时长
@export var recoil_speed: float = 90.0       # 撞到玩家后的退避速度（大幅低于滚动，退一小步就停）
@export var bounce_bonus: float = 0.4        # 撞墙反弹后额外继续滚的时长
@export var max_bounces: int = 3             # 最多反弹次数（防无限弹）
@export var max_roll_time: float = 2.2       # 滚动兜底时长
@export var correct_interval: float = 0.3    # 追踪修正间隔（朝玩家方向偏一下）
@export var skid_time: float = 0.5           # 停下硬直（玩家的输出窗口）
@export var attack_cooldown: float = 2.2     # 两次滚动攻击间隔
@export var hurt_stun: float = 0.15          # 受击硬直
@export var detect_range: float = 200.0      # 进这个距离就卷曲预警
@export var aggro_range: float = 600.0       # 追踪修正的有效范围
@export var hurt_cooldown: float = 0.8       # 受击打断滚动后，重新起手的等待
@export var gravity: float = 980.0

# --- 本体尺寸与地形 ---
# 脚底规则与玩家/史莱姆/野猪一致：碰撞体居中，脚底 = 节点 y + 半高（32/2 = 16）
const BODY_HALF_W := 16.0
const BODY_HEIGHT := 32.0
const FOOT_OFFSET := 16.0
# 帧内容最高约 141px → 0.23 显示成 32px（32x32 画布）；改体型只改 tscn 里的 scale
const SPRITE_SCALE := 0.23
const SPRITE_SINK := 4.0    # 精灵下压量：贴住可视草地上边缘（碰撞顶面比草地高约 4px）
const FLOOR_MASK := 3        # 地形 layer 2（兼容 layer 1）
const PLATFORM_TOLERANCE := 16.0

enum State { IDLE, WINDUP, ROLL_ATK, RECOIL, SKID, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var hit_box: Area2D = $HitBox

var hp: int = 40
var state: State = State.IDLE
var _state_timer: float = 0.0
var _cooldown_left: float = 0.0
var _alive: bool = true
var _chasing: bool = false
var _facing: float = 1.0
var _roll_dir: float = 1.0           # 本次滚动的方向（追踪修正会改写）
var _roll_time_left: float = 0.0     # 滚动剩余时长（反弹会加时）
var _bounce_count: int = 0
var _correct_timer: float = 0.0      # 追踪修正计时
var _roll_hit_done: bool = false     # 一次滚动只结算一次碾压
var _anim: String = ""
var _anim_frame: int = 0
var _anim_time: float = 0.0

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	hit_box.body_entered.connect(_on_hit_body_entered)
	_set_hitbox(false)
	_play("idle")

func _physics_process(delta: float) -> void:
	if not _alive:
		return
	if _cooldown_left > 0.0:
		_cooldown_left -= delta

	# 重力（滚动撞墙反弹后贴地继续；滚下平台就落下去接着滚）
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
		State.ROLL_ATK:
			# 中速滚动；追踪修正每 0.3s 才偏一次方向，弹道不能被完全预判
			velocity.x = _roll_dir * roll_speed
		State.RECOIL:
			# 撞到玩家后小幅退避：越退越慢（90→0），只退开一小步，不再从玩家身上穿过去
			var k := clampf(1.0 - _state_timer / recoil_time, 0.0, 1.0)
			velocity.x = _roll_dir * recoil_speed * k
		_:
			# IDLE / WINDUP / SKID / HURT：站定
			velocity.x = 0.0

	sprite.flip_h = _facing < 0.0

	# --- 状态推进 ---
	match state:
		State.IDLE:
			if _chasing and p != null and _cooldown_left <= 0.0 and is_on_floor() \
					and d <= detect_range:
				_enter_windup(p)
		State.WINDUP:
			_state_timer += delta
			if _state_timer >= windup_time:
				_start_roll(p)
		State.ROLL_ATK:
			_roll_tick(delta, p)
		State.RECOIL:
			_state_timer += delta
			if _state_timer >= recoil_time:
				_enter_skid()
		State.SKID:
			_state_timer += delta
			if _state_timer >= skid_time:
				_enter_idle()

	move_and_slide()

	# 贴身接触伤害（滚动/退避期间只认碾压判定，避免 5 和 20 叠在一起）
	if state != State.ROLL_ATK and state != State.RECOIL:
		_check_touch_damage(p)

	# --- 动画 ---
	match state:
		State.IDLE:
			_play("idle")
			_advance_anim(delta)
		State.ROLL_ATK:
			_play("attack" if not is_on_floor() else "roll")
			_advance_anim(delta)
		State.RECOIL:
			# 退避时还是团成一团往后退，继续播滚动帧
			_play("roll")
			_advance_anim(delta)
		State.WINDUP:
			# 卷曲预警：定格在"待机最后 1 帧发光"，不推进
			pass
		State.SKID, State.HURT:
			_advance_anim(delta)

## 玩家/灵宠/其他伤害统一入口（enemy-rules.md §1 / §8.1）；受击可打断滚动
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
	_state_timer = 0.0
	sprite.modulate = Color.WHITE
	_play("idle")

## 卷曲预警 0.4s：定格"待机最后 1 帧"并加发光（可读前摇）
func _enter_windup(p: Node2D) -> void:
	state = State.WINDUP
	_state_timer = 0.0
	velocity.x = 0.0
	# 预警时朝玩家，之后滚动靠追踪修正慢慢对齐
	var dir := signf(p.global_position.x - global_position.x)
	if dir != 0.0:
		_facing = dir
	_roll_dir = dir if dir != 0.0 else _facing
	# 定格待机最后 1 帧（帧里自带光点）+ 发光 modulate
	_play("idle", true)
	var last := sprite.sprite_frames.get_frame_count("idle") - 1
	_anim_frame = last
	_apply_frame()
	sprite.modulate = Color(1.45, 1.6, 1.0)
	print("[苔藓灵宠 %s] 卷曲预警 %.1fs，朝%s" % [name, windup_time, "右" if _roll_dir > 0.0 else "左"])

func _start_roll(_p: Node2D) -> void:
	state = State.ROLL_ATK
	_state_timer = 0.0
	_roll_time_left = roll_time
	_bounce_count = 0
	_correct_timer = 0.0
	_roll_hit_done = false
	sprite.modulate = Color.WHITE
	_set_hitbox(true)
	_play("attack", true)
	print("[苔藓灵宠 %s] 滚动碾压（%d 伤害，方向 %s）" % [name, roll_damage, "右" if _roll_dir > 0.0 else "左"])

## 滚动推进：追踪修正 + 撞墙反弹 + 到时停下
func _roll_tick(delta: float, p: Node2D) -> void:
	_roll_time_left -= delta
	# 追踪修正：每 0.3s 朝玩家方向偏一下（轻微修正，不是锁定）
	if p != null and _d_within(p, aggro_range):
		_correct_timer += delta
		if _correct_timer >= correct_interval:
			_correct_timer = 0.0
			var want := signf(p.global_position.x - global_position.x)
			if want != 0.0 and want != _roll_dir:
				_roll_dir = want
				print("[苔藓灵宠 %s] 追踪修正，改朝%s" % [name, "右" if _roll_dir > 0.0 else "左"])
	# 撞墙反弹：反向继续滚一段
	if is_on_wall():
		if _bounce_count < max_bounces:
			_bounce_count += 1
			_roll_dir = -_roll_dir
			_roll_time_left = minf(_roll_time_left + bounce_bonus, max_roll_time)
			print("[苔藓灵宠 %s] 撞墙反弹（第 %d 次），继续滚 %.1fs" % [name, _bounce_count, _roll_time_left])
		else:
			_roll_time_left = 0.0
	_facing = _roll_dir
	if _roll_time_left <= 0.0:
		_enter_skid()

## 撞到玩家后：不再从玩家身上穿过，而是背向玩家小幅退开一小步，退完进入停下（给玩家输出窗口）
func _enter_recoil(from_body: Node2D) -> void:
	state = State.RECOIL
	_state_timer = 0.0
	var away := signf(global_position.x - from_body.global_position.x)
	if away == 0.0:
		away = -_facing
	_roll_dir = away
	_facing = away
	_set_hitbox(false)
	print("[苔藓灵宠 %s] 撞到玩家，小幅退避（%.1fs），朝%s" % [name, recoil_time, "右" if away > 0.0 else "左"])

func _enter_skid() -> void:
	state = State.SKID
	_state_timer = 0.0
	velocity.x = 0.0
	_set_hitbox(false)
	_cooldown_left = attack_cooldown
	sprite.modulate = Color.WHITE
	_play("idle")
	print("[苔藓灵宠 %s] 停下 %.1fs（输出窗口），冷却 %.1fs" % [name, skid_time, attack_cooldown])

func _enter_hurt() -> void:
	# 受击打断预警/滚动（需求表：受击可打断滚动）
	state = State.HURT
	_state_timer = 0.0
	velocity.x = 0.0
	_set_hitbox(false)
	_cooldown_left = hurt_cooldown
	_play("hurt", true)
	sprite.modulate = Color(1.25, 0.85, 0.85)
	print("[苔藓灵宠 %s] 受击，剩余 HP %d" % [name, hp])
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
	_play("death", true)
	print("[苔藓灵宠 %s] 死亡，0.15s 后掉 %s" % [name, EGG_ITEM_ID])
	# 0.15s 后发掉落通知（enemy-rules.md §4 / §7：固定掉 1 个灵宠蛋，不走掉落表）
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		# 掉落位置给脚底（和玩家/掉落生成器的对齐规则一致）
		drop_requested.emit(EGG_ITEM_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	# 死亡 4 帧 × 0.125s ≈ 0.5s 后消失
	await get_tree().create_timer(0.55).timeout
	queue_free()

## 滚动撞中玩家（判定只在滚动期间开着，命中一次即关闭；玩家跳起可躲）
func _on_hit_body_entered(body: Node) -> void:
	if not _alive or state != State.ROLL_ATK or _roll_hit_done:
		return
	if not body.has_method("take_damage"):
		return
	_roll_hit_done = true
	_set_hitbox(false)
	# 注：玩家当前实现是 take_damage(amount) 单参数，这里只传伤害
	body.take_damage(roll_damage)
	# 撞中即退：伤害结算完立刻掉头小幅退开，不穿过玩家继续滚
	_enter_recoil(body)

## 贴身接触伤害（挨着就掉 5，玩家有无敌帧不会连扣）
func _check_touch_damage(p: Node2D) -> void:
	if p == null or not p.has_method("take_damage"):
		return
	var mine := Rect2(
		global_position.x - BODY_HALF_W,
		_self_foot_y() - BODY_HEIGHT,
		BODY_HALF_W * 2.0,
		BODY_HEIGHT
	)
	if not _body_rect(p).intersects(mine):
		return
	p.take_damage(touch_damage)

# --- 工具 ---
func _set_hitbox(on: bool) -> void:
	hit_box.set_deferred("monitoring", on)

func _d_within(p: Node2D, dist: float) -> bool:
	return global_position.distance_to(p.global_position) <= dist

## 自己推进帧动画：帧尺寸不一（滚动行带旋风、死亡行破壳），
## 手动设 frame 并按每帧 region 高度补位置，让内容底边永远压在脚底。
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
	# 用 position 不用 offset（同野猪）：AnimatedSprite2D 的 offset 会被节点 scale 再缩一次，
	# position 在父节点坐标系，不受自身 scale 影响，底边能真正落在脚底。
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

## 只有玩家在同一平台附近才起手（掉下去/隔太高就回待机）；滚动中的追踪修正只看水平距离
func _update_chase_state(p: Node2D, d: float) -> void:
	if p == null or d > aggro_range:
		_chasing = false
		return
	var dy := _foot_y(p) - _self_foot_y()
	if _chasing:
		_chasing = dy <= PLATFORM_TOLERANCE
	else:
		_chasing = absf(dy) <= PLATFORM_TOLERANCE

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
			return "卷曲预警"
		State.ROLL_ATK:
			return "滚动碾压"
		State.RECOIL:
			return "撞击退避"
		State.SKID:
			return "停下(输出窗口)"
		State.HURT:
			return "受击"
		State.DEATH:
			return "死亡"
		_:
			return "待机" if not _chasing else "锁定玩家"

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
			var dist := global_position.distance_to((n as Node2D).global_position)
			if dist < best_d:
				best_d = dist
				best = n
	return best
