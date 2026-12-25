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
const DETOUR_MAX := 260.0                  # 横移被挡时，上下探测通路的范围（覆盖大型悬空岩体）
const DETOUR_STEP := 4.0                   # 上下探测通路的采样步长
const DETOUR_TIMEOUT := 1.8                # 单次持续绕障的最长时间，超时放弃重选，避免极端地形久卡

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
## 持续绕障状态：横移被挡时锁定一个绕行方向，直到水平通路打开再退出，
## 不再每帧随盘旋层纵向拉扯反复变向（否则贴着岩体上下频闪、半天绕不开）。
var _detour_dir: float = 0.0              # +1 往下绕 / -1 往上绕 / 0 未绕障
var _detour_timer: float = 0.0
var _detour_target_y: float = 0.0         # 一次性算好的脱离高度：沿锯齿岩体底缘滑到此高度再恢复横移
## 站在大型浮岩顶面、想下潜却被岩顶当成"地面"挡住时，横向绕出岩边再下潜的持续状态：
## 否则横移目标正好落在岩体中间，鸮会在岩顶来回滑、像被无形屏障挡住（高台冲下去被挡）。
var _escape_dir: float = 0.0              # -1 往左绕出岩边 / +1 往右 / 0 未绕出
var _escape_target_y: float = 0.0         # 绕出岩边后要下降到的高度（该处地面安全高度）
var _escape_timer: float = 0.0
## 玩家站在高台/悬空平台上时，鸮在平台下方想升到盘旋层却被平台顶面挡住：
## 横移绕出平台边缘，再垂直升到盘旋层，否则只会贴着平台底面反复俯冲、永远追不到上面的玩家。
const CLIMB_ESCAPE_MAX_TIME := 5.5        # 绕出平台边缘 + 升到目标高度的最长时间
const CLIMB_RETRY_CD := 0.35              # 绕升失败/超时后的重试间隔，避免每帧重复扫描
var _climb_dir: float = 0.0               # -1 往左绕出头顶遮挡 / +1 往右 / 0 未绕升
var _climb_target_x: float = 0.0          # 绕到该 x 后正上方到目标高度一路净空
var _climb_target_y: float = 0.0          # 绕出后要升到的高度
var _climb_timer: float = 0.0
var _climb_retry_cd: float = 0.0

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
	if _climb_retry_cd > 0.0:
		_climb_retry_cd -= delta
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
	# 不与其它敌人重叠：飞行单位本体不参与物理碰撞（会穿地形），这里每帧把自己推离重叠区
	if not rooted:
		_separate_from_enemies()

