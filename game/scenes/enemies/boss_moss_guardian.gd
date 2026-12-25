extends CharacterBody2D
## 第一关 Boss：苔林遗迹守卫（boss_moss_guardian，石魔像形态）
## 图集 assets/sprites/enemies/boss_stone_golem_lava_spritesheet.png，帧数以图为准：
##   帧规格 待机6 / 砸地攻击5 / 受击3 / 死亡7 / 阶段转换5（AtlasTexture 取 region，不切图）。
## 战斗循环（位移收紧版）：
##   IDLE →(玩家进 420px)→ CHASE（唯一常态移动状态，速度 60）→(玩家进停步 96px 停车)
##   → OBSERVE(1.0~1.3s 站定观察，x 锁死) → Pattern 出招 → REST(分级硬直) → OBSERVE → ...
##   除 CHASE 追击与前冲砸地的单次冲刺（前 0.30s 冲 60px，结束立即锁速）外，所有状态 x 坐标锁死；
##   出招不含前踏/后退/滑步。朝向每 0.3s 检查一次，翻转后 0.25s 冷却，出招期间方向锁定。
## Pattern 表（招式/判定/伤害不变）：
##   P1 单砸地        d≤160   权重 25  CD 1（近身招间隔）
##   P2 单横扫        d≤160   权重 30  CD 1（近身招间隔）
##   P3 砸地→横扫     d≤160   权重 25  CD 6（两招间不留硬直直接接；二阶段变砸地→地刺→横扫三连）
##   P4 横扫          160~240 权重 30  CD 6（原后撤步骤因位移锁死移除，只保留横扫）
##   P5 前冲砸地      120~240 权重 30  CD 6（起势前 0.30s 冲刺 60px 后立即锁速，砸下急停）
##   P6 地刺→横扫     d>240   权重 40  CD 5.5（撞见玩家后前 1.8s 禁用）
##   P7 假动作→横扫   任意    权重 15  CD 5（后拉蓄力不接招 → OBSERVE 后立刻横扫）
##   P8 怒吼→全场地刺 二阶段   权重 20  CD 4（0.9s 全场预警 + 震屏，不可瞬发）
##   冷却全部未好 → 进 CHASE 继续走位，下一轮 OBSERVE 强制 0.3s 后重选。
## 数值：停步距离 96 / chase 60 / 砸地半径 160 / 横扫判定 150×100、前伸 143（剑光紧贴本体前方）。
## 时长：砸地身体下沉 0.15s（早于裂纹预警）→ 裂纹预警显示 1.15s 挥下前全程保持 → 挥下 0.12s；
##   横扫起手 0.27s（补偿无地面预警）→ 命中 0.37s → 收势至 0.77s；
##   REST 分级：砸地/前冲砸地 1.5~1.9 / 横扫 1.3~1.6 / 组合技 1.6~2.0（二阶段各 -0.2s）。
## 裂纹预警：ground-crack-warn 16 帧地面裂纹动画（砸地单个 + P8 怒吼全场多个），
##   素材里自带的虚线圆环已逐帧抹掉；播速按各自预警时长缩放，全程保持到挥下/地刺落下；判定数值不变。
## 不变项：招式判定、伤害、冷却、二阶段、死亡、受击规则全部保留（HURT 0.22s、
##   0.15s 结算一次、闪白 0.1s、无击退、二阶段 1.5s 无敌+清弹幕+CHASE +15%）。
## 对接（§8.1 李雨润）：血量变化 health_changed / 阶段变化 phase_changed / 已被击败 boss_defeated。

signal health_changed(hp: int, max_hp: int)
signal phase_changed(phase: int)          # 1 = 一阶段, 2 = 二阶段
signal boss_defeated
signal boss_engaged
signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "boss_moss_guardian"
const DROP_TABLE_ID := "drop_boss_moss_guardian_01"
const BLAST_SCENE := preload("res://scenes/combat/boss_slam_blast.tscn")
const SLASH_SCENE := preload("res://scenes/combat/boss_sweep_slash.tscn")
const SPIKES_SCENE := preload("res://scenes/combat/boss_ground_spikes.tscn")

# --- 本体尺寸与地形 ---
# 碰撞体 96 宽 × 144 高（高度为原 96px 的 1.5 倍，向上延伸），脚底 = 节点 y + 48 不变
const BODY_HALF_W := 48.0
const BODY_HEIGHT := 144.0
const FOOT_OFFSET := 48.0
const FLOOR_MASK := 3
# 待机帧内容最高 203px → 0.47 显示成 95px（96×96 画布）。
# 视觉整体放大 BOSS_SCALE 倍（96×96 画布 → 144px），与 1.5 倍的碰撞体/受击框高度一致。
const SPRITE_SCALE := 0.47
const BOSS_SCALE := 1.5
const FOOT_Y := 50.0   # 脚底在节点局部的目标 y（= 脚底 48 + 2px 下压）

## 统一设置精灵缩放与脚底偏移：放大 BOSS_SCALE 倍，同时按锚点补偿 offset 保持脚底贴地。
## offset 是缩放前本地像素、会被 scale 再乘，故补偿量 = (FOOT_Y/base)*(1/BOSS_SCALE - 1)。
func _set_visual(base_scl: float, off_px: float) -> void:
	var s := base_scl * BOSS_SCALE
	sprite.scale = Vector2(s, s)
	sprite.offset.y = off_px + (FOOT_Y / base_scl) * (1.0 / BOSS_SCALE - 1.0)

enum State { IDLE, CHASE, STEP, THINK, TELEGRAPH, WINDUP, SLAM, RECOVER,
		SWEEP, CAST, FEINT, ROAR, HURT, PHASE, DEATH }

