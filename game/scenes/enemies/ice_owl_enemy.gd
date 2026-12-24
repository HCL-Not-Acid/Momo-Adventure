class_name IceOwlEnemy
extends CharacterBody2D
## 雪鸮 `ice_owl`（第二关冰雪遗迹，enemy-rules-ice.md §3.5）：飞行俯冲型小怪。
## 画布 32×32、生命 45、俯冲 10 / 接触 10、同屏 2–3；飞行单位，不落地、碰撞层不与地形互撞。
## 地形避让：飞行位移统一走 _fly_move——在脚下地表面上保持安全间隙（不钻到地平面以下），
##   水平方向遇悬空岩体/台沿/墙体挡路时探测上下通路：悬空障碍从下方或上方绕过去，落地高墙向上翻过去，
##   上方也被挡则后退一点，不会卡死在障碍里。
##
## 动画（5 张独立素材图，各状态统一画布 + 按状态缩放，切状态不忽大忽小）：
##   idle 4 帧循环（盘旋悬停待机）/ walk 6 帧循环（盘旋对位、拉升）
##   / attack 4 帧（帧 0-1 前摇收拢翅膀、帧 2-3 俯冲）/ hurt 2 帧 / death 4 帧单次
##
## 状态机与优先级：死亡 DEATH 屏蔽一切；受击 HURT 可打断前摇/俯冲/游走；
##   攻击（WINDUP 0.3s → DIVE 0.5s 放慢）> 飞行（WALK / LOW_ROAM / ROAM）> 待机 IDLE。
## 完整流程：idle（仅长时间未发现玩家时悬停）→ walk（飞行动作水平对位）
##   → 进入 attack_range 后 attack（0.3s 前摇 + 0.5s 慢速俯冲）
##   → 不立即拉高：保持低高度近身，LOW_ROAM 左右飞 0.8–1.5s 后再俯冲，
##     这样重复 2~3 次低空连击（游走范围 ±110px，不太贴玩家）
##   → 用 walk 飞行动作限速 100px/s 飞回玩家头顶 80px 盘旋层（不滑行）
##   → 高空 ROAM 小幅左右飞行 0.8–1.5s → walk 对位到 90px 内才俯冲 → 下一轮；
##   不插固定冷却，玩家跑远时也用飞行动作追。
##
## 垂直规则：只水平跟随玩家，垂直高度固定在玩家头顶 80px 盘旋层（玩家落地时按当前地面更新；
##   玩家起跳时冻结高度，绝不跟着上飞）；玩家跑太快时也用 walk 飞行动作追，不滑行/瞬移。
## 受击判定恒开：Hurtbox 在 layer 4、monitorable 恒为 true（hover/walk/windup/dive/rise/roam），
##   与 DiveHitbox 完全独立；俯冲与拉升低位仍可被打，只有死亡才关闭。
## 受击：take_damage 打断当前动作，hurt 0.3s 闪烁硬直，结束进 ROAM 不直接补俯冲；
##   同一攻击只结算一次（0.08s 命中保护 + 玩家无敌帧）。
## 死亡：血量归零关碰撞/判定，death 4 帧单次播完消失；开始 0.15s 后发 drop_requested / died，
##   掉落表 drop_owl_ice_01（经验晶片必掉 1-2、血瓶 50%、金币 30%），由掉落生成器投影到地面。
##
## 判定约定：本体 layer=0/mask=0（飞行，不挡地形也不被地形挡）；
##   DiveHitbox 只在俯冲帧 monitoring=true，命中一次即关，伤害走玩家 take_damage。

signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "ice_owl"
const DROP_TABLE_ID := "drop_owl_ice_01"

# --- 数值（需求表）---
@export var max_hp: int = 45
@export var touch_damage: int = 5           # 贴身接触伤害
@export var dive_damage: int = 5            # 俯冲伤害
@export var windup_time: float = 0.3        # 前摇（收拢翅膀，可读招）
@export var dive_time: float = 0.65         # 俯冲时长（再放慢，给玩家躲避窗口）
@export var rise_time: float = 1.0          # 低空连击结束后限速飞行回 80px 盘旋层（放慢、不滑行）
@export var rise_speed: float = 75.0        # 拉升飞行速度（整体减速，px/s）
@export var hurt_stun: float = 0.3          # 受击硬直
@export var detect_range: float = 260.0     # 仇恨范围（缩短：更靠近玩家才开始追击）
@export var attack_range: float = 90.0      # 高空对位到玩家更近才俯冲攻击
@export var hover_height: float = 80.0      # 玩家头顶 80px 盘旋层（拉升回位高度）
@export var hover_speed: float = 90.0       # 水平对位/玩家跑太快时的飞行速度（整体减速）
@export var roam_time_min: float = 0.8      # 拉升后随机左右飞行时长下限
@export var roam_time_max: float = 1.5      # 拉升后随机左右飞行时长上限
@export var roam_speed_min: float = 50.0    # 游走速度随机范围（整体减速）
@export var roam_speed_max: float = 85.0