## 与其它敌人保持不重叠：每次找一只与自己重叠的敌人，按最小穿透方向把鸮推开；
## 候选位置必须同时满足：不进地形、不低于脚下地面安全高度、且不与任何其它敌人重叠
## （只看被推的那一只会在"夹击"时不段左右横跳、最后停在重叠位置），
## 四个方向候选都被挡住时按距离由近到远扫描周围空位。
func _separate_from_enemies() -> void:
	for _iter in 4:
		var my_rect := _owl_rect_at(global_position)
		var hit_other: Node2D = null
		var hit_rect := Rect2()
		for n in get_tree().get_nodes_in_group("enemies"):
			if n == self or not (n is Node2D) or not is_instance_valid(n):
				continue
			if (n as Node).is_queued_for_deletion() or int(n.get("hp")) <= 0:
				continue
			var other := n as Node2D
			var r := _enemy_body_rect(other)
			if my_rect.intersects(r):
				hit_other = other
				hit_rect = r
				break
		if hit_other == null:
			return
		var ix := minf(my_rect.end.x, hit_rect.end.x) - maxf(my_rect.position.x, hit_rect.position.x)
		var iy := minf(my_rect.end.y, hit_rect.end.y) - maxf(my_rect.position.y, hit_rect.position.y)
		# 四个方向各自"推到位"所需的最小位移（正值）；对穿到另一侧时距离更大，必须按矩形边算
		var right := Vector2(hit_rect.end.x - my_rect.position.x + 0.5, 0.0)
		var left := Vector2(-(my_rect.end.x - hit_rect.position.x + 0.5), 0.0)
		var up := Vector2(0.0, -(my_rect.end.y - hit_rect.position.y + 0.5))
		var down := Vector2(0.0, hit_rect.end.y - my_rect.position.y + 0.5)
		var mc := my_rect.get_center()
		var oc := hit_rect.get_center()
		var cands: Array[Vector2] = []
		if hit_other is IceOwlEnemy:
			# 两只鸮重叠：按实例序号固定分向左右两侧让开（同速同向飞行时只沿纵向推会一直黏在一起）
			if get_instance_id() < hit_other.get_instance_id():
				cands.append(left)
				cands.append(right)
			else:
				cands.append(right)
				cands.append(left)
			cands.append(up)
			cands.append(down)
		else:
			# 地面怪：优先沿穿透更浅的轴让开；水平方向永远朝远离对方的一侧推
			var h_far := right if mc.x >= oc.x else left
			var h_near := left if mc.x >= oc.x else right
			var v_far := up if mc.y <= oc.y else down
			var v_near := down if mc.y <= oc.y else up
			if iy <= ix:
				cands.append(v_far)
				cands.append(v_near)
				cands.append(h_far)
				cands.append(h_near)
			else:
				cands.append(h_far)
				cands.append(h_near)
				cands.append(v_far)
				cands.append(v_near)
		# 兜底：四个方向都被地形/其它敌人占住时，按距离由近到远找周围空位
		for dist: float in [24.0, 40.0, 56.0, 72.0, 96.0, 128.0, 160.0, 200.0]:
			cands.append(Vector2(0.0, -dist))
			cands.append(Vector2(dist, 0.0))
			cands.append(Vector2(-dist, 0.0))
		var moved := false
		for off in cands:
			var np: Vector2 = global_position + off
			if not _separation_spot_free(np):
				continue
			global_position = np
			moved = true
			break
		if not moved:
			return

func _owl_rect_at(pos: Vector2) -> Rect2:
	return Rect2(pos.x - BODY_HALF_W, pos.y - BODY_HALF_H, BODY_HALF_W * 2.0, BODY_HALF_H * 2.0)

## 候选落点是否可用：不进地形、不低于脚下地面安全高度、且不与任何其它存活敌人重叠。
func _separation_spot_free(np: Vector2) -> bool:
	if _terrain_overlaps(np):
		return false
	var lim := _center_y_limit(np.x, minf(global_position.y, np.y))
	if not is_nan(lim) and np.y > lim:
		return false
	var test_rect := _owl_rect_at(np)
	for n in get_tree().get_nodes_in_group("enemies"):
		if n == self or not (n is Node2D) or not is_instance_valid(n):
			continue
		if (n as Node).is_queued_for_deletion() or int(n.get("hp")) <= 0:
			continue
		if test_rect.intersects(_enemy_body_rect(n as Node2D)):
			return false
	return true