@export var max_hp: int = 240
@export var slam_damage: int = 20
@export var sweep_damage: int = 18
@export var spikes_damage: int = 15
@export var engage_distance: float = 72.0   # 停步距离：贴到 72px 停车（砸地 160 / 横扫 130 都罩得住，留出走位空间）
@export var melee_distance: float = 160.0   # P1/P2/P3 近战距离带上限
@export var cast_distance: float = 240.0    # P5/P6 组合技的距离线
@export var slam_radius: float = 160.0      # 砸地爆炸半径（以 Boss 脚底为圆心，原 130→160 扩大判定）
@export var spikes_count: int = 3           # 一阶段地刺数（面前一排）
@export var phase2_spikes_count: int = 5    # 二阶段地刺变 5 根
@export var spikes_spacing: float = 240.0   # 地刺间距
@export var spike_interval: float = 0.25    # 地刺一根一根冒的间隔（留躲避空间）
@export var chase_speed: float = 85.0    # CHASE 追击速度（常态移动，二阶段 ×1.2）
@export var aggro_distance: float = 420.0  # 玩家走进这个距离才算"撞见"Boss，此前一直待机不动
# 走位步（选招间隙的短促逼近/拉开，避免全程钉死）
@export var step_speed: float = 120.0     # STEP 走位速度
@export var step_min_time: float = 0.22   # STEP 最短时长
@export var step_max_time: float = 0.40   # STEP 最长时长
@export var step_chance: float = 0.55     # 出招前触发走位步的概率（距离超出近战带时必走）
# 出招节奏（提速：前摇/起手更短，间隙更紧）
@export var telegraph_slam_time: float = 0.12   # 砸地前预兆：身体下沉帧（早于裂纹预警出现）
@export var telegraph_roar_time: float = 0.7    # P8 怒吼：全场预警 + 震屏时长
@export var windup_duration: float = 0.85  # 砸地起势+高举（裂纹预警全程保持，挥下前走完）
@export var swing_time: float = 0.12     # 砸地挥下（站定，无前踏）
@export var impact_time: float = 0.18    # 迸溅停留
@export var dash_time: float = 0.34      # 前冲砸地：起势前段冲刺时长（唯一允许改 x 的出招位移）
@export var dash_speed: float = 260.0    # 前冲速度（0.34s ≈ 88px，结束立即锁速）
@export var sweep_windup: float = 0.20   # 横扫起手时长（补偿无地面预警）
@export var sweep_total: float = 0.62    # 横扫全程
# REST 分级硬直（基准值，实际取基准±幅度随机；二阶段 ×0.75 再 -0.2s）
@export var rest_sweep: float = 0.45      # 横扫后
@export var rest_slam: float = 0.55       # 砸地/前冲砸地后
@export var rest_combo: float = 0.65      # 组合技收尾
@export var observe_min: float = 0.28     # OBSERVE 观察窗口（站定）
@export var observe_max: float = 0.44
@export var observe_forced: float = 0.18  # 冷却全空时的强制观察（重选）
@export var think_after_hurt: float = 0.12 # 受击硬直结束后回 OBSERVE 的最短间隔
# 韧性：连续受击满 poise_hits 次才进一次短硬直（出招态完全霸体），防止玩家连点锁死 Boss
@export var poise_hits: int = 3
@export var poise_reset_time: float = 0.8  # 距上次受击超过该时长则韧性清零
@export var hurt_duration: float = 0.14    # 单次受击硬直时长（短，不清招式队列）
# Pattern 独立冷却（整体下调约 40%，让连招更频繁）
@export var cd_p1: float = 0.6
@export var cd_p2: float = 0.6
@export var cd_p3: float = 1.8
@export var cd_p4: float = 1.8
@export var cd_p5: float = 1.8
@export var cd_p6: float = 1.8
@export var cd_p7: float = 1.6
@export var cd_p8: float = 2.8
@export var combo_lock_time: float = 1.0  # 开局保护：撞见玩家后前 1.0s 不出 P6 地刺组合
@export var phase2_hp: int = 120
@export var counter_hit_threshold: int = 3
@export var counter_range: float = 145.0
@export var counter_cooldown: float = 4.0
@export var counter_hit_window: float = 1.2

const PAT_WEIGHTS := {"P1": 25, "P2": 30, "P3": 25, "P4": 30, "P5": 30, "P6": 40, "P7": 15, "P8": 20}

var hp: int = max_hp
var state: State = State.IDLE
var phase: int = 1

var _state_timer := 0.0
var _idle_wait := 0.0             # IDLE（未激活）的待机计时
var _facing := 1
var _face_check_t := 0.0          # 朝向检查计时（每 0.3s 查一次玩家方向）
var _face_cd := 0.0               # 翻转后的冷却（0.25s 内不再翻转）
var _last_settle_at := -10.0      # 上次受击结算时刻（0.15s 结算一次）
var _counter_hits := 0
var _counter_cd := 0.0
var _counter_window_left := 0.0
var _poise_count := 0             # 韧性计数：连续受击满 poise_hits 次才进短硬直
var _last_hit_at := -10.0         # 上次受击时刻（超 poise_reset_time 无受击则韧性清零）
var _step_dir := 0.0              # STEP 走位方向
var _step_total := 0.0            # 本次 STEP 时长
var _aggro := false               # 是否已经"撞见"玩家（false 时只待机，不追不走）
var _slam_target := Vector2.ZERO  # 砸地中心 = Boss 自己脚下
var _sweep_hit_done := false      # 本次横扫是否已生成判定
var _sweep_shaken := false        # 本次横扫命中抖动是否已播
var _cast_spawned := false        # 本次施放是否已迸发地刺
var _fight_time := 0.0            # 撞见玩家后的战斗时长（P6 开局保护用）

# --- Pattern 状态 ---
var _pat_cd := {}                 # 各 pattern 剩余冷却
var _recent: Array[String] = []   # 最近 2 次 pattern（禁连续重复）
var _pending: Array[String] = []  # 当前 pattern 剩余步骤
var _cur_pattern := "-"           # 正在执行的 pattern（验收日志用）
var _pattern_is_combo := false    # P3/P6/P8 = 组合技（收尾硬直 0.75s）
var _force_short_think := false   # 冷却全空 → 下次 OBSERVE 强制 0.3s
var _think_total := 0.4
var _recover_total := 0.5
var _telegraph_kind := ""         # "slam" / "roar"
var _dash_mode := false           # P5 前冲砸地：起势前段单次冲刺、结束立即锁速
var _recover_kind := "slam"       # 本轮硬直对应的招式（slam/sweep/combo）
var _feint_flip := 0.0

# --- 位移抖动 / 震屏 ---
var _shake_t := 0.0               # 横扫命中后本体 3px 抖动剩余时长
var _cam: Camera2D = null         # 玩家相机引用（P8 震屏用）
var _cam_shake_left := 0.0

# 各帧在“脚底位置”上的对齐偏移：图集里每帧内容高度不同（高举/迸溅/碎裂帧更矮），
# 精灵居中绘制会让高举帧悬空、碎裂帧飘起来；这里按扫描出的接地基准行逐帧下压，
# 保证任何一帧的脚底都贴在地面线上（正值 = 向下压）。
#   （Sprite2D 的 offset 会被节点 scale 一起缩放，所以这里的数值是"缩放前"的本地像素：
#     脚底目标 = node.y + 48 + 2px 下压，换算后得到下面各值。）
const OFFSET_IDLE := 7.2
const OFFSET_HURT: Array = [23.4, 22.4, 32.4]
const OFFSET_ATTACK: Array = [5.9, 7.9, 7.9, 10.4, 19.9]
const OFFSET_DEATH: Array = [42.4, 49.4, 46.4, 63.4, 78.9, 80.4, 90.9]
const OFFSET_PHASE := 18.0
# 行走图（boss_stone_golem_walk.png，2 行 3 列 6 帧）：分辨率约为攻击图集的 2 倍，
# 所以用独立缩放；offset 按每帧"落脚帧最低行"对齐地面（脚底目标 = node.y + 48 + 2px 下压）
const WALK_SCALE := 0.235
const OFFSET_WALK: Array = [12.3, 10.3, -5.7, 10.8, 9.3, -1.7]
# 横扫/施放（boss_stone_golem_attacks2.png，新版 1337×1176）：帧高约 187/211，缩放 0.503/0.458 对齐 95px 体型；
# offset 按每帧主身体底行（脚底）对齐地面（脚底目标 = node.y + 48 + 2px 下压）
const SWEEP_SCALE := 0.503
const OFFSET_SWEEP: Array = [5.9, 6.4, 5.9, 5.9, 5.9, 5.9]
const CAST_SCALE := 0.458
const OFFSET_CAST: Array = [2.7, 4.7, 4.2, 4.2, 5.2]
# 死亡碎裂 7 帧的每帧时长（与 boss_moss_guardian_frames.tres 的 death 动画 speed 对齐）
const DEATH_FRAME_TIME := 0.14