## 高空游走范围小（便于对位俯冲），低空连击时飞远一点、不要太贴着玩家；
## 玩家跑出对应范围时改用 walk 飞行动作追，不滑行/瞬移
const ROAM_OFFSET_X := 55.0
const ROAM_CHASE_GAP := 90.0
const LOW_ROAM_OFFSET_X := 110.0
const LOW_ROAM_CHASE_GAP := 150.0
const LOST_PLAYER_IDLE_TIME := 3.0          # 长时间未发现玩家才回 idle 悬停
const ROAM_BOB := 2.0

# --- 地形避让（飞行也不穿地形/不钻到地面以下）---
const TERRAIN_MASK := 2                    # 只打地形层（layer 2），不把玩家/敌人当地面
const BODY_CLEARANCE := 8.0                # 鸟体底边（节点 y+16）与下方地面顶面的最小间隙
const GROUND_PROBE_DOWN := 320.0           # 向下找地面的最长距离（越过深坑找不到地面则不限制高度）
const CLIMB_SPEED := 130.0                 # 遇到障碍/台沿时绕行的抬升/下降速度
const GROUND_STEP_TOL := 1.0               # 缓坡/平地每帧地面限高抬升的容差，超过即视为障碍
const DETOUR_MAX := 140.0                  # 横移被挡时，上下探测通路的范围
const DETOUR_STEP := 4.0                   # 上下探测通路的采样步长

# --- 本体（32×32，节点原点在身体中心）---
const BODY_HALF_W := 16.0
const BODY_HALF_H := 16.0
const FOOT_OFFSET := 16.0      # 本体半高，用于同平台地面探测
const FLOOR_MASK := 3          # 地形 layer 2（兼容 layer 1）
const CANVAS_DISPLAY_H := 32.0              # 每状态画布统一映射到 32px 高，本体/碰撞/显示都是 32px
# 各状态画布高度（= ice_owl_frames.tres 里该状态所有帧共用的 region 高度）：
# 新素材（*_spritesheet.png）重新分割后画布尺寸变了，缩放要跟着改，否则各状态体型忽大忽小。
const FRAME_H := {
	"idle": 367.0, "walk": 254.0, "attack": 361.0, "hurt": 511.0, "death": 336.0
}

const FRAMES := preload("res://scenes/enemies/ice_owl_frames.tres")
const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")
const EnemyEngagement := preload("res://scenes/enemies/enemy_engagement.gd")

enum State { IDLE, WALK, WINDUP, DIVE, LOW_ROAM, RISE, ROAM, HURT, DEATH }

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D
@onready var hurt_box: Area2D = $Hurtbox
@onready var dive_box: Area2D = $DiveHitbox

var hp: int = max_hp
var state: State = State.IDLE
var _state_timer: float = 0.0
var _hurt_guard: float = 0.0
var _alive: bool = true
var _chasing: bool = false
var _engaged: bool = false # 是否已进入相机画面（入画后才允许起手攻击）
var _facing: float = 1.0
var _anim: String = ""
var _anim_frame: int = 0
var _anim_time: float = 0.0
var _bob_time: float = 0.0
var _home_pos: Vector2
var _hover_y: float = 0.0             # 固定盘旋层高度，只随玩家落地平台更新，起跳时不变
var _hover_layer_set: bool = false
var _dive_from: Vector2
var _dive_to: Vector2
var _rise_from: Vector2
var _rise_to: Vector2
var _dive_hit_done: bool = false
var _roam_duration: float = 0.0
var _roam_dir: float = 1.0
var _roam_speed: float = 95.0
var _roam_hover_at: float = 0.0       # 游走中穿插的短暂悬停（idle 1~2 帧过渡）
var _roam_hover_dur: float = 0.0
var _roam_anchor_x: float = 0.0       # 本次随机游走的中心 x
var _roam_base_y: float = 0.0         # 切入游走瞬间的实际高度：保证状态切换位置连续
var _roam_bob_time: float = 0.0       # 游走自己的浮动相位（从 0 起，第一帧不跳）
var _low_phase_active: bool = false
var _low_dive_count: int = 0
var _low_dives_target: int = 2        # 本次低空连击的俯冲次数（随机 2~3）
var _lost_player_time: float = 0.0   # 未发现玩家累计时长：够久才回 idle 悬停
var _probe_shape: RectangleShape2D = null  # 地形避让复用的形状查询矩形