## 其它敌人的本体矩形（取根节点下直接挂着的矩形碰撞体；按当前旋转做轴对齐包围盒）。
func _enemy_body_rect(other: Node2D) -> Rect2:
	for c in other.get_children():
		var cs := c as CollisionShape2D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		if cs.shape is RectangleShape2D:
			var s := (cs.shape as RectangleShape2D).size
			var center := other.to_global(cs.position)
			if absf(other.rotation) > 0.01:
				var ex := absf(cos(other.rotation)) * s.x * 0.5 + absf(sin(other.rotation)) * s.y * 0.5
				var ey := absf(sin(other.rotation)) * s.x * 0.5 + absf(cos(other.rotation)) * s.y * 0.5
				return Rect2(center.x - ex, center.y - ey, ex * 2.0, ey * 2.0)
			return Rect2(center.x - s.x * 0.5, center.y - s.y * 0.5, s.x, s.y)
	return Rect2(other.global_position.x - 24.0, other.global_position.y - 24.0, 48.0, 48.0)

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
	SfxManager.play("ice_owl_windup", global_position, 1.0, -5.0)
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
	# 绝不扎到地平面以下：目标中心高度不得低于落点脚下地面的安全高度（脚下无地面则不限制）。
	# 参考高度用目标点自身（玩家所在高度）向下找落点地面，不能用鸮当前高度——
	# 否则鸮在浮岩顶时会把岩顶当"地面"，俯冲目标被压回岩顶，看着像要冲下去却被无形屏障挡住。
	var ground_limit := _center_y_limit(_dive_to.x, _dive_to.y)
	if not is_nan(ground_limit) and _dive_to.y > ground_limit:
		_dive_to.y = ground_limit
	_set_dive_hitbox(true)
	SfxManager.play("ice_owl_dive", global_position, 1.0, -3.0)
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
	_detour_dir = 0.0
	_detour_timer = 0.0
	_escape_dir = 0.0
	_escape_timer = 0.0
	_climb_dir = 0.0
	_climb_timer = 0.0
	_set_dive_hitbox(false)
	_show_frame("hurt", 0)
	sprite.modulate = Color(1.2, 0.9, 0.9)
	SfxManager.play("ice_owl_hurt", global_position, randf_range(0.95, 1.05), -3.0)
	print("[雪鸮 %s] 受击，剩余 HP %d" % [name, hp])

func _die() -> void:
	_alive = false
	state = State.DEATH
	_detour_dir = 0.0
	_escape_dir = 0.0
	_climb_dir = 0.0
	_set_dive_hitbox(false)
	body_collision.set_deferred("disabled", true)
	hurt_box.set_deferred("monitorable", false)
	sprite.modulate = Color.WHITE
	SfxManager.play("ice_owl_death", global_position, 1.0, -1.0)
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
		_hover_y = _resolve_hover_y(p.global_position.x, _player_head_y(p) - hover_height)
		if on_floor:
			_hover_layer_set = true

## 玩家头顶 80px 的理想盘旋层若正好落进浮岩/天花板里面（玩家站在大浮岩下方时），
## 往下找一个不与地形重叠、且不低于脚下地面的可悬浮高度，避免鸮被拉进岩体里卡住。
func _resolve_hover_y(px: float, ideal_y: float) -> float:
	if not _terrain_overlaps(Vector2(px, ideal_y)):
		return ideal_y
	# 先往下找（贴着浮岩底面下的空隙，离玩家近、也能直接俯冲）
	var floor_y := _center_y_limit(px, ideal_y)
	if is_nan(floor_y):
		floor_y = ideal_y + DETOUR_MAX
	var y := ideal_y
	while y < floor_y:
		y += DETOUR_STEP
		if not _terrain_overlaps(Vector2(px, y)):
			return y
	# 往下没有空隙再往上找（岩顶上方）
	y = ideal_y
	while y > ideal_y - DETOUR_MAX:
		y -= DETOUR_STEP
		if not _terrain_overlaps(Vector2(px, y)):
			return y
	return ideal_y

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
	# 绕出浮岩顶面中：先横向滑出岩边再下潜，直到高度低于岩顶（否则被盘旋层拉回岩顶来回频闪）
	if _escape_dir != 0.0:
		_fly_move_edge_escape(delta, climb_speed)
		return
	# 绕出头顶平台中：先横向滑出平台边缘再升到上面那层（玩家站在高台上）
	if _climb_dir != 0.0:
		_fly_move_climb_escape(delta, climb_speed)
		return
	# 持续绕障中：先专注沿锁定方向脱离障碍，不被盘旋层的纵向拉扯反复变向（频闪根因）
	if _detour_dir != 0.0:
		_fly_move_detour(dx, delta, climb_speed)
		return
	var pos := global_position
	var want_x := pos.x + dx
	var want_y := pos.y + dy
	var goal_y := _current_goal_y()
	var rising := dy < -0.01
	# 头顶贴近悬空岩体时不再向上顶：贴着安全高度水平掠过，避免盘旋层反复把鸟往岩体里拉造成上下频闪
	if want_y < pos.y and _terrain_overlaps(Vector2(pos.x, pos.y - 22.0)):
		want_y = pos.y
	# 1) 纵向
	var limit_v := _center_y_limit(pos.x, minf(pos.y, want_y))
	if not is_nan(limit_v) and want_y > limit_v:
		# 想下潜却被脚下"地面"挡住：只有当本状态真正的目标高度明显在这层"地面"之下
		# （站在悬空大浮岩顶，玩家在岩体下方/另一侧）才横向滑出岩边再下潜；
		# 地面上的普通上下浮动（目标≈当前地面高度）不触发，避免在平地上乱绕。
		if dy > 0.3 and limit_v >= pos.y - 1.0 and goal_y > limit_v + 16.0 \
				and _try_begin_edge_escape(limit_v, dx):
			return
		want_y = limit_v
	var vert := Vector2(pos.x, want_y)
	if not _terrain_overlaps(vert):
		global_position = vert
	var cur := global_position
	# 1.5) 想升到更高目标却被头顶平台/岩体压住（玩家站在上方高台，鸮在平台下面）：
	#      横向绕到平台边缘外，再垂直升到目标高度；否则只会贴着平台底面反复俯冲、追不到玩家。
	if rising and goal_y < cur.y - 16.0 and cur.y > pos.y - 0.05 \
			and _climb_retry_cd <= 0.0 and _try_begin_climb_escape(goal_y, dx):
		return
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
	# 3) 横移被挡：锁定一个绕行方向，进入持续绕障（不再每帧重选方向导致频闪）
	_begin_detour(dx, dy, limit_x)

