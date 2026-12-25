extends CharacterBody2D
## 第二关 Boss：幽林古树灵（boss_forest_ancient）—— P1~P6 循环。
## 帧表 scenes/enemies/boss_forest_ancient_frames.tres（AtlasTexture region，像素留在原图集）。
## 规格：enemy-rules.md §4.2 + boss-forest-ancient-art.md §三
##   96×96，血 240（≤120 转二阶段，播 transform 4 帧 + 无敌 1.5s）；
##   追击 85（二阶段 ×1.2），贴近 100px 停手出招；出招态完全霸体，非出招态连续受击满 3 次才短硬直 0.14s
##   （不清招式队列）；贴身连续受击 3 次触发反击巨拳震地（CD 4s），防止被连点锁死。
## 一阶段三招（调试伤害）：
##   P1 巨拳震地 root_slam   前摇 0.85s / 半径 150 / 砸后停 0.18s / 12
##   P2 枝横扫   branch_sweep 蓄力 0.20s / 总时长 0.62s / 身前一片 / 10
##   P3 风息吐息 spore_breath 前摇 0.55s / 吐息 0.5s / 后摇 0.3s / CD 0.6s / 10 每 0.25s + 击退
##   蓝菇枝条无美术 → 剑光代替（forest_branch_slash.tscn）；
##   风息吐息 → wind/air-burst 17 帧动画、单向朝玩家喷出、伤害+击退（forest_wind_breath.tscn）。
## 二阶段新增两招：
##   P4 召唤林精 summon_sprite 前摇 0.6s / CD 3.0s / 场上最多 1 只，行为复用 forest_spore
##   P5 落叶旋风 leaf_gale     前摇 0.6s / 半径 130 / 推开 60px / CD 2.4s / 纯位移无伤害
##   P6 强化吐息（扇形夹角加大、持续 0.7s）
## 招式选择：距离带 + 独立冷却 + 权重随机 + 禁连续重复；近身连招后 1.0s 内锁吐息；
##   落叶旋风纯位移推开玩家，不追加伤害招式；召唤后转中距离游走优先吐息；
##   二阶段节奏 ×0.75（观察/硬直/冷却缩短）、移速 ×1.2。
## 对接（§8.1）：health_changed / boss_defeated；掉落 drop_requested / died。

signal health_changed(hp: int, max_hp: int)
signal phase_changed(phase: int)          # 1 = 一阶段, 2 = 二阶段
signal boss_defeated
signal drop_requested(drop_table_id: String, pos: Vector2, enemy_id: String, is_boss: bool)
signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "boss_forest_ancient"
const DROP_TABLE_ID := "drop_boss_forest_ancient_01"
const SLAM_SCENE := preload("res://scenes/combat/forest_slam_blast.tscn")
const SWEEP_SCENE := preload("res://scenes/combat/forest_branch_slash.tscn")
const BREATH_SCENE := preload("res://scenes/combat/forest_wind_breath.tscn")
const GALE_SCENE := preload("res://scenes/combat/forest_leaf_gale.tscn")
const SPRITE_SCENE := preload("res://scenes/enemies/boss_forest_sprite.tscn")

# --- 本体尺寸与地形（与 boss_moss_guardian 同范式）---
const BODY_HALF_W := 48.0
# 高度为原 96px 的 1.5 倍 = 144px：碰撞体向上延伸（脚底仍在节点 y+48，与视觉 1.5 倍一致）
const BODY_HEIGHT := 144.0
const FOOT_OFFSET := 48.0
const FLOOR_MASK := 3
# 仅视觉整体放大到 1.5 倍，碰撞体高度同步 1.5 倍（96→144，向上延伸，脚底不变）。
# 逐帧锚点按 anchor' = anchor + (48/base_scl)*(1/BOSS_SCALE - 1) 补偿，保证脚底仍落在节点 y+48。
const BOSS_SCALE := 1.5

# --- 台阶上下（Boss 宽 96px，不适合 EnemySlope 的斜坡整体旋转：48px 台阶会被量成 ~26° 坡角，
# 旋转后一脚悬空一脚入地并卡在台阶前。改为保持竖直：矮台阶起跳跃上，台沿/陡边主动小跳落下）---
const STEP_MAX_UP := 60.0         # 可跃上的台阶/高台落差上限（战场台阶 y208→y160 为 48px）
const STEP_UP_MIN := 6.0          # 前方地面高出此值才视为台阶
const STEP_PROBE_AHEAD := 28.0    # 台阶探测点在身体前缘(48)之外再多探的距离
const HOP_JUMP_SPEED := 420.0     # 跃上台阶竖直初速（重力 900 → 峰值约 98px）
const HOP_MOVE_SPEED := 130.0     # 跃上台阶水平速度（约 2.2×chase_speed）
const HOP_MAX_TIME := 1.2         # 跃起最长计时（兜底）
const DROP_PROBE_AHEAD := 8.0     # 主动跳下：身体正前方探一个身位（45° 坡此处仅低 8px，台阶/台沿会骤降）
const DROP_DROP_MIN := 14.0       # 8px 前地面骤降超过此值才小跳落下（避免在 45° 坡上连跳）
const DROP_HOP_SPEED := 140.0     # 跳下台沿的小跳竖直初速（峰值约 11px）
const DROP_PROBE_DOWN := 140.0    # 向下探测可走下去的下层地面