func _ready() -> void:
	hp = max_hp
	_home_pos = global_position
	_hover_y = global_position.y
	add_to_group("enemies")
	add_to_group("attack_targets")
	dive_box.body_entered.connect(_on_dive_body_entered)
	_set_dive_hitbox(false)
	# 受击判定独立于攻击判定：除死亡外全程开启，俯冲低位/拉升初期同样可被打
	hurt_box.monitorable = true
	_play("idle")
	# 头顶血条：32 宽体 → 40px，头顶 = -BODY_HALF_H
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(40.0, BODY_HALF_H)
	add_child(bar)

func _physics_process(delta: float) -> void:
	if not _alive:
		_advance_anim(delta)   # 死亡动画仍要播完
		return
	if _hurt_guard > 0.0:
		_hurt_guard -= delta
	_bob_time += delta

	# 根缚定身：飞行敌人靠 global_position 直接位移，没有 velocity.x 可压制，
	# 所以这里记住定身起点的位置，等状态机跑完后再把位置还原回去，
	# 抵消这一帧里所有主动位移（悬停/游走/拉升/俯冲都动不了）。
	# 死亡流程不受影响（上面已提前 return）。
	var rooted := EnemyRoot.is_rooted(self)
	var root_anchor := global_position

	var p := _nearest_player()
	var d := INF
	if p != null:
		d = global_position.distance_to(p.global_position)
	# 飞行单位不受平台阻隔：只要玩家在仇恨范围内就追击，不因中间隔着平台而停住。
	# （地面怪才用 on_same_platform 限制跨层追击；雪鸮会飞，平台挡不住它。）
	_chasing = p != null and d <= detect_range
	if _chasing:
		_lost_player_time = 0.0
	else:
		_lost_player_time += delta
	_update_hover_layer(p)

	# 自动播放只用于 idle/walk/roam/death；前摇/俯冲/受击由状态时间精确指定帧
	if state == State.IDLE or state == State.WALK or state == State.RISE \
			or state == State.ROAM or state == State.LOW_ROAM or state == State.DEATH:
		if not ((state == State.ROAM or state == State.LOW_ROAM) and _is_roam_hovering()):
			_advance_anim(delta)

	if rooted:
		global_position = root_anchor

	match state:
		State.IDLE:
			_hover_move(p, delta)
			_face_player(p)
			if _chasing:
				_enter_walk()
		State.WALK:
			# 玩家跑太快也用 walk 飞行动作追（_hover_move 限速，不滑行/瞬移）
			_hover_move(p, delta)
			_face_player(p)
			if _lost_player_time >= LOST_PLAYER_IDLE_TIME:
				_enter_idle()
			elif p != null and _chasing \
					and absf(global_position.x - p.global_position.x) <= attack_range:
				_enter_windup(p)
		State.WINDUP:
			# 前摇 0.3s：悬停收拢翅膀、身体朝玩家方向压低，attack 帧 0→1
			_state_timer += delta
			_show_frame("attack", 0 if _state_timer < windup_time * 0.5 else 1)
			if _state_timer >= windup_time:
				_enter_dive(p)
		State.DIVE:
			# 放慢俯冲：朝锁定位置直线扎下，attack 帧 2→3，判定只在此时开；
			# 走 _fly_move：不扎进地面，途中遇台沿/平台挡路会向上绕行
			_state_timer += delta
			_show_frame("attack", 2 if _state_timer < dive_time * 0.5 else 3)
			var t := clampf(_state_timer / dive_time, 0.0, 1.0)
			var desired := _dive_from.lerp(_dive_to, t)
			var move := desired - global_position
			var max_step := (_dive_from.distance_to(_dive_to) / maxf(dive_time, 0.001)) * delta * 1.5
			move = move.limit_length(max_step)
			_fly_move(move.x, move.y, delta, CLIMB_SPEED)
			if _state_timer >= dive_time:
				# 不立即拉高：转入低空近身游走，重复 2~3 次后再拉升
				_enter_low_roam(p)
		State.LOW_ROAM:
			# 低空近身游走 0.8–1.5s：保持俯冲后的低高度，左右飞后再次俯冲；
			# 连击够 2~3 次才拉升回 80px
			_state_timer += delta
			_roam_step(p, delta)
			if _lost_player_time >= LOST_PLAYER_IDLE_TIME:
				_enter_idle()
			elif _state_timer >= _roam_duration:
				if _low_dive_count >= _low_dives_target or p == null or not _chasing:
					_enter_rise(p)
				else:
					_enter_windup(p)
		State.RISE:
			# 低空连击结束：用 walk 飞行动作限速飞回玩家头顶 80px 盘旋层，不滑行/瞬移；
			# 途中遇台沿/平台向上绕行，不穿进地形
			_state_timer += delta
			var step := rise_speed * delta
			var move := (_rise_to - global_position).limit_length(step)
			# 飞行中轻微上下浮动，避免直线滑行感
			move.y += sin(_bob_time * 5.0) * 0.8
			_fly_move(move.x, move.y, delta, CLIMB_SPEED)
			if global_position.distance_to(_rise_to) <= 2.0 or _state_timer >= rise_time:
				# 不做任何位置修正：游走阶段以这一帧的实际位置为基准，保证切换无缝
				_enter_roam(p)
		State.ROAM:
			# 拉升后随机左右飞行 0.8–1.5s，结束回 walk 重新对位，再进前摇
			_state_timer += delta
			_roam_step(p, delta)
			if _lost_player_time >= LOST_PLAYER_IDLE_TIME:
				_enter_idle()
			elif _state_timer >= _roam_duration:
				_enter_walk()
		State.HURT:
			# 受击 0.3s：闪烁硬直、悬停不动，hurt 帧 0→1；结束回原来高度的游走，不立刻补俯冲
			_state_timer += delta
			_show_frame("hurt", 0 if _state_timer < hurt_stun * 0.5 else 1)
			if _state_timer >= hurt_stun:
				sprite.modulate = Color.WHITE
				if _low_phase_active:
					_enter_low_roam(p)
				else:
					_enter_roam(p)
		State.DEATH:
			pass

	# 根缚定身收尾：把状态机这一帧造成的位置改动（悬停/游走/拉升/俯冲）一并还原，
	# 保证定身期间飞行敌人完全停在原地。
	if rooted:
		global_position = root_anchor

	# 贴身接触伤害：俯冲期间只认俯冲判定，避免 5+5 叠伤；玩家无敌帧防连扣
	if state != State.DIVE:
		_check_touch_damage(p)