# --- 屏幕顶部血条（纯显示层，血量仍由本脚本 hp/max_hp 维护）---
# 固定在画面上方正中、名字写在血条左侧；两阶段与二阶段弹窗表现全部内置。
const BOSS_BAR_SCRIPT := preload("res://scenes/enemies/boss_hp_bar.gd")

var _hp_bar = null                               # BossHpBar 实例（血条根节点）

# --- 出招预警（ground-crack-warn 16 帧地面裂纹动画：砸地单个 + P8 怒吼全场多个）---
# 原来用 aoe-circle-warn 红色虚线圈，圈正好以 Boss 脚下为圆心、半径 160，
# 看上去等于给本体套了一圈环；改成从落点向四周炸开的地面裂纹：
# 同样表达"这里要炸开"，但不再有任何东西环绕本体。
# 裂纹画在地面上（低于本体绘制）；动画自带「裂纹扩散→中心爆闪→淡出」的倒计时过程，
# 播速按预警可见时长缩放，使整个动画恰好在挥下前走完。
# 以下全部 @export：可在 Godot Inspector 里按实例人工调整（选中 Boss 节点改数值即可）。
@export_group("预警裂纹")
const WARN_FRAMES := preload("res://scenes/combat/ground_crack_warn_frames.tres")
const WARN_ANIM := &"crack"
# 清单 pivot (42,34) vs 纹理中线 (42,28)：偏移 6px，把"裂纹爆点"对齐到节点原点
const WARN_PIVOT_OFFSET := Vector2(0, -6)
@export_range(0.0, 6.0, 0.01) var warn_crack_scale := 3.81   # 横向缩放：帧源 84 宽 × 3.81 ≈ 320 = 砸地直径 2×半径 160（随判定扩大）
@export_range(0.05, 2.0, 0.01) var warn_crack_squash := 0.30 # 纵向压扁：只作用于高度，贴合地面扁椭圆
@export_range(0.0, 64.0, 0.5) var warn_crack_sink := 4.0     # 垂直位置：裂纹爆点 = 地面线 + 该值

var _warn_crack: AnimatedSprite2D = null
var _warn_total := 1.15           # 砸地预警可见总时长（= 起势 windup_duration，挥下前全程保持）
# P8 全场预警标记
var _roar_marks: Array[AnimatedSprite2D] = []

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	_play_anim("idle")
	sprite.frame_changed.connect(_on_frame_changed)
	_build_warnings()
	# 屏幕顶部血条（固定在画面上方居中、名字在血条左侧；二阶段缩半变橙并弹出阶段弹窗，见 scenes/enemies/boss_hp_bar.gd）
	_hp_bar = BOSS_BAR_SCRIPT.new()
	_hp_bar.boss_name_text = "苔林遗迹守卫"
	add_child(_hp_bar)
	_hp_bar.update_hp(hp, max_hp)
	_hp_bar.set_bar_visible(false)   # 玩家撞见 Boss 前只待机，血条先隐藏
	health_changed.connect(_hp_bar.update_hp)
	for id: String in PAT_WEIGHTS:
		_pat_cd[id] = 0.0
	print("[苔林遗迹守卫 %s] 苏醒（HP %d，两阶段，Pattern 制状态机）" % [name, max_hp])

## --- 出招预警（地面裂纹）---
## 画在地面上：节点插到子节点最前（先于本体 Sprite 绘制 → 在地面之上、Boss 本体之下）。
func _build_warnings() -> void:
	_warn_crack = _make_warning(warn_crack_scale)

func _make_warning(scl: float) -> AnimatedSprite2D:
	var s := AnimatedSprite2D.new()
	s.sprite_frames = WARN_FRAMES
	s.scale = Vector2(scl, scl * warn_crack_squash)   # 宽由横向缩放定，高再乘压扁系数
	s.offset = WARN_PIVOT_OFFSET                     # 裂纹爆点对齐节点原点
	s.visible = false
	add_child(s)
	move_child(s, 0)     # 排在 Sprite 之前：盖住地面、不遮 Boss 本体
	return s

## 把预警动画播速调到在 dur 秒内正好走完（帧表 19 帧 / 15.38fps ≈ 1.235s）
func _play_warn_anim(s: AnimatedSprite2D, dur: float, from: int = 0) -> void:
	var frames_dur := float(WARN_FRAMES.get_frame_count(WARN_ANIM)) / WARN_FRAMES.get_animation_speed(WARN_ANIM)
	s.speed_scale = frames_dur / maxf(dur, 0.01)
	s.visible = true
	s.play(WARN_ANIM)
	s.frame = clampi(from, 0, WARN_FRAMES.get_frame_count(WARN_ANIM) - 1)

func _show_warning_crack() -> void:
	# 裂纹整体铺在地面草皮上，不悬在空中；挥下前全程保持
	_warn_crack.position = Vector2(0, FOOT_OFFSET + warn_crack_sink)
	_play_warn_anim(_warn_crack, _warn_total)

func _hide_warnings() -> void:
	_warn_crack.visible = false
	_warn_crack.stop()
	for m in _roar_marks:
		if is_instance_valid(m):
			m.visible = false
			m.stop()

## --- 震屏（P8 怒吼用）：抖玩家相机 offset，结束归零 ---
func _start_cam_shake(dur: float) -> void:
	var p := _nearest_player()
	if p == null:
		return
	var cams := p.find_children("*", "Camera2D", true, false)
	if not cams.is_empty():
		_cam = cams[0] as Camera2D
		_cam_shake_left = dur

func _stop_cam_shake() -> void:
	_cam_shake_left = 0.0
	if _cam != null:
		_cam.offset = Vector2.ZERO

## 播帧时逐帧对齐脚底（行走/横扫/施放图集分辨率各不同）
func _on_frame_changed() -> void:
	match sprite.animation:
		"walk":
			var fi: int = clampi(sprite.frame, 0, OFFSET_WALK.size() - 1)
			_set_visual(WALK_SCALE, float(OFFSET_WALK[fi]))
		"sweep":
			var fs: int = clampi(sprite.frame, 0, OFFSET_SWEEP.size() - 1)
			_set_visual(SWEEP_SCALE, float(OFFSET_SWEEP[fs]))
		"cast":
			var fc: int = clampi(sprite.frame, 0, OFFSET_CAST.size() - 1)
			_set_visual(CAST_SCALE, float(OFFSET_CAST[fc]))

