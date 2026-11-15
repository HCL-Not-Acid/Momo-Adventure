extends CharacterBody2D
## 第一关 Boss：苔林遗迹守卫（boss_moss_guardian，石魔像形态）
## 图集 assets/sprites/enemies/boss_stone_golem_lava_spritesheet.png，帧数以图为准：
##   帧规格 待机6 / 砸地攻击5 / 受击3 / 死亡7 / 阶段转换5（AtlasTexture 取 region，不切图）。
## 战斗循环（位移收紧版）：
##   IDLE →(玩家进 420px)→ CHASE（唯一常态移动状态，速度 60）→(玩家进停步 96px 停车)
##   → OBSERVE(1.0~1.3s 站定观察，x 锁死) → Pattern 出招 → REST(分级硬直) → OBSERVE → ...
##   除 CHASE 追击与前冲砸地的单次冲刺（前 0.35s 冲 70px，结束立即锁速）外，所有状态 x 坐标锁死；
##   出招不含前踏/后退/滑步。朝向每 0.3s 检查一次，翻转后 0.25s 冷却，出招期间方向锁定。
## Pattern 表（招式/判定/伤害/冷却不变）：
##   P1 单砸地        d≤160   权重 25  CD 3
##   P2 单横扫        d≤160   权重 30  CD 3
##   P3 砸地→横扫     d≤160   权重 25  CD 6（两招间不留硬直直接接；二阶段变砸地→地刺→横扫三连）
##   P4 横扫          160~240 权重 30  CD 6（原后撤步骤因位移锁死移除，只保留横扫）
##   P5 前冲砸地      120~240 权重 30  CD 6（起势前 0.35s 冲刺 70px 后立即锁速，砸下急停）
##   P6 地刺→横扫     d>240   权重 40  CD 5.5（撞见玩家后前 3s 禁用）
##   P7 假动作→横扫   任意    权重 15  CD 5（后拉蓄力不接招 → OBSERVE 后立刻横扫）
##   P8 怒吼→全场地刺 二阶段   权重 20  CD 12（1.2s 全场预警 + 震屏，不可瞬发）
##   冷却全部未好 → 进 CHASE 继续走位，下一轮 OBSERVE 强制 0.3s 后重选。
## 数值：停步距离 96 / chase 60 / 砸地半径 130 / 横扫判定 110×80、前伸 105。
## 时长：砸地身体下沉 0.15s（早于预警圈）→ 预警圈显示 1.4s 挥下前全程保持 → 挥下 0.12s；
##   横扫起手 0.30s（补偿无地面预警）→ 命中 0.40s → 收势至 0.77s；
##   REST 分级：砸地/前冲砸地 1.5~1.9 / 横扫 1.3~1.6 / 组合技 1.6~2.0（二阶段各 -0.2s）。
## 预警圈（只砸地有）：alpha 0.35~0.75 正弦呼吸，周期 0.7s 渐快至 0.45s，禁止高频闪烁。
## 不变项：招式判定、伤害、冷却、二阶段、死亡、受击规则全部保留（HURT 0.22s、
##   0.15s 结算一次、闪白 0.1s、无击退、二阶段 1.5s 无敌+清弹幕+CHASE +15%）。
## 对接（§8.1 李雨润）：血量变化 health_changed / 阶段变化 phase_changed / 已被击败 boss_defeated。

signal health_changed(hp: int, max_hp: int)
signal phase_changed(phase: int)          # 1 = 一阶段, 2 = 二阶段
signal boss_defeated
signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "boss_moss_guardian"
const DROP_TABLE_ID := "drop_boss_moss_guardian_01"
const BLAST_SCENE := preload("res://scenes/combat/boss_slam_blast.tscn")
const SLASH_SCENE := preload("res://scenes/combat/boss_sweep_slash.tscn")
const SPIKES_SCENE := preload("res://scenes/combat/boss_ground_spikes.tscn")