## 根缚定身（苔藓玩家2 / 苔藓伙伴的根须命中效果）：定住 duration 秒，期间不能主动移动。
## 飞行敌人靠位置位移飞行，这里靠 _physics_process 内的位置还原冻结住它。
func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)

# --- 状态切换 ---
func _enter_walk() -> void:
	state = State.WALK
	_state_timer = 0.0
	_play("walk")
	print("[雪鸮 %s] 盘旋对位（walk）" % name)

func _enter_windup(p: Node2D) -> void:
	if not _can_attack():
		return
	state = State.WINDUP
	_state_timer = 0.0
	_face_player(p)
	_show_frame("attack", 0)
	print("[雪鸮 %s] 前摇 %.1fs（收拢翅膀，锁定朝%s）" % [name, windup_time, "右" if _facing > 0.0 else "左"])

func _enter_dive(p: Node2D) -> void:
	state = State.DIVE
	_state_timer = 0.0
	_dive_hit_done = false
	_dive_from = global_position
	# 锁定前摇结束瞬间玩家所在位置：直扎下可起跳/横移躲开；
	# 目标高度不低于盘旋层——玩家即使起跳到雪鸮上方也绝不向上追飞
	_dive_to = p.global_position if p != null else _dive_from + Vector2(0, 100.0)
	_dive_to.y = maxf(_dive_to.y, _hover_y)
	# 绝不扎到地平面以下：目标中心高度不得低于落点脚下地面的安全高度（脚下无地面则不限制）
	var ground_limit := _center_y_limit(_dive_to.x, minf(_dive_from.y, _dive_to.y))
	if not is_nan(ground_limit) and _dive_to.y > ground_limit:
		_dive_to.y = ground_limit
	_set_dive_hitbox(true)
	_show_frame("attack", 2)
	print("[雪鸮 %s] 俯冲 %.1fs（判定开启，目标 %.0f,%.0f）" % [name, dive_time, _dive_to.x, _dive_to.y])

func _enter_rise(p: Node2D) -> void:
	state = State.RISE
	_state_timer = 0.0
	_set_dive_hitbox(false)
	_rise_from = global_position
	_rise_to = _hover_target(p)
	_play("walk")
	# 低空连击段结束，下一次从 80px 盘旋层重新开始
	_low_phase_active = false
	_low_dive_count = 0
	print("[雪鸮 %s] 限速飞行 %.0fpx/s 回 80px 盘旋位" % [name, rise_speed])