func _physics_process(delta: float) -> void:
	if state == State.DEATH:
		# 逐帧推进碎裂动画（7 帧），保证每帧碎石都贴着地面
		_state_timer += delta
		velocity.x = 0.0
		_show_death_frame(int(_state_timer / DEATH_FRAME_TIME))
		return
	# 重力贴地
	if not is_on_floor():
		velocity.y += 900.0 * delta
	else:
		velocity.y = 0.0

	# 砸地预警的倒计时由动画帧本身表现（虚线圈逐格填充→闪→淡出），无需再叠加 alpha 呼吸。
	# 横扫命中后本体 3px 抖动
	if _shake_t > 0.0:
		_shake_t -= delta
		sprite.offset.x = 3.0 * sin(_shake_t * 80.0)
		if _shake_t <= 0.0:
			sprite.offset.x = 0.0
	# P8 震屏
	if _cam_shake_left > 0.0:
		_cam_shake_left -= delta
		if _cam != null:
			_cam.offset = Vector2(randf_range(-4, 4), randf_range(-4, 4))
		if _cam_shake_left <= 0.0:
			_stop_cam_shake()

	var p := _nearest_player()
	_state_timer += delta
	_counter_cd = maxf(0.0, _counter_cd - delta)
	_counter_window_left = maxf(0.0, _counter_window_left - delta)
	if _counter_window_left <= 0.0:
		_counter_hits = 0
	if _counter_hits >= counter_hit_threshold and _counter_cd <= 0.0 and p != null \
			and state in [State.CHASE, State.STEP, State.THINK, State.HURT]:
		if absf(p.global_position.x - global_position.x) <= counter_range \
				and EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK, 80.0):
			_counter_hits = 0
			_counter_cd = counter_cooldown
			_pending.clear()
			_face_cd = 0.0
			_update_facing(p)
			_begin_slam(false)
			print("[苔林遗迹守卫 %s] 贴身反击：预警砸地" % name)
		else:
			_counter_hits = 0
	# 冷却计时：撞见玩家后开始战斗计时（开局前 3s 禁 P6）；CD 走完归零
	if _aggro:
		_fight_time += delta
	for id: String in _pat_cd:
		_pat_cd[id] = maxf(0.0, _pat_cd[id] - delta)

	# 朝向：每 0.3s 检查一次玩家方向，翻转后 0.25s 冷却；出招期间方向锁定
	_face_cd = maxf(0.0, _face_cd - delta)
	if state in [State.IDLE, State.CHASE, State.STEP, State.THINK]:
		_face_check_t += delta
		if _face_check_t >= 0.3:
			_face_check_t = 0.0
			_update_facing(p)

	velocity.x = 0.0
	match state:
		State.IDLE:
			_play_anim("idle")
			# 见到玩家之前（未进入警觉距离）只原地待机，不走来走去也不出招
			if not _aggro:
				if p != null and absf(p.global_position.x - global_position.x) <= aggro_distance \
						and EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK, 80.0):
					_aggro = true
					boss_engaged.emit()
					if _hp_bar != null:
						_hp_bar.set_bar_visible(true)   # 撞见玩家后才亮出血条
					print("[苔林遗迹守卫 %s] 撞见玩家，开始追击" % name)
					_enter_chase()
				return
			if p == null:
				return
			_idle_wait -= delta
			if _idle_wait <= 0.0:
				_enter_think(randf_range(observe_min, observe_max))
		State.CHASE:
			# 全速追击（唯一常态移动状态）；进停步 96px 停车 → 站定观察
			_play_anim("walk")
			if p == null:
				_enter_idle(0.4)
			else:
				var gap: float = p.global_position.x - global_position.x
				velocity.x = 0.0 if absf(gap) < 12.0 else clampf(gap, -1.0, 1.0) * _chase_speed_now()
				if absf(gap) <= engage_distance:
					velocity.x = 0.0     # 停步，立即锁速
					_enter_step_or_think()
		State.STEP:
			# 走位步：选招间隙短促逼近/拉开，带 walk 动画，避免全程钉死；到时或贴近则进 OBSERVE 出招
			_play_anim("walk")
			velocity.x = _step_dir * _step_speed_now()
			if p == null:
				velocity.x = 0.0
				_enter_think(observe_forced if _force_short_think else randf_range(observe_min, observe_max))
				_force_short_think = false
			else:
				var gap_s: float = p.global_position.x - global_position.x
				var closing := signf(_step_dir) == signf(gap_s)
				if _state_timer >= _step_total or (closing and absf(gap_s) <= engage_distance * 0.8):
					velocity.x = 0.0
					_enter_think(observe_forced if _force_short_think else randf_range(observe_min, observe_max))
					_force_short_think = false
		State.THINK:
			# OBSERVE 观察窗口 0.5~0.7s：站定不动（x 锁死），结束立刻选招 + 出招；
			# 玩家拉开距离（超出近战带上限）就不站着干等，回 CHASE 继续贴近
			_play_anim("idle")
			if p == null:
				_enter_idle(0.4)
			elif absf(p.global_position.x - global_position.x) > melee_distance:
				_enter_chase()
			elif _state_timer >= _think_total:
				if not _pending.is_empty():
					_run_next_step()     # 假动作等中途步骤 → 直接执行下一步
				else:
					_decide_next(p)
		State.TELEGRAPH:
			velocity.x = 0.0     # 预兆帧站定（方向已锁定）
			_run_telegraph()
		State.WINDUP:
			# 起势高举 1.15s 站定（裂纹预警全程保持）；P5 前冲变体：仅前 0.30s 单次冲刺 60px，
			# 冲刺结束立即锁速（velocity 回默认 0），剩余起势时间站定，禁止惯性滑行
			_show_attack_frame(0 if _state_timer < windup_duration * 0.35 else 1)
			if _dash_mode and _state_timer < dash_time:
				velocity.x = _facing * dash_speed
			if _state_timer >= windup_duration:
				velocity.x = 0.0
				state = State.SLAM
				_state_timer = 0.0
		State.SLAM:
			# 挥下 0.12s，站定不动（无前踏）
			_show_attack_frame(2 if _state_timer < swing_time * 0.5 else 3)
			if _state_timer >= swing_time:
				_do_slam_impact()
		State.RECOVER:
			# 出招后硬直：不可选招、不可移动
			velocity.x = 0.0
			if _state_timer < impact_time and _recover_kind == "slam":
				_show_attack_frame(4)     # 砸地迸溅帧
			elif _state_timer < impact_time * 0.5 and _recover_kind == "sweep":
				_show_atk2_frame("sweep", 5)   # 横扫收势
			else:
				_play_anim("idle")
			if _state_timer >= _recover_total:
				if not _pending.is_empty():
					_run_next_step()
				else:
					_enter_think(randf_range(observe_min, observe_max))
		State.SWEEP:
			# 起手 0.27s（补偿无地面预警）→ 后拉 → 挥出（判定）→ 弧光 → 收势；全程站定不滑步
			var st := _state_timer
			var fi := 0
			if st < sweep_windup:
				fi = 0
			elif st < sweep_windup + 0.10:
				fi = 1
			elif st < sweep_windup + 0.20:
				fi = 2
			elif st < sweep_windup + 0.30:
				fi = 3
			elif st < sweep_windup + 0.38:
				fi = 4
			else:
				fi = 5
			_show_atk2_frame("sweep", fi)
			if st >= sweep_windup + 0.10 and not _sweep_hit_done:
				_sweep_hit_done = true
				var slash: Area2D = SLASH_SCENE.instantiate()
				# 刺猬时间反伤来源：写入 Boss（add_child 前写入），命中时由玩家侧结算
				slash.set("damage_source", self)
				var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
				parent.add_child(slash)
				slash.setup(global_position, sweep_damage, _facing > 0)
				print("[苔林遗迹守卫 %s] 横扫！身前弧光（伤害 %d，起手 %.2fs）" % [
					name, sweep_damage, sweep_windup])
			if st >= sweep_windup + 0.20 and not _sweep_shaken:
				_sweep_shaken = true
				_shake_t = 0.12   # 命中后 0.1s 本体 3px 抖动
			if st >= sweep_total:
				# 组合技（P3/P6/P8）的收尾横扫用组合硬直；单独横扫用横扫硬直
				_enter_recover("combo" if (_pattern_is_combo and _pending.is_empty()) else "sweep")
		State.CAST:
			# 施放动画自动播帧；0.2s 起逐根 spawn 地刺（+0.25s 鼓包预兆 = 0.45s 命中时机不变）；站定
			_play_anim("cast")
			if _state_timer >= 0.2 and not _cast_spawned:
				_cast_spawned = true
				if p != null:
					_spawn_spikes_row(p)
				print("[苔林遗迹守卫 %s] 施放地刺（P%d：%d 根，每根伤害 %d，0.25s 鼓包预兆）" % [
					name, phase, _spike_count_now(), spikes_damage])
			if _state_timer >= 0.7:
				if not _pending.is_empty():
					_run_next_step()     # 地刺 → 立刻接横扫（不留硬直）
				else:
					_enter_recover("combo")
		State.FEINT:
			# P7 假动作：原地后拉蓄力但不接招，OBSERVE 后立刻横扫（x 锁死）
			_feint_flip += delta
			_show_atk2_frame("sweep", 1 if int(_feint_flip / 0.15) % 2 == 0 else 0)
			if _state_timer >= 0.5:
				_enter_think(observe_forced)   # pending 里还有 sweep，OBSERVE 结束立刻接
		State.ROAR:
			# P8：怒吼蓄力（phase 动画站定），全场预警 + 震屏已在进入时铺好
			velocity.x = 0.0
			_play_anim("phase")
			if _state_timer >= telegraph_roar_time:
				_spawn_all_field_spikes()
				_clear_roar_marks()
				_stop_cam_shake()
				_enter_recover("combo")
		State.HURT:
			# 受击：低头蜷身 hurt_duration 秒，然后回 THINK（不回待机、不清招式队列）
			velocity.x = 0.0
			if _state_timer >= hurt_duration:
				_enter_think(think_after_hurt)
		State.PHASE:
			# 阶段转换 1.5s 无敌（动画 loop=false 播完停在最后一帧）
			velocity.x = 0.0
			if _state_timer >= 1.5:
				_enter_think(observe_min)
	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