# --- 本体尺寸与地形 ---
# 96×96 碰撞体居中，脚底 = 节点 y + 半高（96/2 = 48）
const BODY_HALF_W := 48.0
const BODY_HEIGHT := 96.0
const FOOT_OFFSET := 48.0
const FLOOR_MASK := 3
# 待机帧内容最高 203px → 0.47 显示成 95px（96×96 画布）；改体型只改 tscn 里的 scale
const SPRITE_SCALE := 0.47

enum State { IDLE, CHASE, THINK, TELEGRAPH, WINDUP, SLAM, RECOVER,
		SWEEP, CAST, FEINT, ROAR, HURT, PHASE, DEATH }

@export var max_hp: int = 150            # 两阶段：≤75 转二阶段
@export var slam_damage: int = 10        # Boss 单次伤害 10
@export var sweep_damage: int = 10       # 横扫伤害
@export var spikes_damage: int = 10      # 地刺伤害（每根）
@export var engage_distance: float = 96.0   # 停步距离 stop_distance：贴到 96px 就停（砸地 130 / 横扫 105 都罩得住玩家身体）
@export var melee_distance: float = 160.0   # P1/P2/P3 近战距离带上限
@export var cast_distance: float = 240.0    # P5/P6 组合技的距离线
@export var slam_radius: float = 130.0      # 砸地爆炸半径（以 Boss 脚底为圆心）
@export var spikes_count: int = 3           # 一阶段地刺数（面前一排）
@export var phase2_spikes_count: int = 5    # 二阶段地刺变 5 根
@export var spikes_spacing: float = 240.0   # 地刺间距
@export var spike_interval: float = 0.3     # 地刺一根一根冒的间隔（留躲避空间）
@export var chase_speed: float = 60.0    # CHASE 追击速度（唯一常态移动，二阶段 ×1.15）
@export var aggro_distance: float = 420.0  # 玩家走进这个距离才算"撞见"Boss，此前一直待机不动
# 出招节奏
@export var telegraph_slam_time: float = 0.15   # 砸地前预兆：身体下沉帧（早于预警圈出现）
@export var telegraph_roar_time: float = 1.2    # P8 怒吼：全场预警 + 震屏时长
@export var windup_duration: float = 1.4   # 砸地起势+高举（预警圈 1.3~1.5 档，挥下前全程保持）
@export var swing_time: float = 0.12     # 砸地挥下（站定，无前踏）
@export var impact_time: float = 0.22    # 迸溅停留
@export var dash_time: float = 0.35      # 前冲砸地：起势前段冲刺时长（唯一允许改 x 的出招位移）
@export var dash_speed: float = 200.0    # 前冲速度（0.35s ≈ 70px，结束立即锁速）
@export var sweep_windup: float = 0.30   # 横扫起手时长（补偿无地面预警，命中 0.40s）
@export var sweep_total: float = 0.77    # 横扫全程
# REST 分级硬直（基准值，实际取基准±幅度随机；二阶段 -0.2s）
@export var rest_sweep: float = 1.45     # 横扫后 1.3~1.6
@export var rest_slam: float = 1.7       # 砸地/前冲砸地后 1.5~1.9
@export var rest_combo: float = 1.8      # 组合技收尾 1.6~2.0
@export var observe_min: float = 1.0     # OBSERVE 观察窗口（站定）
@export var observe_max: float = 1.3
@export var observe_forced: float = 0.3  # 冷却全空时的强制观察（重选）
@export var think_after_hurt: float = 0.2 # 受击硬直结束后回 OBSERVE 的最短间隔
# Pattern 独立冷却
@export var cd_p1: float = 3.0
@export var cd_p2: float = 3.0
@export var cd_p3: float = 6.0
@export var cd_p4: float = 6.0
@export var cd_p5: float = 6.0
@export var cd_p6: float = 5.5
@export var cd_p7: float = 5.0
@export var cd_p8: float = 12.0
@export var combo_lock_time: float = 3.0  # 开局保护：撞见玩家后前 3s 不出 P6 地刺组合
@export var phase2_hp: int = 75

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
# 横扫/施放（boss_stone_golem_attacks2.png）：帧高约 290/340，缩放 0.322/0.29 对齐 95px 体型；
# offset 按每帧主身体底行（脚底）对齐地面（脚底目标 = node.y + 48 + 2px 下压）
const SWEEP_SCALE := 0.322
const OFFSET_SWEEP: Array = [8.8, 12.3, 13.3, 10.3, 7.3, 10.8]
const CAST_SCALE := 0.29
const OFFSET_CAST: Array = [2.9, 12.9, 11.9, 8.9, 1.4]
# 死亡碎裂 7 帧的每帧时长（与 boss_moss_guardian_frames.tres 的 death 动画 speed 对齐）
const DEATH_FRAME_TIME := 0.14