## 俯冲后不立即拉高：保持在低空，左右飞 0.8–1.5s 后再俯冲，
## 整段低空连击做 2~3 次俯冲才拉升回高处
func _enter_low_roam(p: Node2D) -> void:
	state = State.LOW_ROAM
	if not _low_phase_active:
		_low_phase_active = true
		_low_dive_count = 0
		_low_dives_target = randi_range(2, 3)
	_low_dive_count += 1
	_setup_roam(p)
	print("[雪鸮 %s] 低空近身游走 %.2fs（第 %d/%d 次俯冲后，朝%s）" % [
		name, _roam_duration, _low_dive_count, _low_dives_target,
		"右" if _roam_dir > 0.0 else "左"])

## 拉升/受击后的高空随机左右飞行 0.8–1.5s，结束回 walk 重新对位
func _enter_roam(p: Node2D) -> void:
	state = State.ROAM
	_setup_roam(p)
	print("[雪鸮 %s] 随机飞行 %.2fs（朝%s，速度 %.0f）" % [name, _roam_duration, "右" if _roam_dir > 0.0 else "左", _roam_speed])

## 游走随机参数：方向、速度、距离、时长都随机，中间可穿插 1–2 帧 idle 悬停
func _setup_roam(p: Node2D) -> void:
	_state_timer = 0.0
	_set_dive_hitbox(false)
	# 高度基准取切入这一帧的真实位置：拉升末尾在哪，高空游走开头就在哪，不重置坐标
	_roam_base_y = global_position.y
	_roam_bob_time = 0.0
	_roam_anchor_x = p.global_position.x if p != null else global_position.x
	_roam_duration = randf_range(roam_time_min, roam_time_max)
	_roam_dir = -1.0 if randf() < 0.5 else 1.0
	_roam_speed = randf_range(roam_speed_min, roam_speed_max)
	_roam_hover_at = _roam_duration * randf_range(0.35, 0.65)
	_roam_hover_dur = randf_range(0.08, 0.18)   # idle 6fps → 约 1~2 帧
	_play("walk", true)

func _is_roam_hovering() -> bool:
	return _state_timer >= _roam_hover_at and _state_timer < _roam_hover_at + _roam_hover_dur

func _enter_idle() -> void:
	state = State.IDLE
	_state_timer = 0.0
	_set_dive_hitbox(false)
	_play("idle")

func _enter_hurt() -> void:
	# 受击打断一切攻击/移动，hurt 结束进随机游走，不自动补俯冲
	state = State.HURT
	_state_timer = 0.0
	_set_dive_hitbox(false)
	_show_frame("hurt", 0)
	sprite.modulate = Color(1.2, 0.9, 0.9)
	print("[雪鸮 %s] 受击，剩余 HP %d" % [name, hp])

func _die() -> void:
	_alive = false
	state = State.DEATH
	_set_dive_hitbox(false)
	body_collision.set_deferred("disabled", true)
	hurt_box.set_deferred("monitorable", false)
	sprite.modulate = Color.WHITE
	_play("death", true)
	# 掉落点给脚底，掉落生成器会再竖直投影到地面，保证拾取物落地不悬空
	var death_pos := global_position + Vector2(0.0, BODY_HALF_H)
	print("[雪鸮 %s] 死亡，0.15s 后走掉落表 %s" % [name, DROP_TABLE_ID])
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, death_pos, ENEMY_ID, false)
		died.emit(ENEMY_ID, false)
	)
	# death 4 帧 × 0.125s = 0.5s，播完消失
	await get_tree().create_timer(0.6).timeout
	queue_free()

## 玩家/灵宠伤害统一入口；死亡期间屏蔽一切，短保护防同一刀重复结算
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive or state == State.DEATH or _hurt_guard > 0.0:
		return
	_hurt_guard = 0.08
	hp -= amount
	if hp <= 0:
		hp = 0
		_die()
		return
	_enter_hurt()

# --- 飞行 / 盘旋 ---
## 固定垂直盘旋层（玩家头顶 80px）：只在玩家落地时按当前地面更新高度；
## 玩家起跳时高度冻结，绝不向上跟随。
func _update_hover_layer(p: Node2D) -> void:
	if p == null:
		return
	var on_floor := p is CharacterBody2D and (p as CharacterBody2D).is_on_floor()
	if on_floor or not _hover_layer_set:
		_hover_y = _player_head_y(p) - hover_height
		if on_floor:
			_hover_layer_set = true

## 水平跟随玩家 x；垂直高度固定在 _hover_y，idle/roam 仅 ±2px 小幅浮动。
## 还没进入仇恨范围（尚未 _chasing）时也朝玩家方向飞：从画面外刷出的雪鸮会自己飞进画面，
## 与第一关史莱姆"出现后朝玩家 x 靠拢"一致；靠近到 detect_range 内才转入追击/俯冲。
func _hover_target(p: Node2D) -> Vector2:
	if p == null:
		return Vector2(_home_pos.x, _hover_y)
	if not _chasing:
		return Vector2(p.global_position.x, _hover_y)
	var bob := 0.0
	if state == State.IDLE or state == State.ROAM or state == State.LOW_ROAM:
		bob = sin(_bob_time * 3.0) * ROAM_BOB
	return Vector2(p.global_position.x, _hover_y + bob)