# --- 逐帧缩放与脚底偏移（由 regions.json 自动生成，勿手改）---
# 引擎绘制：脚底节点局部 y = offset.y + f_i；offset.y = anchor + offset_base_i
# 让脚底落在节点 y+48（96 画布底部中线）。
const SCALE_IDLE := 0.30
const OFFSET_IDLE: Array = [0.0, 5.5, 7.5, 7.5, 4.0, 0.5]
const SCALE_WALK := 0.30
const OFFSET_WALK: Array = [6.5, 17.5, 5.0, 0.0, 14.5, 5.0]
const SCALE_ROOT_SLAM := 0.30
const OFFSET_ROOT_SLAM: Array = [9.5, 1.5, 0.0, 24.5, 23.0, 9.5]
const SCALE_BRANCH_SWEEP := 0.30
const OFFSET_BRANCH_SWEEP: Array = [7.0, 5.0, 5.5, 6.0, 0.0, 4.0]
const SCALE_SPORE_BREATH := 0.30
const OFFSET_SPORE_BREATH: Array = [9.0, 3.0, 0.0, 21.5, 14.0, 9.5]
const SCALE_SUMMON_SPRITE := 0.30
const OFFSET_SUMMON_SPRITE: Array = [2.5, 1.0, 2.0, 0.0, 2.0, 2.0]
const SCALE_LEAF_GALE := 0.30
const OFFSET_LEAF_GALE: Array = [3.0, 2.0, 0.0, 3.5, 4.5, 2.0]
const SCALE_HURT := 0.12
const OFFSET_HURT: Array = [0.0, 19.5]
const SCALE_TRANSFORM := 0.27
const OFFSET_TRANSFORM: Array = [60.5, 24.5, 14.5, 0.0]
const SCALE_DEATH := 0.30
const OFFSET_DEATH: Array = [0.0, 12.5, 5.0, 31.0, 36.5, 88.0]
# 各动作脚底锚点（本地像素，未缩放）：48/scale - C
const ANCHOR := {
	"idle": 5.5, "walk": -7.0, "root_slam": -7.0, "branch_sweep": -2.0,
	"spore_breath": -10.5, "summon_sprite": 6.5, "leaf_gale": 0.5,
	"hurt": 15.0, "transform": -37.72, "death": -17.5,
}
const SCALES := {
	"idle": SCALE_IDLE, "walk": SCALE_WALK, "root_slam": SCALE_ROOT_SLAM,
	"branch_sweep": SCALE_BRANCH_SWEEP, "spore_breath": SCALE_SPORE_BREATH,
	"summon_sprite": SCALE_SUMMON_SPRITE, "leaf_gale": SCALE_LEAF_GALE,
	"hurt": SCALE_HURT, "transform": SCALE_TRANSFORM, "death": SCALE_DEATH,
}
const OFFSETS := {
	"idle": OFFSET_IDLE, "walk": OFFSET_WALK, "root_slam": OFFSET_ROOT_SLAM,
	"branch_sweep": OFFSET_BRANCH_SWEEP, "spore_breath": OFFSET_SPORE_BREATH,
	"summon_sprite": OFFSET_SUMMON_SPRITE, "leaf_gale": OFFSET_LEAF_GALE,
	"hurt": OFFSET_HURT, "transform": OFFSET_TRANSFORM, "death": OFFSET_DEATH,
}
# 招式 id（_cur_pattern/_pending 用短名）→ 帧表动画名（长名），避免 play 不存在的动画
const PATTERN_ANIM := {
	"slam": "root_slam", "sweep": "branch_sweep", "breath": "spore_breath",
	"summon": "summon_sprite", "gale": "leaf_gale",
}

@export var max_hp: int = 240
@export var phase2_hp: int = 120
@export var chase_speed: float = 85.0
@export var aggro_distance: float = 420.0
@export var engage_distance: float = 100.0    # 离玩家约 100px 就停手出招（留出小段距离，不贴脸；原 48）
@export var melee_distance: float = 160.0     # 近战带上限

# 招式数值
@export var slam_damage: int = 12
@export var slam_radius: float = 150.0   # 攻击范围扩大（原 120）；视觉弹坑由 radius 推导同比放大
@export var sweep_damage: int = 10
@export var breath_damage: int = 10
@export var breath_reach: float = 240.0   # 攻击范围扩大（原 190）；视觉风带由 reach 推导同比放大
@export var breath_half_angle: float = 0.42   # 一阶段半角
@export var gale_radius: float = 130.0        # 落叶旋风半径
@export var gale_push: float = 60.0           # 纯位移推开距离
@export var gale_windup: float = 0.60
@export var summon_windup: float = 0.60       # 召唤前摇（原 0.8）

# 节奏（参照第一关苔林遗迹守卫：观察窗 0.28~0.44s、近身冷却 0.6s、二阶段节奏 ×0.75）
@export var slam_windup: float = 0.85         # 双拳蓄力上抬
@export var slam_hold: float = 0.18           # 砸后停
@export var sweep_windup: float = 0.20        # 侧身拧腰蓄力
@export var sweep_total: float = 0.62
@export var breath_windup: float = 0.55       # 吐息前摇
@export var breath_duration: float = 0.50
@export var breath_recover: float = 0.30      # 吐息后摇
@export var rest_slam: float = 0.55           # 砸地后摇（与第一关 rest_slam 一致）
@export var rest_sweep: float = 0.45          # 横扫后摇（与第一关 rest_sweep 一致）
@export var rest_summon: float = 0.45
@export var rest_gale: float = 0.40
@export var hurt_time: float = 0.14           # 单次受击硬直（短，不清招式队列）
@export var observe_min: float = 0.28
@export var observe_max: float = 0.44
@export var observe_forced: float = 0.18      # 冷却全空 / 强制重选时的观察窗
@export var think_after_hurt: float = 0.12    # 硬直结束后回观察窗的最短间隔
# 韧性：连续受击满 poise_hits 次才进一次短硬直（出招态完全霸体），防止玩家连点锁死 Boss
@export var poise_hits: int = 3
@export var poise_reset_time: float = 0.8     # 距上次受击超过该时长则韧性清零
# 贴身反击：贴身连续受击满 counter_hit_threshold 次，在可行动空档立刻反击砸地
@export var counter_hit_threshold: int = 3
@export var counter_range: float = 145.0
@export var counter_cooldown: float = 4.0
@export var counter_hit_window: float = 1.2
@export var cd_melee: float = 0.6             # 近身招间隔
@export var cd_breath: float = 0.6            # 吐息冷却
@export var cd_summon: float = 3.0            # 召唤林精冷却
@export var cd_gale: float = 2.4              # 落叶旋风冷却
@export var melee_lock_breath: float = 1.0    # 近身连招后锁远程吐息