# --- 头顶血条（纯显示层，血量仍由本脚本 hp/max_hp 维护）---
# 只有一张"满血整图"（红填充+两端深色圆角边框合在一起），做法是两层同图叠加：
#   底轨 = 满血图压暗（空槽），两端圆角边框任何血量下都完整；
#   填充 = 同图按 current/max 从左侧裁切 region（centered=false 左对齐），掉血从右往左缩短。
# 挂在 Boss 根节点下：跟随移动；Boss 转向只改 sprite.flip_h、根节点不翻转不缩放，
# 所以血条不会镜像也不会被缩放；纯 Sprite2D 无碰撞，不挡碰撞箱。
const BAR_TEX := preload("res://assets/ui/ui_boss_bar_frame.png")
const BAR_SCALE := 0.12                          # 1207×83 → 约 145×10px
const BAR_POS := Vector2(0, -78)                 # 血条中心：头顶（-48）再抬高约 30px
# 满血图内的像素范围（分析图得出）：内容 x 4..1202，红色填充 x 11..1194
const BAR_FILL_L := 11
const BAR_FILL_R := 1194
const BAR_HEIGHT := 78   # 裁到 78 行：图最底部 y=78 整行是白色像素（白边来源），切掉不画

var _bar_fill: Sprite2D = null                   # 红色填充层（region 裁切）

# --- 出招预警圈（boss_warn_ground.png 扁椭圆，只有砸地有，横扫无地面预警）---
# 预警画在地面上（低于本体绘制）；alpha 0.35~0.75 正弦呼吸，周期 0.7s 渐快至 0.45s（禁止高频闪烁）。
# 以下全部 @export：可在 Godot Inspector 里按实例人工调整（选中 Boss 节点改数值即可）。
@export_group("预警圈")
@export var warn_texture: Texture2D = preload("res://assets/sprites/enemies/boss_warn_ground.png")
@export_range(0.0, 2.0, 0.001) var warn_circle_scale := 0.508  # 横向缩放（同时决定宽度）：0.508 → 宽 260 = 砸地直径 2×半径 130
@export_range(0.05, 2.0, 0.01) var warn_circle_squash := 1.0   # 纵向压扁系数：只作用于高度，<1 更扁平贴地（1.0 = 原始比例）
@export_range(0.0, 64.0, 0.5) var warn_circle_sink := 16.0     # 垂直位置：中心 = 地面线 + 该值，越大越往下压
@export_range(0.0, 1.0, 0.01) var warn_alpha_base := 0.55      # 呼吸中心透明度（0.35~0.75 → 0.55±0.20）
@export_range(0.0, 0.5, 0.01) var warn_alpha_amp := 0.20       # 呼吸幅度（= 振荡半径）
@export_range(0.1, 2.0, 0.05) var warn_breath_from := 0.7      # 呼吸起始周期（秒）
@export_range(0.05, 2.0, 0.05) var warn_breath_to := 0.45      # 命中前的最终周期（秒，应 ≤ warn_breath_from）