func _chase_speed_now() -> float:
	return chase_speed * _speed_mult()

func _step_speed_now() -> float:
	return step_speed * _speed_mult()

func _speed_mult() -> float:
	return 1.2 if phase == 2 else 1.0

## 二阶段节奏系数：观察/硬直/冷却整体压缩，出招更凶
func _tempo_mult() -> float:
	return 0.75 if phase == 2 else 1.0

## 选招间隙：按概率/距离插入一次短促走位步（STEP），再进 OBSERVE 出招。
## 距离超出近战带必走位（逼近或拉开），近身时按 step_chance 随机小步调整站位。
func _enter_step_or_think() -> void:
	var p := _nearest_player()
	if p == null:
		_enter_think(randf_range(observe_min, observe_max))
		return
	var gap: float = p.global_position.x - global_position.x
	var dist: float = absf(gap)
	var far := dist > melee_distance
	if far or randf() < step_chance:
		var dir := 1.0 if gap >= 0.0 else -1.0
		# 远了逼近；近了有小概率短促后撤拉开再打，构成拉扯
		if not far and randf() < 0.30:
			dir = -dir
		_step_dir = dir
		_step_total = randf_range(step_min_time, step_max_time) * _tempo_mult()
		state = State.STEP
		_state_timer = 0.0
		_play_anim("walk")
		return
	_enter_think(randf_range(observe_min, observe_max))

## --- 二阶段 RECOVER 统一再乘 0.75 且减 0.2s（下限 0.12s）---
func _recover_time(base: float) -> float:
	return maxf(0.12, base * _tempo_mult() - (0.2 if phase == 2 else 0.0))

## --- Pattern 步骤执行器 ---
## pattern = 步骤队列；每步结束由对应状态决定：有下一步就直接接（P3 不留硬直），
## 最后一步结束后进 REST（按招式轻重分级）→ OBSERVE 重选招。
func _run_next_step() -> void:
	if _pending.is_empty():
		_enter_think(randf_range(observe_min, observe_max))
		return
	var step: String = _pending.pop_front()
	match step:
		"slam":
			_begin_slam(false)
		"dash_slam":
			_begin_slam(true)
		"sweep":
			_begin_sweep()
		"spikes":
			_begin_spikes()
		"feint":
			_enter_feint()
		"roar":
			_begin_roar()

## 砸地预兆：身体下沉 0.15s（早于裂纹预警出现）→ 裂纹预警 + 起势（朝向沿用当前锁定方向）
func _begin_slam(dash: bool) -> void:
	_dash_mode = dash
	_telegraph_kind = "slam"
	state = State.TELEGRAPH
	_state_timer = 0.0
	_show_hurt_frame(0)      # 身体下沉帧（预兆，早于裂纹预警）
	velocity.x = 0.0

## 横扫起手：无地面预警，直接进入挥扫（方向沿用当前锁定方向）
func _begin_sweep() -> void:
	state = State.SWEEP
	_state_timer = 0.0
	_sweep_hit_done = false
	_sweep_shaken = false
	_show_atk2_frame("sweep", 0)
	velocity.x = 0.0
	print("[苔林遗迹守卫 %s] 横扫起手（%.2fs，方向已锁定）" % [name, sweep_windup])

## 地刺步骤（P6/P3二阶段）：捶地施法，0.2s 起逐根 spawn（鼓包预兆在地刺场景内）
func _begin_spikes() -> void:
	state = State.CAST
	_state_timer = 0.0
	_cast_spawned = false
	_play_anim("cast")
	velocity.x = 0.0
	print("[苔林遗迹守卫 %s] 捶地施法，地面隆起石刺" % name)