# 二阶段
@export var phase2_speedup: float = 0.85      # 前摇整体缩短约 15%
@export var phase2_tempo_mult: float = 0.75   # 二阶段节奏倍率（观察/后摇/冷却缩短 25%，与第一关一致）
@export var phase2_speed_mult: float = 1.2    # 二阶段追击速度倍率（与第一关一致）
@export var phase2_breath_angle: float = 0.68 # 吐息扇形夹角拉大
@export var phase2_breath_duration: float = 0.70

enum State { IDLE, CHASE, THINK, TELEGRAPH, SLAM, SWEEP, BREATH, SUMMON, GALE, RECOVER, PHASE, HURT, DEATH }

var hp: int = max_hp
var state: State = State.IDLE
var phase: int = 1
var _state_t := 0.0
var _idle_wait := 0.0
var _think_total := 0.4
var _aggro := false
var _facing := 1
var _face_check_t := 0.0
var _face_cd := 0.0
var _last_settle_t := -10.0
var _recover_total := 0.6
var _recover_kind := "slam"
var _pending: Array[String] = []
var _cur_pattern := "-"
var _cd := {"slam": 0.0, "sweep": 0.0, "breath": 0.0,
		"summon": 0.0, "gale": 0.0}
var _recent: Array[String] = []
var _force_short_think := false
var _breath_spawned := false
var _slam_spawned := false
var _sweep_spawned := false
var _gale_spawned := false
var _summon_spawned := false
var _melee_lock_left := 0.0
var _invuln_left := 0.0                     # 二阶段转换无敌
var _summoned: Node2D = null                # 场上唯一的林精
var _roam_after_summon := 0.0               # 召唤后中距离游走、优先吐息的计时
var _hurt_interrupt := false               # 受击是否打断了出招（决定是否回观察窗）
var _poise_count := 0                      # 韧性计数：连续受击满 poise_hits 次才进短硬直
var _last_hit_at := -10.0                  # 上次受击时刻（超 poise_reset_time 无受击则韧性清零）
var _counter_hits := 0                     # 贴身连续受击计数
var _counter_cd := 0.0
var _counter_window_left := 0.0
var _hop_left := 0.0                       # 台阶跃起剩余计时（>0 表示正在空中跃台阶）
var _hop_air := false                      # 跃起后是否已离地（用于落地即结束跃起）
var _hop_dir := 0.0
var _walk_dir := 0.0                       # 本帧行走方向（0=非行走）；用于 move_and_slide 后检测被墙挡停
var _death_step := 0
var _death_t := 0.0
const DEATH_FRAME_TIME := 0.14

var _hp_bar = null
const BOSS_BAR_SCRIPT := preload("res://scenes/enemies/boss_hp_bar.gd")

@onready var sprite: AnimatedSprite2D = $Sprite

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	# 45° 台阶斜坡按地面处理（不按墙），配合竖直碰撞体上下坡
	floor_max_angle = EnemySlope.FLOOR_MAX_ANGLE
	_play_anim("idle")
	sprite.frame_changed.connect(_on_frame_changed)
	# 屏幕顶部血条（固定在画面上方居中、名字在血条左侧；二阶段缩半变橙并弹出阶段弹窗，见 scenes/enemies/boss_hp_bar.gd）
	_hp_bar = BOSS_BAR_SCRIPT.new()
	_hp_bar.boss_name_text = "幽林古树灵"
	add_child(_hp_bar)
	_hp_bar.update_hp(hp, max_hp)
	health_changed.connect(_hp_bar.update_hp)
	for k in _cd:
		_cd[k] = 0.0
	print("[幽林古树灵 %s] 苏醒（HP %d，P1~P6 循环）" % [name, max_hp])