var _warn_circle: Sprite2D = null
var _warn_elapsed := 0.0          # 砸地预警已显示时长（控制呼吸渐快）
var _warn_total := 1.4            # 砸地预警可见总时长（= 起势 windup_duration，挥下前全程保持）
var _warn_phase := 0.0
# P8 全场预警标记
var _roar_marks: Array[Sprite2D] = []

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	_play_anim("idle")
	sprite.frame_changed.connect(_on_frame_changed)
	_build_warnings()
	_build_hp_bar()
	health_changed.connect(_on_hp_bar_health_changed)
	for id: String in PAT_WEIGHTS:
		_pat_cd[id] = 0.0
	print("[苔林遗迹守卫 %s] 苏醒（HP %d，两阶段，Pattern 制状态机）" % [name, max_hp])

## --- 头顶血条 ---
## 组装：HPBar 容器（居中、在头顶上方）+ 压暗底轨 + 左对齐的红色填充
func _build_hp_bar() -> void:
	var bar := Node2D.new()
	bar.name = "HPBar"
	bar.z_index = 20                       # 盖在 Boss 与弹幕之上
	bar.position = BAR_POS + Vector2(-BAR_TEX.get_width() * BAR_SCALE * 0.5, 0)
	bar.scale = Vector2(BAR_SCALE, BAR_SCALE)
	add_child(bar)
	var track := Sprite2D.new()
	track.name = "Track"
	track.texture = BAR_TEX
	track.centered = false
	track.region_enabled = true            # 同样裁掉底部白边行，两层保持逐像素对齐
	track.region_rect = Rect2(0, 0, BAR_TEX.get_width(), BAR_HEIGHT)
	track.modulate = Color(0.25, 0.18, 0.18, 0.95)   # 压暗 = 空槽底色
	bar.add_child(track)
	_bar_fill = Sprite2D.new()
	_bar_fill.name = "Fill"
	_bar_fill.texture = BAR_TEX
	_bar_fill.centered = false             # 裁切缩短时左端锚点不动 → 从右往左缩
	_bar_fill.region_enabled = true
	bar.add_child(_bar_fill)
	_update_hp_bar(1.0)

## 血量信号 → 比例（血条不自己存血量，只按 hp/max_hp 显示）
func _on_hp_bar_health_changed(cur_hp: int, cur_max: int) -> void:
	_update_hp_bar(float(cur_hp) / float(maxi(cur_max, 1)))

func _update_hp_bar(frac: float) -> void:
	if _bar_fill == null:
		return
	frac = clampf(frac, 0.0, 1.0)
	# 可见宽度 = 左边框(固定) + 红色填充段 × 比例：填充按比例从右往左缩短，
	# 裁切不压扁、不变形；两端圆角由底轨层保证永远完整
	var span := float(BAR_FILL_R + 1 - BAR_FILL_L)
	var w := roundf(float(BAR_FILL_L) + span * frac)
	_bar_fill.region_rect = Rect2(0, 0, w, BAR_HEIGHT)

## --- 出招预警圈 ---
## 画在地面上：节点插到子节点最前（先于本体 Sprite 绘制 → 在地面之上、Boss 本体之下）。
func _build_warnings() -> void:
	_warn_circle = _make_warning(warn_texture, warn_circle_scale, Vector2.ZERO)

func _make_warning(tex: Texture2D, scl: float, off: Vector2) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.scale = Vector2(scl, scl * warn_circle_squash)   # 宽由横向缩放定，高再乘压扁系数
	s.offset = off
	s.modulate = Color(1, 1, 1, warn_alpha_base)
	s.visible = false
	add_child(s)
	move_child(s, 0)     # 排在 Sprite 之前：盖住地面、不遮 Boss 本体
	return s

