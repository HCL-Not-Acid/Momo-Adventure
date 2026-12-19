extends CharacterBody2D
## 第二关 Boss：幽林古树灵（boss_forest_ancient）—— P1~P6 循环。
## 帧表 scenes/enemies/boss_forest_ancient_frames.tres（AtlasTexture region，像素留在原图集）。
## 规格：enemy-rules.md §4.2 + boss-forest-ancient-art.md §三
##   96×96，血 180（≤90 转二阶段，播 transform 4 帧 + 无敌 1.5s）；
##   追击 60，贴近 48px 停手出招；受击不打断招式、硬直 0.2s 后回观察窗。
## 一阶段三招（调试伤害）：
##   P1 巨拳震地 root_slam   前摇 1.0s / 半径 150 / 砸后停 0.18s / 12
##   P2 枝横扫   branch_sweep 蓄力 0.27s / 总时长 0.70s / 身前一片 / 10
##   P3 风息吐息 spore_breath 前摇 0.6s / 吐息 0.5s / 后摇 0.3s / CD 1.0s / 10 每 0.25s + 击退
##   蓝菇枝条无美术 → 剑光代替（forest_branch_slash.tscn）；
##   风息吐息 → wind/air-burst 17 帧动画、单向朝玩家喷出、伤害+击退（forest_wind_breath.tscn）。
## 二阶段新增两招：
##   P4 召唤林精 summon_sprite 前摇 0.6s / CD 4.5s / 场上最多 1 只，行为复用 forest_spore
##   P5 落叶旋风 leaf_gale     前摇 0.6s / 半径 130 / 推开 60px / CD 3.5s / 纯位移无伤害
##   P6 强化吐息（扇形夹角加大、持续 0.7s）
## 招式选择：距离带 + 独立冷却 + 权重随机 + 禁连续重复；近身连招后 1.8s 内锁吐息；
##   落叶旋风纯位移推开玩家，不追加伤害招式；召唤后转中距离游走优先吐息。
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
const BODY_HEIGHT := 96.0
const FOOT_OFFSET := 48.0
const FLOOR_MASK := 3
# 仅视觉整体放大到 1.5 倍；碰撞体/受击框/招式半径/距离判定均不变。
# 逐帧锚点按 anchor' = anchor + (48/base_scl)*(1/BOSS_SCALE - 1) 补偿，保证脚底仍落在节点 y+48。
const BOSS_SCALE := 1.5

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

@export var max_hp: int = 180
@export var phase2_hp: int = 90
@export var chase_speed: float = 60.0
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

# 节奏
@export var slam_windup: float = 1.0          # 双拳蓄力上抬（原 1.2）
@export var slam_hold: float = 0.18           # 砸后停（原 0.22）
@export var sweep_windup: float = 0.27        # 侧身拧腰蓄力（原 0.30）
@export var sweep_total: float = 0.70
@export var breath_windup: float = 0.60       # 吐息前摇（原 0.70）
@export var breath_duration: float = 0.50
@export var breath_recover: float = 0.30      # 吐息后摇（原 0.40）
@export var hurt_time: float = 0.20           # 受击硬直 0.2s
@export var observe_min: float = 0.45
@export var observe_max: float = 0.70
@export var cd_melee: float = 1.0             # 近身招间隔（原 1.5）
@export var cd_breath: float = 1.0            # 吐息冷却（原 1.5）
@export var cd_summon: float = 4.5            # 召唤林精冷却（原 6.0）
@export var cd_gale: float = 3.5              # 落叶旋风冷却（原 5.0）
@export var melee_lock_breath: float = 1.8    # 近身连招后锁远程吐息（原 3.0）

# 二阶段
@export var phase2_speedup: float = 0.85      # 前摇整体缩短约 15%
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
var _death_step := 0
var _death_t := 0.0
const DEATH_FRAME_TIME := 0.14

var _hp_bar = null
const BOSS_BAR_SCRIPT := preload("res://scenes/enemies/boss_hp_bar.gd")
const HP_BAR_X := -72.5                 # 血条宽约 145px，中心对准节点 x=0（水平居中）
const HP_BAR_GAP := 8.0                 # 血条底边与头顶的间距
const HP_BAR_CONTENT_H := 24.0          # 血条控件内容高度（名字行 + 条体 + 余量）