func _physics_process(delta: float) -> void:
	if state == State.DEATH:
		_tick_death(delta)
		return
	# 重力贴地
	if not is_on_floor():
		velocity.y += 900.0 * delta
	else:
		velocity.y = 0.0
	# 台阶跃起计时：离地后再次落地即结束本次跃起
	if _hop_left > 0.0:
		_hop_left = maxf(0.0, _hop_left - delta)
		if not is_on_floor():
			_hop_air = true
		elif _hop_air:
			_hop_left = 0.0
			_hop_air = false

	_state_t += delta
	for k in _cd:
		_cd[k] = maxf(0.0, _cd[k] - delta)
	_melee_lock_left = maxf(0.0, _melee_lock_left - delta)
	_invuln_left = maxf(0.0, _invuln_left - delta)
	_roam_after_summon = maxf(0.0, _roam_after_summon - delta)
	# 林精被玩家打死时清空引用，允许下一次召唤
	if _summoned != null and not is_instance_valid(_summoned):
		_summoned = null

	# 贴身反击：贴身连续受击满 counter_hit_threshold 次，在可行动空档立刻反击（参照第一关）
	var p := _nearest_player()
	_counter_cd = maxf(0.0, _counter_cd - delta)
	_counter_window_left = maxf(0.0, _counter_window_left - delta)
	if _counter_window_left <= 0.0:
		_counter_hits = 0
	if _counter_hits >= counter_hit_threshold and _counter_cd <= 0.0 and p != null \
			and _hop_left <= 0.0 and state in [State.CHASE, State.THINK, State.HURT]:
		if absf(p.global_position.x - global_position.x) <= counter_range and _same_platform(p):
			_counter_hits = 0
			_counter_cd = counter_cooldown
			_pending.clear()
			_face_cd = 0.0
			_update_facing(p)
			_begin_counter_slam()
			print("[幽林古树灵 %s] 贴身反击：巨拳震地" % name)
		else:
			_counter_hits = 0

	# 朝向：每 0.3s 查一次，翻转后 0.25s 冷却，出招期间方向锁定
	_face_cd = maxf(0.0, _face_cd - delta)
	if state in [State.IDLE, State.CHASE, State.THINK]:
		_face_check_t += delta
		if _face_check_t >= 0.3:
			_face_check_t = 0.0
			_update_facing(p)

	velocity.x = 0.0
	_walk_dir = 0.0
	match state:
		State.IDLE:
			_play_anim("idle")
			if not _aggro:
				if p != null and _same_platform(p) and absf(p.global_position.x - global_position.x) <= aggro_distance:
					_aggro = true
					SfxManager.play("boss_roar", global_position)
					print("[幽林古树灵 %s] 撞见玩家" % name)
					_enter_chase()
				return
			if p == null:
				return
			_idle_wait -= delta
			if _idle_wait <= 0.0:
				_enter_think(randf_range(observe_min, observe_max))
		State.CHASE:
			if p == null or not _same_platform(p):
				_enter_idle(0.4)
			else:
				var gap := p.global_position.x - global_position.x
				if absf(gap) <= engage_distance and _hop_left <= 0.0 and not _balanced_on_edge():
					_enter_think(_observe_time(_force_short_think))
					_force_short_think = false
				else:
					var dir := signf(gap)
					if _hop_left > 0.0:
						# 空中保持水平速度，直到落到台阶顶面
						_play_anim("walk")
						velocity.x = _hop_dir * HOP_MOVE_SPEED
					else:
						# 前方地面落差：正=台阶/高台需跃上，负=下层地面可直接走下去，NAN=高墙/深坑
						var dy := _probe_ahead(dir, BODY_HALF_W + STEP_PROBE_AHEAD)
						if is_nan(dy):
							_enter_idle(0.6)
						elif dy > STEP_UP_MIN:
							if dy <= STEP_MAX_UP:
								_play_anim("walk")
								_start_hop(dir)
								velocity.x = dir * HOP_MOVE_SPEED
							else:
								_enter_idle(0.6)
						elif _blocked_ahead(dir):
							# 前方被障碍挡住（头顶横梁/矮檐/高墙等，翻不过去）：停下待机，不顶着障碍原地踏步
							_enter_idle(0.6)
						else:
							# 身体正前方地面骤降（台沿/台阶边）：主动小跳落下，不从边缘半悬着蹭下去
							var drop := _probe_ahead(dir, DROP_PROBE_AHEAD)
							if not is_nan(drop) and drop < -DROP_DROP_MIN:
								_play_anim("walk")
								_start_hop(dir, DROP_HOP_SPEED)
								velocity.x = dir * HOP_MOVE_SPEED
							else:
								_play_anim("walk")
								velocity.x = dir * chase_speed * _speed_mult()
								_walk_dir = dir
		State.THINK:
			_play_anim("idle")
			if p == null:
				_enter_idle(0.4)
			elif not _same_platform(p):
				_enter_idle(0.4)
			elif _state_t >= _think_total:
				if not _pending.is_empty():
					_run_next_step()
				else:
					_decide_next(p)
		State.TELEGRAPH:
			_telegraph_tick()
		State.SLAM:
			_slam_tick()
		State.SWEEP:
			_sweep_tick()
		State.BREATH:
			_breath_tick()
		State.SUMMON:
			_summon_tick()
		State.GALE:
			_gale_tick()
		State.PHASE:
			_phase_tick()
		State.RECOVER:
			_recover_tick()
		State.HURT:
			if _state_t >= hurt_time:
				_enter_think(think_after_hurt)
	# 受击不打断招式；非出招态连续受击满 poise_hits 次才进短硬直（见 take_damage）

	move_and_slide()
	# 兜底：本帧以行走速度朝 _walk_dir 移动却被同向墙面挡停 → 直接转待机，避免顶着障碍原地踏步
	if _walk_dir != 0.0 and is_on_wall() and signf(get_wall_normal().x) == -_walk_dir:
		_enter_idle(0.6)
	_walk_dir = 0.0
	# 不套用 EnemySlope 的斜坡整体旋转：Boss 宽 96px，旋转会让脚底与台阶顶面错位而悬空；
	# 保持竖直贴地，上下台阶交给上面的跃上 / 走下逻辑。
	rotation = 0.0