func _show_warning_circle() -> void:
	# 椭圆整体铺在地面草皮上，不悬在空中；挥下前全程保持
	_warn_circle.position = Vector2(0, FOOT_OFFSET + warn_circle_sink)
	_warn_elapsed = 0.0
	_warn_phase = 0.0
	_warn_circle.visible = true

func _hide_warnings() -> void:
	_warn_circle.visible = false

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
			sprite.offset.y = float(OFFSET_WALK[fi])
		"sweep":
			var fs: int = clampi(sprite.frame, 0, OFFSET_SWEEP.size() - 1)
			sprite.offset.y = float(OFFSET_SWEEP[fs])
		"cast":
			var fc: int = clampi(sprite.frame, 0, OFFSET_CAST.size() - 1)
			sprite.offset.y = float(OFFSET_CAST[fc])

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

	# 砸地预警：呼吸周期 0.7s → 0.45s 渐快（倒计时感），alpha 0.35~0.75，禁止高频闪烁
	if _warn_circle.visible:
		_warn_elapsed += delta
		var period := lerpf(warn_breath_from, warn_breath_to,
				clampf(_warn_elapsed / _warn_total, 0.0, 1.0))
		_warn_phase += TAU * delta / period
		_warn_circle.modulate.a = warn_alpha_base + warn_alpha_amp * sin(_warn_phase)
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
	# 冷却计时：撞见玩家后开始战斗计时（开局前 3s 禁 P6）；CD 走完归零
	if _aggro:
		_fight_time += delta
	for id: String in _pat_cd:
		_pat_cd[id] = maxf(0.0, _pat_cd[id] - delta)

	# 朝向：每 0.3s 检查一次玩家方向，翻转后 0.25s 冷却；出招期间方向锁定
	_face_cd = maxf(0.0, _face_cd - delta)
	if state in [State.IDLE, State.CHASE, State.THINK]:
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
				if p != null and absf(p.global_position.x - global_position.x) <= aggro_distance:
					_aggro = true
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
					_enter_think(observe_forced if _force_short_think else randf_range(observe_min, observe_max))
					_force_short_think = false
		State.THINK:
			# OBSERVE 观察窗口 1.0~1.3s：站定不动（x 锁死），结束立刻选招 + 出招
			_play_anim("idle")
			if p == null:
				_enter_idle(0.4)
			elif _state_timer >= _think_total:
				if not _pending.is_empty():
					_run_next_step()     # 假动作等中途步骤 → 直接执行下一步
				else:
					_decide_next(p)
		State.TELEGRAPH:
			velocity.x = 0.0     # 预兆帧站定（方向已锁定）
			_run_telegraph()
		State.WINDUP:
			# 起势高举 1.4s 站定（预警圈全程保持）；P5 前冲变体：仅前 0.35s 单次冲刺 70px，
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
			# 起手 0.30s（补偿无地面预警）→ 后拉 → 挥出（判定）→ 弧光 → 收势；全程站定不滑步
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
			# 受击：低头蜷身 0.22s，然后回 THINK（不回待机）
			velocity.x = 0.0
			if _state_timer >= 0.22:
				_enter_think(think_after_hurt)
		State.PHASE:
			# 阶段转换 1.5s 无敌（动画 loop=false 播完停在最后一帧）
			velocity.x = 0.0
			if _state_timer >= 1.5:
				_enter_think(observe_min)
	move_and_slide()

func _chase_speed_now() -> float:
	return chase_speed * (1.15 if phase == 2 else 1.0)

## --- 二阶段 RECOVER 统一减 0.2s（下限 0.15s）---
func _recover_time(base: float) -> float:
	return maxf(0.15, base - (0.2 if phase == 2 else 0.0))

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

## 砸地预兆：身体下沉 0.15s（早于预警圈出现）→ 预警圈 + 起势（朝向沿用当前锁定方向）
func _begin_slam(dash: bool) -> void:
	_dash_mode = dash
	_telegraph_kind = "slam"
	state = State.TELEGRAPH
	_state_timer = 0.0
	_show_hurt_frame(0)      # 身体下沉帧（预兆，早于预警圈）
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