## 向上翻越：原地抬升，升到障碍顶上方后下一帧即可横移过去；上方也被挡就水平后退一点避免贴死。
func _climb_up(dx: float, delta: float, climb_speed: float) -> void:
	var up_pos := global_position + Vector2(0.0, -climb_speed * delta)
	if not _terrain_overlaps(up_pos):
		global_position = up_pos
		return
	_retreat(dx)

## 横移被挡时只选一次绕行方向并算好脱离高度，随后交给 _fly_move_detour 一路绕到底。
func _begin_detour(dx: float, dy: float, limit_x: float) -> void:
	# 用更宽的采样前瞻（覆盖锯齿岩体底缘），找一条真正能水平穿过的高度通道。
	# 只在当前 x 找通路会卡在两根垂冰之间：滑到那个高度仍被相邻垂冰挡住。
	var cand_x := global_position.x + dx
	var target_y := _pick_detour_target_y(cand_x, dx, global_position.y, limit_x, dy)
	if is_nan(target_y):
		_retreat(dx)
		return
	_detour_dir = 1.0 if target_y > global_position.y else -1.0
	_detour_target_y = target_y
	_detour_timer = 0.0

## 持续绕障：沿锁定方向滑向算好的脱离高度（不逐帧重选方向，也不被盘旋层纵向拉扯反复变向），
## 途中锯齿垂冰造成的短暂擦碰不打断下潜；到达脱离高度后恢复水平飞行，超时则放弃并后退。
func _fly_move_detour(dx: float, delta: float, climb_speed: float) -> void:
	_detour_timer += delta
	var cur := global_position
	var cand_x := cur.x + dx
	# 已经可以水平穿过：解除绕障，本帧顺带往前走一步（再多探一点防止贴着下一根垂冰反复进出）
	var limit_x := _center_y_limit(cand_x, cur.y)
	var ground_ok := is_nan(limit_x) or limit_x >= cur.y - GROUND_STEP_TOL
	var ahead_ok := _corridor_clear(cand_x, dx, cur.y)
	if ground_ok and ahead_ok:
		_detour_dir = 0.0
		_detour_timer = 0.0
		global_position = Vector2(cand_x, cur.y)
		return
	if _detour_timer >= DETOUR_TIMEOUT:
		_detour_dir = 0.0
		_detour_timer = 0.0
		_retreat(dx)
		return
	# 朝脱离高度推进；下端不能低于脚下地面安全高度
	var step_y := _detour_dir * climb_speed * delta
	var ny := cur.y + step_y
	if _detour_dir > 0.0:
		var lim := _center_y_limit(cur.x, minf(cur.y, ny))
		if not is_nan(lim):
			ny = minf(ny, lim)
	# 到达/越过目标高度仍过不去（地形变化）：重算一次脱离高度，杜绝卡死
	if (_detour_dir > 0.0 and ny >= _detour_target_y - 0.2) \
			or (_detour_dir < 0.0 and ny <= _detour_target_y + 0.2) \
			or absf(ny - cur.y) < 0.2:
		var retry := _pick_detour_target_y(cand_x, dx, cur.y, limit_x, 0.0)
		if is_nan(retry) or absf(retry - cur.y) < 0.2:
			_detour_dir = 0.0
			_detour_timer = 0.0
			_retreat(dx)
			return
		_detour_target_y = retry
		_detour_dir = 1.0 if retry > cur.y else -1.0
		_detour_timer = 0.0
		global_position = Vector2(cur.x, ny)
		return
	global_position = Vector2(cur.x, ny)