func _hover_move(p: Node2D, delta: float, fixed_y := NAN) -> void:
	var target := _hover_target(p)
	if not is_nan(fixed_y):
		target.y = fixed_y
	var v := target - global_position
	var max_step := hover_speed * delta
	if v.length() > max_step:
		v = v.normalized() * max_step
	_fly_move(v.x, v.y, delta, CLIMB_SPEED)

## 随机游走：玩家在附近时绕本次中心左右飞 ±ROAM_OFFSET_X；
## 玩家跑太快（超出 ROAM_CHASE_GAP）时改用 walk 飞行动作限速追随，绝不滑行/瞬移
func _roam_step(p: Node2D, delta: float) -> void:
	var is_low := state == State.LOW_ROAM
	var offset := LOW_ROAM_OFFSET_X if is_low else ROAM_OFFSET_X
	var chase_gap := LOW_ROAM_CHASE_GAP if is_low else ROAM_CHASE_GAP
	_roam_bob_time += delta
	# 浮动从切入瞬间的真实高度开始，第一帧偏差≈0，状态切换不会跳位置
	var y := _roam_base_y + sin(_roam_bob_time * 4.0) * ROAM_BOB
	var hovering := _is_roam_hovering()
	if hovering:
		if _anim != "idle":
			_play("idle", true)
		_fly_move(0.0, y - global_position.y, delta, CLIMB_SPEED)
		_face_player(p)
		return
	if _anim != "walk":
		_play("walk", true)
	if p != null and absf(global_position.x - p.global_position.x) > chase_gap:
		# 玩家跑远：与 walk 对位同样的限速飞行，不直接钳位到玩家身边，高度保持当前层
		_hover_move(p, delta, _roam_base_y)
	else:
		var next_x := global_position.x + _roam_dir * _roam_speed * delta
		if next_x > _roam_anchor_x + offset:
			_roam_dir = -1.0
			next_x = maxf(_roam_anchor_x + offset, global_position.x - _roam_speed * delta)
		elif next_x < _roam_anchor_x - offset:
			_roam_dir = 1.0
			next_x = mini(_roam_anchor_x - offset, global_position.x + _roam_speed * delta)
		# 走地形避让：遇悬空岩体从下方穿过、遇落地台沿/高墙向上翻越，不会钻到地面下面或卡住
		_fly_move(next_x - global_position.x, y - global_position.y, delta, CLIMB_SPEED)
	_face_player(p)

# --- 地形避让 ---
## 探测位置是否与地形（layer 2）重叠；用比本体四周各大 1px 的矩形，保证鸟体不穿入/不擦进地形。
func _terrain_overlaps(pos: Vector2) -> bool:
	if _probe_shape == null:
		_probe_shape = RectangleShape2D.new()
		_probe_shape.size = Vector2(BODY_HALF_W * 2.0 + 2.0, BODY_HALF_H * 2.0 + 2.0)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _probe_shape
	query.transform = Transform2D(0.0, pos)
	query.collision_mask = TERRAIN_MASK
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()

## x 处、参考高度 ref_y 下方最近的地面所允许的鸟体中心最低高度（y 上限 = 地面顶 y - 半高 - 安全间隙）。
## 射线从参考高度处鸟体底边稍下方开始朝下打：只认脚下的地面，不会把头顶/上方的悬空平台当成地面；
## 脚下 GROUND_PROBE_DOWN 内没有地面（深坑/悬崖外）返回 NAN 不限制。
func _center_y_limit(x: float, ref_y: float) -> float:
	var from_y := ref_y + BODY_HALF_H + 1.0
	var query := PhysicsRayQueryParameters2D.create(
		Vector2(x, from_y), Vector2(x, from_y + GROUND_PROBE_DOWN), TERRAIN_MASK)
	query.collide_with_areas = false
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return float((hit["position"] as Vector2).y) - BODY_HALF_H - BODY_CLEARANCE