## --- 出招时序 ---
func _telegraph_tick() -> void:
	var w := _windup_now()
	match _cur_pattern:
		"slam":
			# 帧0→1 蓄力上抬（帧2 是下砸判定帧）
			_show_frame("root_slam", 0 if _state_t < w * 0.55 else 1)
			if _state_t >= w:
				state = State.SLAM
				_state_t = 0.0
				_slam_spawned = false
		"sweep":
			_show_frame("branch_sweep", 0)
			if _state_t >= w:
				state = State.SWEEP
				_state_t = 0.0
				_sweep_spawned = false
		"breath":
			# 帧0-1 蓝光汇聚 → 帧2 张口起束
			var fi := 0 if _state_t < w * 0.45 else (1 if _state_t < w * 0.8 else 2)
			_show_frame("spore_breath", fi)
			if _state_t >= w:
				state = State.BREATH
				_state_t = 0.0
				_breath_spawned = false
		"summon":
			# 帧0-2 振躯抖叶、蓝光汇聚双拳
			var fi := 0 if _state_t < w * 0.35 else (1 if _state_t < w * 0.7 else 2)
			_show_frame("summon_sprite", fi)
			if _state_t >= w:
				state = State.SUMMON
				_state_t = 0.0
				_summon_spawned = false
		"gale":
			# 帧0-1 下蹲沉腰蓄力
			_show_frame("leaf_gale", 0 if _state_t < w * 0.5 else 1)
			if _state_t >= w:
				state = State.GALE
				_state_t = 0.0
				_gale_spawned = false

func _slam_tick() -> void:
	# 帧2 下砸命中（生成震圈），帧3-4 落叶扩散，帧5 收拳后摇
	var fi := 2
	if _state_t < 0.05:
		fi = 2
	elif _state_t < slam_hold:
		fi = 3
	elif _state_t < slam_hold + 0.18:
		fi = 4
	else:
		fi = 5
	_show_frame("root_slam", fi)
	if not _slam_spawned and _state_t >= 0.04:
		_spawn_slam()
	if _state_t >= slam_hold + 0.34:
		_enter_recover("slam")

func _spawn_slam() -> void:
	_slam_spawned = true
	var blast := SLAM_SCENE.instantiate()
	blast.set("damage_source", self)
	blast.call("setup", global_position + Vector2(0, FOOT_OFFSET), slam_damage, slam_radius, slam_hold)
	_add_world(blast)
	print("[幽林古树灵 %s] 巨拳震地！半径 %.0f，伤害 %d" % [name, slam_radius, slam_damage])

func _sweep_tick() -> void:
	# 帧2-3 横枝挥出（判定起），帧4-5 扫过回落
	var fi := 2
	if _state_t < sweep_total * 0.28:
		fi = 2
	elif _state_t < sweep_total * 0.55:
		fi = 3
	elif _state_t < sweep_total * 0.82:
		fi = 4
	else:
		fi = 5
	_show_frame("branch_sweep", fi)
	if not _sweep_spawned and _state_t >= sweep_total * 0.16:
		_sweep_spawn()
	if _state_t >= sweep_total:
		_enter_recover("sweep")

func _sweep_spawn() -> void:
	_sweep_spawned = true
	var slash := SWEEP_SCENE.instantiate()
	slash.set("damage_source", self)
	slash.call("setup", global_position + Vector2(0, -8.0), sweep_damage, _facing > 0, 0.22)
	_add_world(slash)
	print("[幽林古树灵 %s] 枝横扫（剑光代枝条），伤害 %d" % [name, sweep_damage])

func _breath_tick() -> void:
	# 帧3-4 扇形孢子雾持续喷出，帧5 收束；二阶段夹角加大、持续 0.7s
	var dur := phase2_breath_duration if phase == 2 else breath_duration
	var fi := 3 if _state_t < dur * 0.7 else 4
	_show_frame("spore_breath", fi)
	if not _breath_spawned:
		_breath_spawned = true
		var cloud := BREATH_SCENE.instantiate()
		cloud.set("damage_source", self)
		var ang := phase2_breath_angle if phase == 2 else breath_half_angle
		cloud.call("setup", global_position + Vector2(0, -26.0), breath_damage,
				_facing > 0, dur, breath_reach, ang)
		_add_world(cloud)
		print("[幽林古树灵 %s] 风息吐息！单向朝玩家喷出，射程 %.0f，持续 %.2fs（伤害+击退）" % [
			name, breath_reach, dur])
	if _state_t >= dur:
		_show_frame("spore_breath", 5)
		_enter_recover("breath")

func _summon_tick() -> void:
	# 帧3 叶片散开召出林精，帧4-5 落定后摇
	var fi := 3 if _state_t < 0.18 else (4 if _state_t < 0.36 else 5)
	_show_frame("summon_sprite", fi)
	if not _summon_spawned:
		_summon_spawned = true
		_spawn_sprite()
	if _state_t >= 0.5:
		_enter_recover("summon")

func _spawn_sprite() -> void:
	# 场上最多 1 只：已有活着的林精则先清掉旧的
	if _summoned != null and is_instance_valid(_summoned):
		_summoned.queue_free()
		_summoned = null
	var spr := SPRITE_SCENE.instantiate()
	_add_world(spr)
	# 从 Boss 身旁出现（朝向侧前方 60px），落地站稳
	var dir := _facing if _facing != 0 else 1
	spr.global_position = global_position + Vector2(dir * 60.0, -4.0)
	if spr.has_signal("died"):
		spr.connect("died", _on_sprite_died)
	_summoned = spr
	_roam_after_summon = 3.0
	_cd["summon"] = cd_summon * _tempo_mult()
	print("[幽林古树灵 %s] 召唤林精（身前 60px 出现，最多 1 只）" % name)

func _on_sprite_died(_id: String, _is_boss: bool) -> void:
	_summoned = null

func _gale_tick() -> void:
	# 帧2-3 落叶旋风扩散（判定帧），帧4-5 回落收势
	var fi := 2 if _state_t < 0.16 else (3 if _state_t < 0.32 else (4 if _state_t < 0.46 else 5))
	_show_frame("leaf_gale", fi)
	if not _gale_spawned:
		_gale_spawned = true
		_spawn_gale()
	if _state_t >= 0.55:
		# 只推开不扣血：收势后直接回观察窗，不追加任何伤害招式
		_pending.clear()
		_enter_recover("gale")