## P8 怒吼：全场预警标记 + 震屏，1.2s 后全场地刺
func _begin_roar() -> void:
	_telegraph_kind = "roar"
	state = State.ROAR
	_state_timer = 0.0
	velocity.x = 0.0
	_play_anim("phase")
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
			# 0.15s 下沉帧结束 → 预警圈出现（1.4s 挥下前全程保持）+ 起势高举
			if _state_timer >= telegraph_slam_time:
				_show_warning_circle()
				_warn_total = windup_duration
				state = State.WINDUP
				_state_timer = 0.0
				_show_attack_frame(0)
				print("[苔林遗迹守卫 %s] 起手：%s砸地（起势 %.2fs，预警圈全程保持）" % [
					name, "前冲" if _dash_mode else "", windup_duration])
		"roar":
			pass     # ROAR 状态自带计时

## 砸地命中瞬间：以 Boss 脚下为中心生成全向爆炸；pattern 还有下一步就直接接（不留硬直）
func _do_slam_impact() -> void:
	_hide_warnings()
	var blast: Area2D = BLAST_SCENE.instantiate()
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
	shape.size = Vector2(44, 92)                            # 单根地刺全开占位（略收窄留缝隙）
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.transform = Transform2D(0.0, Vector2(x, plane - 48))  # 覆盖 plane-94 ~ plane-2，不碰地面体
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
		parent.add_child(spikes)
		spikes.setup(Vector2(order[i], plane), spikes_damage, i % 3)

## P8 全场预警标记：每个落点铺一小圈预警椭圆
func _spawn_roar_marks() -> void:
	var plane_y: float = FOOT_OFFSET + warn_circle_sink
	for i in range(-2, 3):
		if i == 0:
			continue
		if _spike_blocked(global_position.x + 240.0 * i, global_position.y + FOOT_OFFSET):
			continue     # 落点被障碍物占据：标记与地刺一并不出
		var m := Sprite2D.new()
		m.texture = warn_texture
		m.scale = Vector2(0.3, 0.3 * warn_circle_squash)
		m.modulate = Color(1, 1, 1, 0.8)
		m.position = Vector2(240.0 * i, plane_y)
		add_child(m)
		move_child(m, 0)
		_roar_marks.append(m)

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
	_think_total = dur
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
	match id:
		"P1": return cd_p1
		"P2": return cd_p2
		"P3": return cd_p3
		"P4": return cd_p4
		"P5": return cd_p5
		"P6": return cd_p6
		"P7": return cd_p7
		"P8": return cd_p8
	return 0.0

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
	# 不击退；闪白 0.1s（不打断出招）
	sprite.modulate = Color(1.6, 1.6, 1.6)
	var t := get_tree().create_timer(0.1)
	t.timeout.connect(func():
		if state != State.DEATH:
			sprite.modulate = Color.WHITE
	)
	# HURT 只在 IDLE/CHASE/THINK/RECOVER 生效；打断时丢弃未完成的 pattern 步骤
	if state in [State.IDLE, State.CHASE, State.THINK, State.RECOVER]:
		state = State.HURT
		_state_timer = 0.0
		_pending.clear()
		_play_anim("hurt")
	if hp <= 0:
		_die()
		return
	if hp <= phase2_hp and phase == 1:
		_enter_phase2()