## 飞行位移统一入口（不穿地形、不钻到地面以下）：
##   1) 先走纵向：低于脚下地面安全高度时钳回地面之上；会顶进地形（如上方平台底/侧）时本帧不走纵向；
##   2) 再走横向：前方地面比当前高度还高（台沿/斜坡/墙脚）→ 原地向上抬升翻越；
##      目标点与地形重叠（挡路的悬空岩体/高墙）→ 探测上下哪边有通路，朝通路一侧纵向绕行（优先顺着原纵向意图）；
##      上下都绕不过时水平后退一点离开障碍面，避免贴死。
func _fly_move(dx: float, dy: float, delta: float, climb_speed: float) -> void:
	var pos := global_position
	var want_x := pos.x + dx
	var want_y := pos.y + dy
	# 1) 纵向
	var limit_v := _center_y_limit(pos.x, minf(pos.y, want_y))
	if not is_nan(limit_v) and want_y > limit_v:
		want_y = limit_v
	var vert := Vector2(pos.x, want_y)
	if not _terrain_overlaps(vert):
		global_position = vert
	var cur := global_position
	# 2) 横向：前方地面顶上来
	var limit_x := _center_y_limit(want_x, cur.y)
	if not is_nan(limit_x) and limit_x < cur.y - GROUND_STEP_TOL:
		_climb_up(dx, delta, climb_speed)
		return
	var cand_y := cur.y
	if not is_nan(limit_x) and cand_y > limit_x:
		cand_y = limit_x
	var cand := Vector2(want_x, cand_y)
	if not _terrain_overlaps(cand):
		global_position = cand
		return
	# 3) 横移被挡：找上下通路绕行
	_detour_blocked(dx, dy, limit_x, delta, climb_speed)

## 向上翻越：原地抬升，升到障碍顶上方后下一帧即可横移过去；上方也被挡就水平后退一点避免贴死。
func _climb_up(dx: float, delta: float, climb_speed: float) -> void:
	var up_pos := global_position + Vector2(0.0, -climb_speed * delta)
	if not _terrain_overlaps(up_pos):
		global_position = up_pos
		return
	_retreat(dx)

## 横向被挡时的纵向绕行：探测 cand_x 处当前高度的上方/下方哪边有通路，
## 顺着本帧的纵向意图（想往下飞就优先从下方绕，想往上飞就优先从上方绕），否则选更近的一侧。
func _detour_blocked(dx: float, dy: float, limit_x: float, delta: float, climb_speed: float) -> void:
	var cur := global_position
	var cand_x := cur.x + dx
	var direction := _pick_detour_dir(cand_x, cur.y, limit_x, dy)
	if direction == 0.0:
		_retreat(dx)
		return
	var ny := cur.y + direction * climb_speed * delta
	if direction > 0.0:
		var lim := _center_y_limit(cur.x, minf(cur.y, ny))
		if not is_nan(lim):
			ny = minf(ny, lim)
			if ny - cur.y < 0.2:
				direction = 0.0
	if direction == 0.0:
		_retreat(dx)
		return
	var cand := Vector2(cur.x, ny)
	if _terrain_overlaps(cand):
		_retreat(dx)
		return
	global_position = cand

## 返回绕行方向：+1（往下）/-1（往上）/0（上下都被挡或通路太远）。
func _pick_detour_dir(cand_x: float, cur_y: float, limit_x: float, dy: float) -> float:
	var down_max := cur_y + DETOUR_MAX
	if not is_nan(limit_x):
		down_max = minf(down_max, limit_x)
	var down_dist := INF
	var y := cur_y + DETOUR_STEP
	while y <= down_max + 0.001:
		if not _terrain_overlaps(Vector2(cand_x, y)):
			down_dist = y - cur_y
			break
		y += DETOUR_STEP
	var up_dist := INF
	y = cur_y - DETOUR_STEP
	while y >= cur_y - DETOUR_MAX - 0.001:
		if not _terrain_overlaps(Vector2(cand_x, y)):
			up_dist = cur_y - y
			break
		y -= DETOUR_STEP
	if is_inf(down_dist) and is_inf(up_dist):
		return 0.0
	if is_inf(up_dist):
		return 1.0
	if is_inf(down_dist):
		return -1.0
	if dy > 0.4:
		return 1.0
	if dy < -0.4:
		return -1.0
	return 1.0 if down_dist <= up_dist else -1.0

## 水平后退一小步离开障碍面（保持不进入地形、不低于地面安全高度）。
func _retreat(dx: float) -> void:
	if absf(dx) <= 0.0001:
		return
	var back_pos := global_position + Vector2(-signf(dx) * absf(dx), 0.0)
	var limit := _center_y_limit(back_pos.x, back_pos.y)
	if not _terrain_overlaps(back_pos) and (is_nan(limit) or back_pos.y <= limit):
		global_position = back_pos

func _face_player(p: Node2D) -> void:
	if p == null:
		return
	var fx := signf(p.global_position.x - global_position.x)
	if fx != 0.0:
		_facing = fx