func _spawn_gale() -> void:
	var gale := GALE_SCENE.instantiate()
	_add_world(gale)
	gale.call("setup", global_position + Vector2(0, FOOT_OFFSET), gale_radius, gale_push, 0.45)
	_cd["gale"] = cd_gale * _tempo_mult()
	print("[幽林古树灵 %s] 落叶旋风！半径 %.0f，推开 %.0fpx（无伤害）" % [
		name, gale_radius, gale_push])

func _phase_tick() -> void:
	# 转换 4 帧播完（约 0.67s）后回观察窗，无敌已在 _enter_phase2 里设
	var fi := clampi(int(_state_t / 0.17), 0, 3)
	_show_frame("transform", fi)
	if _state_t >= 0.7:
		_enter_think(0.3)

func _recover_tick() -> void:
	match _recover_kind:
		"slam":
			_show_frame("root_slam", 5)
		"sweep":
			_show_frame("branch_sweep", 5)
		"breath":
			_show_frame("spore_breath", 5)
		"summon":
			_show_frame("summon_sprite", 5)
		"gale":
			_show_frame("leaf_gale", 5)
	if _state_t >= _recover_total:
		_enter_think(_observe_time(_force_short_think))
		_force_short_think = false

## 观察窗时长：强制重选时用较短的 observe_forced（二阶段再由 _enter_think 套节奏倍率）
func _observe_time(forced: bool = false) -> float:
	return observe_forced if forced else randf_range(observe_min, observe_max)

## 二阶段节奏倍率（观察/后摇/冷却缩短，与第一关 _tempo_mult 同义）
func _tempo_mult() -> float:
	return phase2_tempo_mult if phase == 2 else 1.0

## 二阶段移速倍率（与第一关 _speed_mult 同义）
func _speed_mult() -> float:
	return phase2_speed_mult if phase == 2 else 1.0

func _windup_now() -> float:
	var w := slam_windup
	match _cur_pattern:
		"sweep":
			w = sweep_windup
		"breath":
			w = breath_windup
		"summon":
			w = summon_windup
		"gale":
			w = gale_windup
	if phase == 2:
		w *= phase2_speedup
	return w

## --- Pattern 选择 ---
func _decide_next(p: Node2D) -> void:
	if p == null:
		_enter_idle(0.4)
		return
	var d := absf(p.global_position.x - global_position.x)
	var cands: Array[String] = []
	var weights := {}
	# 一阶段近战三招
	if d <= melee_distance:
		if _cd["slam"] <= 0.0:
			cands.append("slam"); weights["slam"] = 30
		if _cd["sweep"] <= 0.0:
			cands.append("sweep"); weights["sweep"] = 35
	# 近身连招后 3s 内锁远程吐息；召唤后 3s 内优先吐息；玩家跑远仍允许吐息牵制
	if _cd["breath"] <= 0.0 and (_melee_lock_left <= 0.0 or d > melee_distance):
		cands.append("breath")
		weights["breath"] = 40 if _roam_after_summon > 0.0 else (25 if d > melee_distance else 12)
	# 二阶段新增：召唤林精（场上最多 1 只）、落叶旋风（贴身）
	if phase == 2:
		if _cd["summon"] <= 0.0 and _summoned == null:
			cands.append("summon"); weights["summon"] = 20
		if _cd["gale"] <= 0.0 and d <= gale_radius:
			cands.append("gale"); weights["gale"] = 28
	# 禁连续重复
	if not _recent.is_empty() and cands.has(_recent[_recent.size() - 1]):
		cands.erase(_recent[_recent.size() - 1])
	if cands.is_empty():
		_force_short_think = true
		_enter_chase()
		return
	var total := 0.0
	for id in cands:
		total += float(weights[id])
	var roll := randf() * total
	var pick := cands[0]
	for id in cands:
		roll -= float(weights[id])
		if roll <= 0.0:
			pick = id
			break
	_recent.append(pick)
	if _recent.size() > 2:
		_recent.pop_front()
	# 冷却在 spawn 时还会再写一次（summon/gale），这里给近战/吐息兜底
	if pick in ["slam", "sweep"] and _cd[pick] <= 0.0:
		_cd[pick] = cd_melee * _tempo_mult()
	elif pick == "breath" and _cd[pick] <= 0.0:
		_cd[pick] = cd_breath * _tempo_mult()
	_cur_pattern = pick
	_pending.clear()
	_pending.append(pick)
	if pick in ["slam", "sweep"]:
		_melee_lock_left = melee_lock_breath * _tempo_mult()
	_run_next_step()

## 贴身反击：清空队列后直接起手巨拳震地（与第一关反击砸地同范式）
func _begin_counter_slam() -> void:
	_hop_left = 0.0
	_hop_air = false
	_hop_dir = 0.0
	_walk_dir = 0.0
	_cur_pattern = "slam"
	_pending.clear()
	_pending.append("slam")
	if _cd["slam"] <= 0.0:
		_cd["slam"] = cd_melee * _tempo_mult()
	_melee_lock_left = melee_lock_breath * _tempo_mult()
	if _recent.is_empty() or _recent[_recent.size() - 1] != "slam":
		_recent.append("slam")
		if _recent.size() > 2:
			_recent.pop_front()
	_run_next_step()

func _run_next_step() -> void:
	if _pending.is_empty():
		_enter_think(randf_range(observe_min, observe_max))
		return
	_cur_pattern = _pending.pop_front()
	state = State.TELEGRAPH
	_state_t = 0.0
	_face_cd = 1.0       # 出招期间锁朝向
	_show_frame(PATTERN_ANIM.get(_cur_pattern, _cur_pattern), 0)