## --- 二阶段转换 ---
func _enter_phase2() -> void:
	phase = 2
	state = State.PHASE
	_state_timer = 0.0
	_pending.clear()
	_hide_warnings()         # 转换打断出招，预警一并收掉
	_play_anim("phase")      # 熔岩发光 5 帧，loop=false
	phase_changed.emit(2)
	_clear_bullets()
	print("[苔林遗迹守卫 %s] 血量过半，进入二阶段（无敌 1.5s，清弹幕，硬直-0.2s，速度+15%%）" % name)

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
	sprite.scale = Vector2(scl, scl)
	match anim:
		"walk":
			var fi: int = clampi(sprite.frame, 0, OFFSET_WALK.size() - 1)
			sprite.offset.y = float(OFFSET_WALK[fi])
		"sweep":
			var fs: int = clampi(sprite.frame, 0, OFFSET_SWEEP.size() - 1)
			sprite.offset.y = float(OFFSET_SWEEP[fs])
		"cast":
			var fc: int = clampi(sprite.frame, 0, OFFSET_CAST.size() - 1)
			sprite.offset.y = float(OFFSET_CAST[fc])
		"hurt":
			sprite.offset.y = float(OFFSET_HURT[0])
		"phase":
			sprite.offset.y = OFFSET_PHASE
		_:
			sprite.offset.y = OFFSET_IDLE

func _show_attack_frame(i: int) -> void:
	if sprite.animation != "attack":
		sprite.play("attack")
	sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)   # 本体图集帧：恢复本体缩放（防行走/横扫缩放残留）
	var fi: int = clampi(i, 0, OFFSET_ATTACK.size() - 1)
	sprite.frame = fi
	sprite.offset.y = float(OFFSET_ATTACK[fi])

func _show_hurt_frame(i: int) -> void:
	if sprite.animation != "hurt":
		sprite.play("hurt")
	sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	var fi: int = clampi(i, 0, OFFSET_HURT.size() - 1)
	sprite.frame = fi
	sprite.offset.y = float(OFFSET_HURT[fi])

func _show_death_frame(i: int) -> void:
	if sprite.animation != "death":
		sprite.play("death")
	sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	var fi: int = clampi(i, 0, OFFSET_DEATH.size() - 1)
	sprite.frame = fi
	sprite.offset.y = float(OFFSET_DEATH[fi])

## 横扫/施放（attacks2 图集）逐帧控制：切帧 + 对应缩放与脚底对齐
func _show_atk2_frame(anim: String, i: int) -> void:
	if sprite.animation != anim:
		sprite.play(anim)
	var arr: Array = OFFSET_SWEEP if anim == "sweep" else OFFSET_CAST
	var scl: float = SWEEP_SCALE if anim == "sweep" else CAST_SCALE
	sprite.scale = Vector2(scl, scl)
	var fi: int = clampi(i, 0, arr.size() - 1)
	sprite.frame = fi
	sprite.offset.y = float(arr[fi])

func get_behavior_name() -> String:
	match state:
		State.IDLE:
			return "待机"
		State.CHASE:
			return "追击"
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

## 前方脚下是否还有地面（防追击掉坑）：从脚底往下打短射线，只认静态地形
func _ground_ahead(target_x: float) -> bool:
	var dir: float = 1.0 if target_x > global_position.x else -1.0
	var probe_x: float = global_position.x + dir * (BODY_HALF_W + 16.0)
	var space := get_world_2d().direct_space_state
	var from := Vector2(probe_x, global_position.y + FOOT_OFFSET - 10.0)
	var query := PhysicsRayQueryParameters2D.create(from, from + Vector2(0, 80.0), FLOOR_MASK)
	query.exclude = [get_rid()]
	var hit := space.intersect_ray(query)
	return (not hit.is_empty()) and (hit.get("collider") is StaticBody2D)

## 清弹幕：把场上所有敌方弹道清掉（毒圈等地面持续区不属于弹幕，保留）
func _clear_bullets() -> void:
	for b in get_tree().get_nodes_in_group("enemy_bullets"):
		b.queue_free()

func _nearest_player() -> Node2D:
	var players := get_tree().get_nodes_in_group("players")
	if players.is_empty():
		# 兜底：正式 player 早期可能没进组
		var found := get_tree().current_scene.find_child("Player", true, false)
		return found as Node2D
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