# --- 判定 ---
## 俯冲判定：只在俯冲帧开着，命中一次即关闭并提前切拉升
func _on_dive_body_entered(body: Node) -> void:
	if not _alive or state != State.DIVE or _dive_hit_done:
		return
	if not body.has_method("receive_enemy_hit") and not body.has_method("take_damage"):
		return
	_dive_hit_done = true
	_set_dive_hitbox(false)
	# 兼容伤害入口：刺猬时间免伤+等额反伤由玩家侧结算，self=敌人根节点
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", dive_damage, self)
	elif body.has_method("take_damage"):
		body.call("take_damage", dive_damage)
	print("[雪鸮 %s] 俯冲命中，转低空近身游走" % name)
	_enter_low_roam(_nearest_player())

func _set_dive_hitbox(on: bool) -> void:
	dive_box.set_deferred("monitoring", on)

## 贴身接触伤害（挨着就掉 5，玩家有无敌帧不会连扣）；对重叠的所有玩家生效（玩家1与火狐灵宠同在 players 组）
func _check_touch_damage(_p: Node2D) -> void:
	for n in get_tree().get_nodes_in_group("players"):
		if n is Node2D:
			_touch_damage_one(n as Node2D)

func _touch_damage_one(p: Node2D) -> void:
	if p == null or (not p.has_method("receive_enemy_hit") and not p.has_method("take_damage")):
		return
	var mine := Rect2(global_position.x - BODY_HALF_W, global_position.y - BODY_HALF_H,
			BODY_HALF_W * 2.0, BODY_HALF_H * 2.0)
	var pr := _body_rect(p)
	if not mine.intersects(pr):
		return
	# 盘旋层压低后头顶与玩家身体只有几像素相擦，不算"撞上"；
	# 只有起跳撞进本体或真正深度重叠才触发接触伤害，避免站着挨啄
	var overlap_y := mini(mine.end.y, pr.end.y) - maxf(mine.position.y, pr.position.y)
	var overlap_x := mini(mine.end.x, pr.end.x) - maxf(mine.position.x, pr.position.x)
	if overlap_y >= 14.0 and overlap_x >= 10.0:
		if p.has_method("receive_enemy_hit"):
			p.call("receive_enemy_hit", touch_damage, self)
		elif p.has_method("take_damage"):
			p.call("take_damage", touch_damage)

# --- 工具 ---
## 玩家身体矩形（18×40 居中）；取不到按 18×40 兜底
func _body_rect(body: Node2D) -> Rect2:
	var cs := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs != null and not cs.disabled and cs.shape is RectangleShape2D:
		var s := (cs.shape as RectangleShape2D).size
		return Rect2(body.global_position.x + cs.position.x - s.x * 0.5,
				body.global_position.y + cs.position.y - s.y * 0.5, s.x, s.y)
	return Rect2(body.global_position.x - 9.0, body.global_position.y - 20.0, 18.0, 40.0)

func _player_head_y(p: Node2D) -> float:
	return _body_rect(p).position.y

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
			var d := global_position.distance_to((n as Node2D).global_position)
			if d < best_d:
				best_d = d
				best = n
	return best

# --- 帧动画（AnimatedSprite2D 只当画布，播放由脚本控制）---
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

## 停在指定帧（前摇/俯冲/受击按状态时间精确切帧）
func _show_frame(anim: String, idx: int) -> void:
	if not FRAMES.has_animation(anim):
		return
	_anim = anim
	_anim_frame = idx
	_anim_time = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

## 每状态画布高度不同，按状态缩放让鸮本体始终约 32px；朝向用 flip_h
func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var s := CANVAS_DISPLAY_H / float(FRAME_H.get(_anim, 367.0))
	sprite.scale = Vector2(s, s)
	sprite.position = Vector2.ZERO
	sprite.flip_h = _facing < 0.0

## 按 SpriteFrames 的 fps/loop 推进（idle/walk 循环，death 单次）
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
## 入画门控：从屏外走入的敌人首次进入相机视野后才允许起手攻击，入画后永久解除（见 EnemyEngagement）。
func _can_attack() -> bool:
	if not _engaged and EnemyEngagement.is_in_camera_view(self):
		_engaged = true
	return _engaged


func get_behavior_name() -> String:
	match state:
		State.WALK:
			return "盘旋对位"
		State.WINDUP:
			return "前摇(收拢)"
		State.DIVE:
			return "俯冲"
		State.LOW_ROAM:
			return "低空游走 %d/%d" % [_low_dive_count, _low_dives_target]
		State.RISE:
			return "拉升"
		State.ROAM:
			return "随机游走 %.1fs" % maxf(_roam_duration - _state_timer, 0.0)
		State.HURT:
			return "受击"
		State.DEATH:
			return "死亡"
		_:
			return "悬停待机"