## --- 状态迁移 ---
func _enter_chase() -> void:
	state = State.CHASE
	_state_t = 0.0
	_pending.clear()

func _enter_idle(wait: float) -> void:
	state = State.IDLE
	_state_t = 0.0
	_idle_wait = wait
	_pending.clear()

func _enter_think(dur: float) -> void:
	state = State.THINK
	_state_t = 0.0
	_think_total = dur * _tempo_mult()
	# 不清 pending：已排队的招式要在观察窗结束后接上
	_play_anim("idle")

func _enter_recover(kind: String) -> void:
	state = State.RECOVER
	_state_t = 0.0
	_recover_kind = kind
	_recover_total = {
		"slam": rest_slam,
		"sweep": rest_sweep,
		"breath": breath_recover,
		"summon": rest_summon,
		"gale": rest_gale,
	}[kind] * _tempo_mult()

## --- 受击 ---
func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if state == State.DEATH:
		return
	if _invuln_left > 0.0:      # 二阶段转换无敌 1.5s
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_settle_t < 0.15:      # 0.15s 结算一次
		return
	_last_settle_t = now
	hp = maxi(0, hp - amount)
	health_changed.emit(hp, max_hp)
	SfxManager.play("boss_hurt", global_position)
	# 闪白 0.1s（不打断出招）
	sprite.modulate = Color(1.6, 1.6, 1.6)
	var t := get_tree().create_timer(0.1)
	t.timeout.connect(func():
		if state != State.DEATH:
			sprite.modulate = Color.WHITE)
	# 韧性/霸体：出招态（TELEGRAPH/SLAM/SWEEP/BREATH/SUMMON/GALE/PHASE）完全霸体，
	# 其余状态连续受击满 poise_hits 次才进一次短硬直，且不清招式队列——
	# 玩家无法靠连点把 Boss 锁死在 HURT/THINK 里，Boss 能稳定打完出招循环。
	if now - _last_hit_at > poise_reset_time:
		_poise_count = 0
	_last_hit_at = now
	var in_attack := state in [State.TELEGRAPH, State.SLAM, State.SWEEP,
			State.BREATH, State.SUMMON, State.GALE, State.PHASE]
	if not in_attack and state != State.HURT:
		_poise_count += 1
		if _poise_count >= poise_hits:
			_poise_count = 0
			state = State.HURT
			_state_t = 0.0
			_play_anim("hurt")
	if hp <= 0:
		_die()
		return
	if hp <= phase2_hp and phase == 1:
		_enter_phase2()
		return
	# 记录贴身连续受击，等到可行动的空档再反击（与第一关同一套判定）
	var pl := _nearest_player()
	if _aggro and pl != null and _counter_cd <= 0.0 \
			and absf(pl.global_position.x - global_position.x) <= counter_range \
			and _same_platform(pl):
		_counter_hits += 1
		_counter_window_left = counter_hit_window
	else:
		_counter_hits = 0

func _enter_phase2() -> void:
	# 二阶段：播 transform 4 帧 + 无敌 1.5s + 清弹幕，随后开放召唤/旋风两招。
	phase = 2
	phase_changed.emit(2)
	SfxManager.play("boss_phase_shift", global_position)
	_pending.clear()
	_hide_incoming_attacks()
	_invuln_left = 1.5
	state = State.PHASE
	_state_t = 0.0
	_show_frame("transform", 0)
	# 一进入二阶段立刻召出林精（不再等 P4 抽招/前摇）
	_spawn_sprite()
	print("[幽林古树灵 %s] 血量过半进入二阶段（无敌 1.5s，立即召唤林精，开放落叶旋风）" % name)

func _die() -> void:
	state = State.DEATH
	velocity = Vector2.ZERO
	for c in get_children():
		if c is CollisionShape2D:
			(c as CollisionShape2D).set_deferred("disabled", true)
	sprite.modulate = Color.WHITE
	_pending.clear()
	_hide_incoming_attacks()
	_clear_sprite()      # Boss 死亡时清掉召唤的林精
	SfxManager.play("boss_death", global_position)
	_death_step = 0
	_death_t = 0.0
	_show_frame("death", 0)
	_clear_bullets()
	boss_defeated.emit()
	print("[幽林古树灵 %s] 被击败" % name)
	var t := get_tree().create_timer(0.15)
	t.timeout.connect(func():
		drop_requested.emit(DROP_TABLE_ID, global_position + Vector2(0, FOOT_OFFSET), ENEMY_ID, true)
		died.emit(ENEMY_ID, true))
	var t2 := get_tree().create_timer(6 * DEATH_FRAME_TIME + 0.2)
	t2.timeout.connect(queue_free)

func _tick_death(delta: float) -> void:
	_death_t += delta
	var fi := clampi(int(_death_t / DEATH_FRAME_TIME), 0, 5)
	_show_frame("death", fi)

## --- 逐帧动画 + 脚底对齐 ---
func _play_anim(anim: String) -> void:
	if sprite.animation != anim:
		sprite.play(anim)
	_apply_frame_align(anim, sprite.frame)

func _show_frame(anim: String, frame: int) -> void:
	if sprite.animation != anim:
		sprite.play(anim)
	sprite.frame = clampi(frame, 0, sprite.sprite_frames.get_frame_count(anim) - 1)
	_apply_frame_align(anim, sprite.frame)

func _on_frame_changed() -> void:
	_apply_frame_align(sprite.animation, sprite.frame)