## 当前状态真正想飞去的高度（用于判断"下潜被挡"是真的要去更低处，还是只是原地浮动）。
func _current_goal_y() -> float:
	match state:
		State.DIVE:
			return _dive_to.y
		State.RISE:
			return _rise_to.y
		State.ROAM, State.LOW_ROAM:
			return _roam_base_y
		_:
			return _hover_y

## 站在悬空大浮岩顶面、想下潜却被岩顶当成"地面"挡住时，找一条横向滑出岩边的通路：
## 沿左右两个方向探测，哪边能最快脱离当前高"地面"（下方地面明显更低或悬空无地面）就往哪边，
## 锁定 _escape_dir + 目标下潜高度，交给 _fly_move_edge_escape 一路绕出并下潜。
func _try_begin_edge_escape(limit_v: float, dx: float) -> bool:
	var cur := global_position
	var best_dir := 0.0
	var best_target_y := NAN
	var best_cost := INF
	for dir in [-1.0, 1.0]:
		var s: float = dir
		var off := 16.0
		while off <= DETOUR_MAX + 60.0:
			var x: float = cur.x + s * off
			# 到该 x 的水平走廊必须畅通（否则要穿岩才能到岩边，不算通路）
			if not _corridor_clear(cur.x, s * off, cur.y):
				break
			var lim := _center_y_limit(x, cur.y)
			# 下方地面明显更低（>=40px）或悬空无地面：说明已离开当前岩顶，可从这里下潜
			if is_nan(lim) or lim >= limit_v + 40.0:
				# 优先离得近；其次顺着本帧原本横移方向（dx 与 dir 同向减代价）
				var cost := off if (dx * s > 0.0) else off + 80.0
				if cost < best_cost:
					best_cost = cost
					best_dir = s
					best_target_y = lim
				break
			off += DETOUR_STEP
	if best_dir == 0.0:
		return false
	_escape_dir = best_dir
	_escape_target_y = cur.y + DETOUR_MAX if is_nan(best_target_y) else best_target_y
	_escape_timer = 0.0
	_detour_dir = 0.0
	_detour_timer = 0.0
	return true