@onready var sprite: AnimatedSprite2D = $Sprite

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	_play_anim("idle")
	sprite.frame_changed.connect(_on_frame_changed)
	_hp_bar = BOSS_BAR_SCRIPT.new()
	_hp_bar.boss_name_text = "幽林古树灵"
	_hp_bar.position = Vector2(HP_BAR_X, -95.0)
	add_child(_hp_bar)
	_place_hp_bar()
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

	_state_t += delta
	for k in _cd:
		_cd[k] = maxf(0.0, _cd[k] - delta)
	_melee_lock_left = maxf(0.0, _melee_lock_left - delta)
	_invuln_left = maxf(0.0, _invuln_left - delta)
	_roam_after_summon = maxf(0.0, _roam_after_summon - delta)
	# 林精被玩家打死时清空引用，允许下一次召唤
	if _summoned != null and not is_instance_valid(_summoned):
		_summoned = null

	# 朝向：每 0.3s 查一次，翻转后 0.25s 冷却，出招期间方向锁定
	_face_cd = maxf(0.0, _face_cd - delta)
	var p := _nearest_player()
	if state in [State.IDLE, State.CHASE, State.THINK]:
		_face_check_t += delta
		if _face_check_t >= 0.3:
			_face_check_t = 0.0
			_update_facing(p)

	velocity.x = 0.0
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
			_play_anim("walk")
			if p == null or not _same_platform(p):
				_enter_idle(0.4)
			else:
				var gap := p.global_position.x - global_position.x
				if absf(gap) <= engage_distance:
					_enter_think(observe_min if _force_short_think else randf_range(observe_min, observe_max))
					_force_short_think = false
				else:
					var dir := signf(gap)
					# 前方过不去（撞墙 / 前方无落脚地面）：转待机，不再顶着障碍走
					var wall_block := is_on_wall() and signf(get_wall_normal().x) == -dir
					var floor_gone := not EnemySlope.has_floor_ahead(self, dir, BODY_HALF_W + 16.0, FOOT_OFFSET, FLOOR_MASK)
					if wall_block or floor_gone:
						_enter_idle(0.6)
					else:
						velocity.x = dir * chase_speed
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
				_enter_think(0.2)
	# 受击不打断招式：HURT 只在这些空闲态生效（见 take_damage）

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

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
	_cd["summon"] = cd_summon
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
	_cd["gale"] = cd_gale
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
		_enter_think(observe_min if _force_short_think else randf_range(observe_min, observe_max))
		_force_short_think = false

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
		_cd[pick] = cd_melee
	elif pick == "breath" and _cd[pick] <= 0.0:
		_cd[pick] = cd_breath
	_cur_pattern = pick
	_pending.clear()
	_pending.append(pick)
	if pick in ["slam", "sweep"]:
		_melee_lock_left = melee_lock_breath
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
	_think_total = dur
	# 不清 pending：已排队的招式要在观察窗结束后接上
	_play_anim("idle")

func _enter_recover(kind: String) -> void:
	state = State.RECOVER
	_state_t = 0.0
	_recover_kind = kind
	_recover_total = {
		"slam": 0.45,
		"sweep": 0.35,
		"breath": breath_recover,
		"summon": 0.50,
		"gale": 0.45,
	}[kind]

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
	# 受击不打断招式：只在空闲态进 HURT，硬直 0.2s 后回观察窗
	if state in [State.IDLE, State.CHASE, State.THINK, State.RECOVER]:
		state = State.HURT
		_state_t = 0.0
		_pending.clear()
		_play_anim("hurt")
	if hp <= 0:
		_die()
		return
	if hp <= phase2_hp and phase == 1:
		_enter_phase2()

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
	print("[幽林古树灵 %s] 血量过半进入二阶段（无敌 1.5s，开放召唤林精/落叶旋风）" % name)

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
	_place_hp_bar()

## 血条始终悬在当前帧渲染头顶上方、水平居中，不随 1.5 倍放大而与本体重合。
## BossHpBar 是 Control，position 即其左上角；内容从局部 y=-2 起、高度约 HP_BAR_CONTENT_H，
## 故把控件底边（position.y + HP_BAR_CONTENT_H）对齐到「头顶点 - 间距」。
func _place_hp_bar() -> void:
	if _hp_bar == null:
		return
	var tex := sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	if tex == null:
		return
	var head_top := sprite.scale.y * (-tex.get_size().y * 0.5 + sprite.offset.y)
	_hp_bar.position = Vector2(HP_BAR_X, head_top - HP_BAR_GAP - HP_BAR_CONTENT_H)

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