## P8 怒吼：全场预警标记 + 震屏，0.9s 后全场地刺
func _begin_roar() -> void:
	_telegraph_kind = "roar"
	state = State.ROAR
	_state_timer = 0.0
	velocity.x = 0.0
	_play_anim("phase")
	SfxManager.play("boss_roar", global_position)
	_start_cam_shake(telegraph_roar_time)
	_spawn_roar_marks()
	print("[苔林遗迹守卫 %s] 怒吼！全场预警 %.1fs（震屏）" % [name, telegraph_roar_time])

## P7 假动作步骤
func _enter_feint() -> void:
	state = State.FEINT
	_state_timer = 0.0
	_feint_flip = 0.0

## 预兆状态推进（按种类分流）
func _run_telegraph() -> void:
	match _telegraph_kind:
		"slam":
			# 0.15s 下沉帧结束 → 地面裂纹预警出现（1.15s 挥下前全程保持）+ 起势高举
			if _state_timer >= telegraph_slam_time:
				_warn_total = windup_duration   # 先设时长，_show_warning_crack 据此定动画播速
				_show_warning_crack()
				state = State.WINDUP
				_state_timer = 0.0
				_show_attack_frame(0)
				print("[苔林遗迹守卫 %s] 起手：%s砸地（起势 %.2fs，地面裂纹预警全程保持）" % [
					name, "前冲" if _dash_mode else "", windup_duration])
		"roar":
			pass     # ROAR 状态自带计时

## 砸地命中瞬间：以 Boss 脚下为中心生成全向爆炸；pattern 还有下一步就直接接（不留硬直）
func _do_slam_impact() -> void:
	_hide_warnings()
	var blast: Area2D = BLAST_SCENE.instantiate()
	# 刺猬时间反伤来源：写入 Boss（add_child 前写入），命中时由玩家侧结算
	blast.set("damage_source", self)
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(blast)
	blast.setup(global_position + Vector2(0, FOOT_OFFSET), slam_damage, slam_radius,
			impact_time, _facing > 0)
	print("[苔林遗迹守卫 %s] 砸地！以自身为中心半径 %.0f 迸溅，伤害 %d" % [
		name, slam_radius, slam_damage])
	if not _pending.is_empty():
		_run_next_step()     # P3：砸地 → 横扫 直接接，不留硬直
	else:
		_enter_recover("slam")

func _enter_recover(kind: String) -> void:
	state = State.RECOVER
	_state_timer = 0.0
	_recover_kind = kind
	# REST 分级：砸地/前冲砸地 1.5~1.9 / 横扫 1.3~1.6 / 组合技 1.6~2.0（基准±幅度随机，二阶段 -0.2s）
	var base := rest_slam
	var spread := 0.2
	if kind == "sweep":
		base = rest_sweep
		spread = 0.15
	elif kind == "combo":
		base = rest_combo
	_recover_total = _recover_time(randf_range(base - spread, base + spread))

func _spike_count_now() -> int:
	return spikes_count if phase == 1 else phase2_spikes_count

## 朝 Boss 面前方向依次迸发一排地刺（不追踪玩家脚下）：
## 全部落在 Boss 所在平面，从身前 120px 开始每隔 spikes_spacing 一根，
## 一根一根连续冒出（间隔 spike_interval），每根自带 0.25s 地面鼓包预兆
func _spawn_spikes_row(_p: Node2D) -> void:
	var plane: float = global_position.y + FOOT_OFFSET   # Boss 自己脚下的地面
	var count := _spike_count_now()
	var order: Array[float] = []
	for i in count:
		order.append(global_position.x + _facing * (120.0 + spikes_spacing * i))
	_spawn_spikes_seq(order, plane)

## P8 全场地刺：Boss 两侧 ±600px 每隔 240px 一根（共 6 根），同时迸发
func _spawn_all_field_spikes() -> void:
	var plane: float = global_position.y + FOOT_OFFSET
	var order: Array[float] = []
	for i in range(-2, 3):
		if i == 0:
			continue     # 脚下一根不留（怒吼本体脚下安全区，鼓励贴近）
		order.append(global_position.x + 240.0 * i)
	_spawn_spikes_seq(order, plane)
	print("[苔林遗迹守卫 %s] 全场地刺迸发（%d 根）" % [name, order.size()])

## 落点是否被静态障碍（墙面/岩石等）占据：只查地面上缘以上的空间（不含地面本身），
## 被占据则这根地刺不冒出，避免石刺与障碍物穿插重合
func _spike_blocked(x: float, plane: float) -> bool:
	var space := get_world_2d().direct_space_state
	var shape := RectangleShape2D.new()
	shape.size = Vector2(34, 52)                            # 单根地刺全开占位（随影刺缩小同步收窄）
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.transform = Transform2D(0.0, Vector2(x, plane - 28))  # 覆盖 plane-54 ~ plane-2，不碰地面体
	q.collision_mask = 2                                    # 只查静态障碍层
	q.collide_with_areas = false
	q.collide_with_bodies = true
	return not space.intersect_shape(q, 1).is_empty()

## 逐根生成地刺（异步）：每根间隔 spike_interval；Boss 死亡即停止后续；障碍物占位则跳过
func _spawn_spikes_seq(order: Array[float], plane: float) -> void:
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	for i in order.size():
		if i > 0:
			await get_tree().create_timer(spike_interval).timeout
		if not is_inside_tree() or state == State.DEATH:
			return    # 施放中被打断（死亡），剩余地刺不再冒出
		if _spike_blocked(order[i], plane):
			print("[苔林遗迹守卫 %s] 地刺落点 x=%.0f 被障碍物占据，跳过" % [name, order[i]])
			continue
		var spikes: Area2D = SPIKES_SCENE.instantiate()
		# 刺猬时间反伤来源：写入 Boss（add_child 前写入），命中时由玩家侧结算
		spikes.set("damage_source", self)
		parent.add_child(spikes)
		spikes.setup(Vector2(order[i], plane), spikes_damage, i % 3)

## P8 全场预警标记：每个落点铺一小片地面裂纹
func _spawn_roar_marks() -> void:
	var plane_y: float = FOOT_OFFSET + warn_crack_sink
	for i in range(-2, 3):
		if i == 0:
			continue
		if _spike_blocked(global_position.x + 240.0 * i, global_position.y + FOOT_OFFSET):
			continue     # 落点被障碍物占据：标记与地刺一并不出
		var m := AnimatedSprite2D.new()
		m.sprite_frames = WARN_FRAMES
		m.scale = Vector2(0.3, 0.3 * warn_crack_squash)
		m.offset = WARN_PIVOT_OFFSET
		m.position = Vector2(240.0 * i, plane_y)
		add_child(m)
		move_child(m, 0)
		_roar_marks.append(m)
		_play_warn_anim(m, telegraph_roar_time)

func _clear_roar_marks() -> void:
	for m in _roar_marks:
		if is_instance_valid(m):
			m.queue_free()
	_roar_marks.clear()