## 持续绕出岩边：沿锁定方向横移脱离浮岩，同时边下潜到脱离高度；到达岩边下方能自由下潜
## 或超时后解除，恢复正常飞行。横移/下潜任一步撞到地形就退而求其次，绝不穿进岩里。
func _fly_move_edge_escape(delta: float, climb_speed: float) -> void:
	_escape_timer += delta
	var cur := global_position
	var step := climb_speed * delta
	var nx := cur.x + _escape_dir * step
	# 只有当前 x 还下不去（下方仍是高岩顶，或身体仍压在岩沿上）才继续横移滑出岩边；
	# 一旦当前位置能下潜就停止横移，只专心下潜，避免绕出后仍横飞过头。
	var lim_h := _center_y_limit(cur.x, cur.y)
	var blocked_down := _terrain_overlaps(Vector2(cur.x, cur.y + maxf(step, 4.0))) \
			or (not is_nan(lim_h) and lim_h < _escape_target_y - 40.0)
	if blocked_down:
		var horiz := Vector2(nx, cur.y)
		if not _terrain_overlaps(horiz):
			global_position = horiz
	var now := global_position
	var ny := now.y + step
	var lim := _center_y_limit(now.x, minf(now.y, ny))
	if not is_nan(lim):
		ny = minf(ny, lim)
	var down := Vector2(now.x, ny)
	if not _terrain_overlaps(down):
		global_position = down
	# 解除：必须真正下潜到岩体下方（脱离高度），否则一解除就被盘旋层拉回岩顶重新卡住；
	# 只有到达目标高度或超时才结束，途中横移只为先滑出岩边、随后一路下潜。
	if global_position.y >= _escape_target_y - 2.0 or _escape_timer >= DETOUR_TIMEOUT:
		_escape_dir = 0.0
		_escape_timer = 0.0
		# 绕出途中高度已变：游走基准高度跟着落到新高度，否则游走会把鸮又拉回岩顶高度
		if state == State.ROAM or state == State.LOW_ROAM:
			_roam_base_y = global_position.y

## 玩家站在高台/悬空平台上、鸮在平台下方想上升到盘旋层却被平台顶面挡住时：
## 从当前位置向左右找一个「水平能过去、且从当前高度到 goal_y 一路净空」的列，
## 锁定方向与目标列后交给 _fly_move_climb_escape 先横移出平台边缘再垂直升上去。
func _try_begin_climb_escape(goal_y: float, dx: float) -> bool:
	var cur := global_position
	if goal_y >= cur.y - 16.0:
		return false
	var best_dir := 0.0
	var best_x := 0.0
	var best_cost := INF
	for dir in [-1.0, 1.0]:
		var s: float = dir
		var off := 0.0
		while off <= DETOUR_MAX + 60.0:
			var x: float = cur.x + s * off
			if off > 0.0:
				# 当前高度横移路径被地形挡住（岩体/抬高的地面）：这个方向走不通
				if _terrain_overlaps(Vector2(x, cur.y)):
					break
				var lim := _center_y_limit(x, cur.y)
				if not is_nan(lim) and lim < cur.y - GROUND_STEP_TOL:
					break
			if _vertical_path_clear(x, cur.y, goal_y):
				# 优先离得近；其次顺着本帧原本横移方向（dx 与 dir 同向减代价）
				var cost := off if (dx * s >= 0.0) else off + 80.0
				if cost < best_cost:
					best_cost = cost
					best_dir = s
					best_x = x
				break
			off += DETOUR_STEP
	if best_dir == 0.0:
		return false
	_climb_dir = best_dir
	_climb_target_x = best_x
	_climb_target_y = goal_y
	_climb_timer = 0.0
	_detour_dir = 0.0
	_detour_timer = 0.0
	_escape_dir = 0.0
	_escape_timer = 0.0
	return true

## x 处从 from_y 垂直向上到 to_y 的整条通道是否都净空（用与本体同尺寸的探测矩形逐段采样）。
func _vertical_path_clear(x: float, from_y: float, to_y: float) -> bool:
	var y := from_y
	var top := minf(from_y, to_y)
	while y >= top - 0.001:
		if _terrain_overlaps(Vector2(x, y)):
			return false
		y -= DETOUR_STEP
	return true