func _apply_frame_align(anim: String, frame: int) -> void:
	if not SCALES.has(anim):
		return
	var base_scl: float = SCALES[anim]
	var arr: Array = OFFSETS[anim]
	var fi := clampi(frame, 0, arr.size() - 1)
	# 视觉放大 BOSS_SCALE 倍，同时补偿锚点使脚底保持在节点 y+FOOT_OFFSET（不悬空、不下陷）
	var scl: float = base_scl * BOSS_SCALE
	var anchor_adj := (FOOT_OFFSET / base_scl) * (1.0 / BOSS_SCALE - 1.0)
	sprite.scale = Vector2(scl, scl)
	sprite.offset.y = float(ANCHOR[anim]) + anchor_adj + float(arr[fi])

## --- 工具 ---
func _add_world(node: Node) -> void:
	# 生成在关卡根（与 boss_moss_guardian 一致），避免跟着 Boss 位移/翻转
	var parent := get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(node)

func _hide_incoming_attacks() -> void:
	_clear_bullets()

func _clear_bullets() -> void:
	for b in get_tree().get_nodes_in_group("enemy_bullets"):
		b.queue_free()
	for a in get_tree().get_nodes_in_group("boss_attacks"):
		a.queue_free()

## Boss 死亡时清掉召唤的林精（场上最多 1 只）
func _clear_sprite() -> void:
	if _summoned != null and is_instance_valid(_summoned):
		_summoned.queue_free()
	_summoned = null

func _same_platform(p: Node2D) -> bool:
	return EnemySlope.on_same_platform(self, p, FOOT_OFFSET, FLOOR_MASK, 80.0)

## 前方 dir 方向、距身体中心 ahead 处的地面相对脚底落差：
## 正 = 前方地面更高（台阶，需要跃上），负 = 更低（可走下去），NAN = 高于可跃上限的墙或深坑。
func _probe_ahead(dir: float, ahead: float) -> float:
	var foot := EnemySlope.foot_pos(self, FOOT_OFFSET)
	var g := EnemySlope.ground_y(self, foot.x + dir * ahead, foot.y - STEP_MAX_UP - 20.0,
			foot.y + DROP_PROBE_DOWN, FLOOR_MASK)
	if is_nan(g):
		return NAN
	return foot.y - g

## 是否只靠边角架在台阶/台沿上（落地时中心正下方地面比脚底低一截）：
## 此时不算真正站稳，不能停下出招，要继续朝玩家走/跳落到实地，避免半身悬在台阶上。
func _balanced_on_edge() -> bool:
	if not is_on_floor():
		return false
	var foot := EnemySlope.foot_pos(self, FOOT_OFFSET)
	var g := EnemySlope.ground_y(self, foot.x, foot.y - 6.0, foot.y + 48.0, FLOOR_MASK)
	return not is_nan(g) and g - foot.y > 14.0

## 前方 dir 方向是否有挡在身体上的障碍（墙/头顶横梁/矮檐）：
## 脚底上方 10 / 44 / 72 / 88px 四处各打一条水平短线，命中地形即视为走不过去（忽略玩家等角色）。
func _blocked_ahead(dir: float) -> bool:
	# 已贴着同向墙面（上一帧 move_and_slide 结果）直接算挡
	if is_on_wall() and signf(get_wall_normal().x) == -dir:
		return true
	var space := get_world_2d().direct_space_state
	var foot := EnemySlope.foot_pos(self, FOOT_OFFSET)
	var x0 := global_position.x + dir * 24.0
	var x1 := global_position.x + dir * (BODY_HALF_W + 10.0)
	var excl: Array[RID] = [get_rid()]
	for h: float in [10.0, 44.0, 72.0, 88.0]:
		var q := PhysicsRayQueryParameters2D.create(Vector2(x0, foot.y - h), Vector2(x1, foot.y - h), FLOOR_MASK)
		q.exclude = excl
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		if hit.get("collider") is CharacterBody2D:
			continue
		return true
	return false

## 起跳跃上/跳下台阶：给竖直初速并保持朝 dir 的水平速度，落地时由计时逻辑收尾
func _start_hop(dir: float, jump_speed: float = HOP_JUMP_SPEED) -> void:
	_hop_left = HOP_MAX_TIME
	_hop_air = false
	_hop_dir = dir
	velocity.y = -jump_speed

func _update_facing(p: Node2D) -> void:
	if p == null or _face_cd > 0.0:
		return
	var dir := 1 if p.global_position.x > global_position.x else -1
	if dir == _facing:
		return
	_facing = dir
	sprite.flip_h = _facing < 0
	_face_cd = 0.25

func _nearest_player() -> Node2D:
	var players := get_tree().get_nodes_in_group("players")
	if players.is_empty():
		var cs := get_tree().current_scene
		if cs != null:
			return cs.find_child("Player", true, false) as Node2D
		return null
	var best: Node2D = null
	var best_d := INF
	for pl in players:
		if pl is Node2D:
			var d := global_position.distance_squared_to((pl as Node2D).global_position)
			if d < best_d:
				best_d = d
				best = pl as Node2D
	return best

func get_behavior_name() -> String:
	match state:
		State.IDLE: return "待机"
		State.CHASE: return "追击"
		State.THINK: return "观察"
		State.TELEGRAPH: return "前摇·" + _cur_pattern
		State.SLAM: return "巨拳震地"
		State.SWEEP: return "枝横扫"
		State.BREATH: return "风息吐息"
		State.SUMMON: return "召唤林精"
		State.GALE: return "落叶旋风"
		State.PHASE: return "二阶段转换"
		State.RECOVER: return "硬直"
		State.HURT: return "受击"
		State.DEATH: return "死亡"
	return "未知"