## 在 x 处从上往下打射线找地面 y（排除 Boss 自己与目标角色；找不到返回 NAN）
func _ground_y_at(x: float, from_y: float, target: Node2D = null) -> float:
	var space := get_world_2d().direct_space_state
	var exclude: Array[RID] = [get_rid()]
	if target is CollisionObject2D:
		exclude.append((target as CollisionObject2D).get_rid())
	var from := Vector2(x, from_y)
	var to := Vector2(x, from_y + 600.0)
	for _i in 4:
		var query := PhysicsRayQueryParameters2D.create(from, to, FLOOR_MASK)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return NAN
		var col = hit.get("collider")
		if col is StaticBody2D:
			return (hit["position"] as Vector2).y
		if col is CollisionObject2D:
			exclude.append((col as CollisionObject2D).get_rid())
		else:
			return NAN
	return NAN

## --- 走位 / 等待 ---
func _enter_chase() -> void:
	state = State.CHASE
	_state_timer = 0.0
	_play_anim("walk")

## OBSERVE 观察窗口（站定，x 锁死；朝向由 0.3s 节奏检查）
func _enter_think(dur: float) -> void:
	state = State.THINK
	_state_timer = 0.0
	_think_total = dur * _tempo_mult()
	_play_anim("idle")

func _enter_idle(wait: float) -> void:
	state = State.IDLE
	_state_timer = 0.0
	_idle_wait = wait
	_play_anim("idle")

## --- 选招：Pattern 表（距离带 + 独立冷却 + 权重随机 + 禁连续重复）---
func _pattern_eligible(id: String, d: float) -> bool:
	match id:
		"P1", "P2", "P3":
			return d <= melee_distance
		"P4":
			return d > melee_distance and d <= cast_distance
		"P5":
			return d > 120.0 and d <= cast_distance
		"P6":
			return d > cast_distance and _fight_time >= combo_lock_time
		"P7":
			return true
		"P8":
			return phase == 2
	return false

func _pattern_steps(id: String) -> Array[String]:
	match id:
		"P1":
			return ["slam"] as Array[String]
		"P2":
			return ["sweep"] as Array[String]
		"P3":
			if phase == 2:
				return ["slam", "spikes", "sweep"] as Array[String]   # 二阶段三连
			return ["slam", "sweep"] as Array[String]
		"P4":
			return ["sweep"] as Array[String]   # 原后撤步骤因位移锁死移除，只保留横扫
		"P5":
			return ["dash_slam"] as Array[String]
		"P6":
			return ["spikes", "sweep"] as Array[String]
		"P7":
			return ["feint", "sweep"] as Array[String]
		"P8":
			return ["roar"] as Array[String]
	return [] as Array[String]

func _decide_next(p: Node2D) -> void:
	if p == null:
		_enter_idle(0.4)
		return
	var d := absf(p.global_position.x - global_position.x)
	# 权重随机：距离带内 + 冷却已好 + 不与上一次重复
	var cands: Array[String] = []
	var total := 0.0
	for id: String in PAT_WEIGHTS:
		if _pat_cd[id] > 0.0 or not _pattern_eligible(id, d):
			continue
		if not _recent.is_empty() and id == _recent[_recent.size() - 1]:
			continue     # 禁止连续重复同一个
		cands.append(id)
		total += float(PAT_WEIGHTS[id])
	if cands.is_empty():
		# 冷却全部未好（或只剩重复项）→ 进 CHASE 继续走位，THINK 强制 0.3s 后重选
		_force_short_think = true
		_enter_chase()
		return
	var roll := randf() * total
	var pick: String = cands[0]
	for id in cands:
		roll -= float(PAT_WEIGHTS[id])
		if roll <= 0.0:
			pick = id
			break
	_pat_cd[pick] = _cd_of(pick)
	_recent.append(pick)
	if _recent.size() > 2:
		_recent.pop_front()
	_cur_pattern = pick
	_pattern_is_combo = pick in ["P3", "P6", "P8"]
	_pending = _pattern_steps(pick)
	print("[苔林遗迹守卫 %s] 选招→%s（剩余CD %s）" % [name, pick, _cd_summary()])
	_run_next_step()

func _cd_of(id: String) -> float:
	var base := 0.0
	match id:
		"P1": base = cd_p1
		"P2": base = cd_p2
		"P3": base = cd_p3
		"P4": base = cd_p4
		"P5": base = cd_p5
		"P6": base = cd_p6
		"P7": base = cd_p7
		"P8": base = cd_p8
	return base * _tempo_mult()

func _cd_summary() -> String:
	var parts: Array[String] = []
	for id: String in PAT_WEIGHTS:
		parts.append("%s:%.1f" % [id, _pat_cd[id]])
	return " ".join(parts)

## --- 受击 ---
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if state == State.DEATH or state == State.PHASE:
		return
	# 每 0.15s 最多结算一次（Boss 硬直规则）
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_settle_at < 0.15:
		return
	_last_settle_at = now
	hp = maxi(0, hp - amount)
	health_changed.emit(hp, max_hp)
	SfxManager.play("boss_hurt", global_position)
	# 不击退；闪白 0.1s（不打断出招）
	sprite.modulate = Color(1.6, 1.6, 1.6)
	var t := get_tree().create_timer(0.1)
	t.timeout.connect(func():
		if state != State.DEATH:
			sprite.modulate = Color.WHITE
	)
	# 韧性/霸体：出招态（TELEGRAPH/WINDUP/SLAM/SWEEP/CAST/FEINT/ROAR/PHASE）完全霸体，
	# 其余状态连续受击满 poise_hits 次才进一次短硬直，且不清招式队列——
	# 玩家无法靠连点把 Boss 锁死在 HURT/THINK 里，Boss 能稳定打完出招循环。
	if now - _last_hit_at > poise_reset_time:
		_poise_count = 0
	_last_hit_at = now
	var in_attack := state in [State.TELEGRAPH, State.WINDUP, State.SLAM, State.SWEEP,
			State.CAST, State.FEINT, State.ROAR]
	if not in_attack and state != State.HURT:
		_poise_count += 1
		if _poise_count >= poise_hits:
			_poise_count = 0
			state = State.HURT
			_state_timer = 0.0
			_play_anim("hurt")
	if hp <= 0:
		_die()
		return
	if hp <= phase2_hp and phase == 1:
		_enter_phase2()
		return
	# 记录贴身连续受击，等到可行动的空档再反击。
	var player := _nearest_player()
	if _aggro and player != null and _counter_cd <= 0.0 \
			and absf(player.global_position.x - global_position.x) <= counter_range \
			and EnemySlope.on_same_platform(self, player, FOOT_OFFSET, FLOOR_MASK, 80.0):
		_counter_hits += 1
		_counter_window_left = counter_hit_window
	else:
		_counter_hits = 0