## 持续绕升：先朝 _climb_target_x 横移（每一步都确认不撞地形），头顶净空就上升，
## 升到 _climb_target_y 或超时后解除并恢复正常飞行（超时后等一小段再重试，避免卡死在绕升里）。
func _fly_move_climb_escape(delta: float, climb_speed: float) -> void:
	_climb_timer += delta
	var step := climb_speed * delta
	var cur := global_position
	# 目标高度已经落到当前位置下方（玩家离开了高台）：放弃绕升，交回普通飞行处理。
	# 游走状态的 _roam_base_y 只是切入瞬间的旧高度，绕升途中会被自然越过，不参与这里的取消判断。
	if state != State.ROAM and state != State.LOW_ROAM and _current_goal_y() > cur.y + 24.0:
		_climb_dir = 0.0
		_climb_timer = 0.0
		return
	# 1) 朝目标列横移
	var dx_to := _climb_target_x - cur.x
	if absf(dx_to) > 0.5:
		var hx := cur.x + clampf(dx_to, -step, step)
		var lim_h := _center_y_limit(hx, cur.y)
		if not _terrain_overlaps(Vector2(hx, cur.y)) \
				and (is_nan(lim_h) or lim_h >= cur.y - GROUND_STEP_TOL):
			global_position = Vector2(hx, cur.y)
	# 2) 头顶净空就上升，最高只升到目标高度
	if global_position.y > _climb_target_y + 0.5:
		var up_y := maxf(_climb_target_y, global_position.y - step)
		if not _terrain_overlaps(Vector2(global_position.x, up_y)):
			global_position.y = up_y
	# 3) 结束：已升到目标高度，或超时
	if global_position.y <= _climb_target_y + 2.0 or _climb_timer >= CLIMB_ESCAPE_MAX_TIME:
		if global_position.y > _climb_target_y + 2.0:
			_climb_retry_cd = CLIMB_RETRY_CD
		_climb_dir = 0.0
		_climb_timer = 0.0
		# 绕升途中高度已变：游走基准高度跟着落到新高度，避免游走又把鸮拉回平台下方
		if state == State.ROAM or state == State.LOW_ROAM:
			_roam_base_y = global_position.y

## 前方一小段水平通道在高度 y 是否都可通行（横向采样覆盖锯齿起伏）。
func _corridor_clear(start_x: float, dx: float, y: float) -> bool:
	var s := signf(dx)
	if s == 0.0:
		s = _facing
	for off in [0.0, 14.0, 28.0]:
		var x: float = start_x + s * float(off)
		var lim := _center_y_limit(x, y)
		if not is_nan(lim) and lim < y - GROUND_STEP_TOL:
			return false
		if _terrain_overlaps(Vector2(x, y)):
			return false
	return true

## 选出一条能真正水平穿过的脱离高度（返回绝对 y，选不到返回 NAN）：
## 上下各扫 DETOUR_MAX，找第一个「前方小段通道全通」的高度；两侧都可走时优先更近的一侧，
## 距离相近才参考本帧纵向意图 dy。这样大块岩体/锯齿底缘会被快速从近侧绕过，不会往高处硬爬。
func _pick_detour_target_y(cand_x: float, dx: float, cur_y: float, limit_x: float, dy: float) -> float:
	var down_max := cur_y + DETOUR_MAX
	if not is_nan(limit_x):
		down_max = minf(down_max, limit_x)
	var down_y := NAN
	var y := cur_y + DETOUR_STEP
	while y <= down_max + 0.001:
		if _corridor_clear(cand_x, dx, y):
			down_y = y
			break
		y += DETOUR_STEP
	var up_y := NAN
	y = cur_y - DETOUR_STEP
	while y >= cur_y - DETOUR_MAX - 0.001:
		if _corridor_clear(cand_x, dx, y):
			up_y = y
			break
		y -= DETOUR_STEP
	if is_nan(down_y) and is_nan(up_y):
		return NAN
	if is_nan(up_y):
		return down_y
	if is_nan(down_y):
		return up_y
	var down_dist := down_y - cur_y
	var up_dist := cur_y - up_y
	if absf(down_dist - up_dist) <= 32.0:
		if dy > 0.4:
			return down_y
		if dy < -0.4:
			return up_y
	return down_y if down_dist <= up_dist else up_y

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