## --- 二阶段转换 ---
func _enter_phase2() -> void:
	phase = 2
	state = State.PHASE
	_state_timer = 0.0
	_pending.clear()
	_hide_warnings()         # 转换打断出招，预警一并收掉
	_play_anim("phase")      # 熔岩发光 5 帧，loop=false
	SfxManager.play("boss_phase_shift", global_position)
	phase_changed.emit(2)
	_clear_bullets()
	_start_cam_shake(0.6)    # 界面震荡：抖玩家相机，配合血条变色/闪白
	print("[苔林遗迹守卫 %s] 血量过半，进入二阶段（无敌 1.5s，清弹幕，节奏×0.75，速度+20%%）" % name)

## --- 死亡 ---
func _die() -> void:
	state = State.DEATH
	velocity = Vector2.ZERO
	body_collision.set_deferred("disabled", true)
	sprite.modulate = Color.WHITE
	_pending.clear()
	_hide_warnings()         # 死亡打断出招，预警一并收掉
	_clear_roar_marks()
	_stop_cam_shake()
	_state_timer = 0.0
	_show_death_frame(0)     # 7 帧碎裂，loop=false
	_clear_bullets()
	SfxManager.play("boss_death", global_position)
	boss_defeated.emit()
	print("[苔林遗迹守卫 %s] 被击败" % name)
	# 死亡动画开始 0.15s 后发掉落与死亡信号（is_boss = true）
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, true)
		died.emit(ENEMY_ID, true)
	)
	# 死亡动画 7 帧 × 1/7s ≈ 1.0s 后消失
	var t2 := get_tree().create_timer(1.1)
	t2.timeout.connect(queue_free)

## --- 工具：逐帧脚底对齐 ---
## 图集每帧内容高度不一致（高举帧更矮、迸溅帧最矮），精灵居中绘制会让这些帧"飘起来"；
## 这里在切帧时同步设置 offset.y，把该帧的接地基准行压到地面线上。
func _play_anim(anim: String) -> void:
	if sprite.animation != anim:
		sprite.play(anim)
	# 各图集分辨率不同（行走图约 2 倍、横扫/施放约 1.5 倍），切动画时同步缩放
	var scl := SPRITE_SCALE
	match anim:
		"walk":
			scl = WALK_SCALE
		"sweep":
			scl = SWEEP_SCALE
		"cast":
			scl = CAST_SCALE
	match anim:
		"walk":
			var fi: int = clampi(sprite.frame, 0, OFFSET_WALK.size() - 1)
			_set_visual(scl, float(OFFSET_WALK[fi]))
		"sweep":
			var fs: int = clampi(sprite.frame, 0, OFFSET_SWEEP.size() - 1)
			_set_visual(scl, float(OFFSET_SWEEP[fs]))
		"cast":
			var fc: int = clampi(sprite.frame, 0, OFFSET_CAST.size() - 1)
			_set_visual(scl, float(OFFSET_CAST[fc]))
		"hurt":
			_set_visual(scl, float(OFFSET_HURT[0]))
		"phase":
			_set_visual(scl, OFFSET_PHASE)
		_:
			_set_visual(scl, OFFSET_IDLE)

func _show_attack_frame(i: int) -> void:
	if sprite.animation != "attack":
		sprite.play("attack")
	var fi: int = clampi(i, 0, OFFSET_ATTACK.size() - 1)
	sprite.frame = fi
	_set_visual(SPRITE_SCALE, float(OFFSET_ATTACK[fi]))

func _show_hurt_frame(i: int) -> void:
	if sprite.animation != "hurt":
		sprite.play("hurt")
	var fi: int = clampi(i, 0, OFFSET_HURT.size() - 1)
	sprite.frame = fi
	_set_visual(SPRITE_SCALE, float(OFFSET_HURT[fi]))

func _show_death_frame(i: int) -> void:
	if sprite.animation != "death":
		sprite.play("death")
	var fi: int = clampi(i, 0, OFFSET_DEATH.size() - 1)
	sprite.frame = fi
	_set_visual(SPRITE_SCALE, float(OFFSET_DEATH[fi]))

## 横扫/施放（attacks2 图集）逐帧控制：切帧 + 对应缩放与脚底对齐
func _show_atk2_frame(anim: String, i: int) -> void:
	if sprite.animation != anim:
		sprite.play(anim)
	var arr: Array = OFFSET_SWEEP if anim == "sweep" else OFFSET_CAST
	var scl: float = SWEEP_SCALE if anim == "sweep" else CAST_SCALE
	var fi: int = clampi(i, 0, arr.size() - 1)
	sprite.frame = fi
	_set_visual(scl, float(arr[fi]))

func get_behavior_name() -> String:
	match state:
		State.IDLE:
			return "待机"
		State.CHASE:
			return "追击"
		State.STEP:
			return "走位"
		State.THINK:
			return "观察"
		State.TELEGRAPH:
			return "出招预兆"
		State.WINDUP:
			return "砸地前摇"
		State.SLAM:
			return "砸地"
		State.RECOVER:
			return "招式硬直"
		State.SWEEP:
			return "横扫"
		State.CAST:
			return "施放地刺"
		State.FEINT:
			return "假动作"
		State.ROAR:
			return "怒吼"
		State.HURT:
			return "受击硬直"
		State.PHASE:
			return "阶段转换"
		State.DEATH:
			return "死亡"
	return "未知"

## 朝向检查（每 0.3s 由状态机调用）：需要翻转且不在冷却时才翻转，翻转后 0.25s 冷却
func _update_facing(p: Node2D) -> void:
	if p == null or _face_cd > 0.0:
		return
	var dir := 1 if p.global_position.x > global_position.x else -1
	if dir == _facing:
		return
	_facing = dir
	sprite.flip_h = _facing < 0
	_face_cd = 0.25

## 前方脚下是否还有地面（防追击掉坑）：交给 EnemySlope，斜坡不再误判断崖
func _ground_ahead(target_x: float) -> bool:
	var dir: float = 1.0 if target_x > global_position.x else -1.0
	return EnemySlope.has_floor_ahead(self, dir, BODY_HALF_W + 16.0, FOOT_OFFSET, FLOOR_MASK)

## 清弹幕：把场上所有敌方弹道清掉（毒圈等地面持续区不属于弹幕，保留）
func _clear_bullets() -> void:
	for b in get_tree().get_nodes_in_group("enemy_bullets"):
		b.queue_free()

func _nearest_player() -> Node2D:
	var players := get_tree().get_nodes_in_group("players")
	if players.is_empty():
		# 兜底：正式 player 早期可能没进组；current_scene 可能为空（切场景间隙），空则不找
		var cs := get_tree().current_scene
		if cs != null:
			return cs.find_child("Player", true, false) as Node2D
		return null
	var best: Node2D = null
	var best_d := INF
	for p in players:
		if p is Node2D:
			var d: float = global_position.distance_squared_to((p as Node2D).global_position)
			if d < best_d:
				best_d = d
				best = p
	return best

## 玩家碰撞体居中，脚底 = 节点 y + 20（与其它敌人脚底对齐约定一致）
func _foot_offset_of(p: Node2D) -> float:
	return 20.0 if p.name == "Player" else 0.0
