extends CharacterBody2D
## 第一关 Boss：苔林遗迹守卫（boss_moss_guardian，石魔像形态）
## 图集 assets/sprites/enemies/boss_stone_golem_lava_spritesheet.png，帧数以图为准：
##   帧规格 待机6 / 砸地攻击5 / 受击3 / 死亡7 / 阶段转换5（AtlasTexture 取 region，不切图）。
## 规则（enemy-rules.md §6）：
##   96×96；生命 150；两阶段（≤75 转二阶段：无敌 1.5s、清弹幕、播阶段转换）。
##   攻击循环（冷却 + 随机空档制）：
##     打完一招 → 强制 1.2~2s 随机待机观察窗口（只站着轻微呼吸，不可立刻接招）→
##     检索所有技能冷却 → 在冷却完成的技能里随机选一个 → 完整播放动画（不可打断）。
##   三招（图集：lava_spritesheet 砸地5帧 / attacks2 横扫6帧+施放5帧+地刺2帧）：
##     砸地 CD 3.5s：贴身（≤160px）可用，以自身为中心半径130 全向迸溅；
##     横扫 CD 2.8s：贴身可用，身前弧光快拳；
##     组合技【地刺+横扫】整套 CD 5.5s：玩家在远处（>240px）时可选，
##       地刺（朝 Boss 面前方向 120/360/600px 一根一根连续冒出）动画结束 → 立刻执行横扫；
##     开局保护：撞见玩家后前 3s 不释放地刺；不画预警，靠动作读招。
##   受击：不击退，硬直 0.05s，每 0.15s 最多结算一次；玩家攻击不打断 Boss 出招。
##   死亡：清弹幕，发 boss_defeated + drop_requested + died。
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

enum State { IDLE, CHASE, WINDUP, SLAM, RECOVER, SWEEP, CAST, REST, HURT, PHASE, DEATH }

@export var max_hp: int = 150            # 两阶段：≤75 转二阶段
@export var slam_damage: int = 10        # Boss 单次伤害 10
@export var sweep_damage: int = 10       # 横扫伤害
@export var spikes_damage: int = 10      # 地刺伤害（每根）
@export var engage_distance: float = 120.0  # 追到这个距离就停下待机起手（略小于砸地半径，保证砸得到）
@export var melee_distance: float = 160.0   # 贴身近战（砸地/横扫交替）的距离上限
@export var cast_distance: float = 240.0    # 玩家比这更远时：站定施放地刺（远程惩罚）
@export var slam_radius: float = 100.0      # 砸地爆炸半径（以 Boss 中心为圆心，再缩小一档）
@export var spikes_count: int = 3           # 一阶段地刺数（玩家脚下 + 两侧）
@export var phase2_spikes_count: int = 5    # 二阶段地刺变 5 根
@export var spikes_spacing: float = 240.0   # 地刺间距
@export var spike_interval: float = 0.3     # 地刺一根一根冒的间隔（留躲避空间）
@export var chase_speed: float = 72.0    # 跟随玩家的移动速度（石魔像，沉而慢）
@export var aggro_distance: float = 420.0  # 玩家走进这个距离才算"撞见"Boss，此前一直待机不动
# 挥拳砸地做成一气呵成的连贯发力：抬手起势 → 高举 → 快速挥下 → 迸溅 → 压低贴地
@export var windup_time: float = 0.35    # 起势 + 高举（抬得越高砸得越狠）
@export var swing_time: float = 0.12     # 挥下（快，才显得有力度）
@export var impact_time: float = 0.22    # 迸溅停留
@export var recover_time: float = 0.45   # 压低身体贴地（起身前的输出窗口）
# 技能冷却（强制 CD：同一招不能连续刷）；【地刺+横扫】是一套组合技，整套共享长 CD
@export var sweep_cd: float = 2.8        # 横扫 CD
@export var slam_cd: float = 3.5         # 砸地 CD
@export var combo_cd: float = 5.5        # 地刺+横扫组合技 CD（威胁最高，冷却最长）
# 每次打完一招后强制进入 1.2~2s 随机待机观察窗口：Boss 只站着轻微呼吸，不接下一招
@export var idle_gap_min: float = 1.2
@export var idle_gap_max: float = 2.0
# 开局保护：撞见玩家后前 3s 不释放地刺（组合技）
@export var combo_lock_time: float = 3.0
@export var phase2_hp: int = 75

var hp: int = max_hp
var state: State = State.IDLE
var phase: int = 1

var _state_timer := 0.0
var _idle_wait := 0.0
var _facing := 1
var _last_settle_at := -10.0     # 上次受击结算时刻（0.15s 结算一次）
var _aggro := false              # 是否已经"撞见"玩家（false 时只待机，不追不走）
var _slam_target := Vector2.ZERO # 砸地中心 = Boss 自己脚下
var _sweep_hit_done := false     # 本次横扫是否已生成判定
var _cast_spawned := false       # 本次施放是否已迸发地刺
# 技能冷却计时（剩余秒数，0 = 可用）；_fight_time = 撞见玩家后的战斗时长
var _cd_slam := 0.0
var _cd_sweep := 0.0
var _cd_combo := 0.0
var _fight_time := 0.0
# 追击卡住检测：想走但位移几乎为 0（撞隐形边界墙/平台边缘主动停步）→ 不原地踏步
var _chase_probe_t := 0.0
var _chase_probe_x := 0.0
# 卡住记忆：被障碍挡住后不再反复发起追击（否则每次待机结束都走两步又被挡回）
# 玩家位置大幅变化（绕过障碍）才解除
var _stuck_blocked := false
var _stuck_player_x := 0.0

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

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var body_collision: CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	_play_anim("idle")
	sprite.frame_changed.connect(_on_frame_changed)
	_build_hp_bar()
	health_changed.connect(_on_hp_bar_health_changed)
	_idle_wait = randf_range(idle_gap_min, idle_gap_max)
	print("[苔林遗迹守卫 %s] 苏醒（HP %d，两阶段，砸地 %d）" % [name, max_hp, slam_damage])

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

	var p := _nearest_player()
	if p != null:
		_face_towards(p.global_position.x)

	# 只有追击状态会走动；出招（前摇/砸地/后摇）时站定，方便玩家读招
	if state == State.CHASE and p != null:
		var gap: float = p.global_position.x - global_position.x
		velocity.x = 0.0 if absf(gap) < 12.0 else clampf(gap, -1.0, 1.0) * chase_speed
		# 悬崖边停步：前方没有地面就不再往前，免得追着追着掉坑里
		if not _ground_ahead(p.global_position.x):
			velocity.x = 0.0
	else:
		velocity.x = 0.0
	move_and_slide()

	_state_timer += delta
	# 冷却计时：撞见玩家后开始战斗计时（开局前 3s 禁地刺组合）；CD 走完归零
	if _aggro:
		_fight_time += delta
	_cd_slam = maxf(0.0, _cd_slam - delta)
	_cd_sweep = maxf(0.0, _cd_sweep - delta)
	_cd_combo = maxf(0.0, _cd_combo - delta)
	match state:
		State.IDLE:
			_play_anim("idle")
			_face_player(p)
			# 见到玩家之前（未进入警觉距离）只原地待机，不走来走去也不出招
			if not _aggro:
				if p != null and absf(p.global_position.x - global_position.x) <= aggro_distance:
					_aggro = true
					print("[苔林遗迹守卫 %s] 撞见玩家，开始追击" % name)
				return
			if p == null:
				return
			_idle_wait -= delta
			if _idle_wait <= 0.0:
				_decide_next(p)     # 空档结束 → 检索技能冷却，随机选一招
		State.CHASE:
			# 跟随玩家：行走动画真实移动，玩家一站进攻击范围就停步进观察窗口再选招
			_play_anim("walk")
			if p == null:
				_enter_idle(0.4)
			else:
				_face_player(p)
				var d := absf(p.global_position.x - global_position.x)
				if d <= engage_distance and _state_timer >= 0.25:
					_enter_idle(randf_range(idle_gap_min, idle_gap_max))    # 贴身 → 强制观察窗口 → 再选招
				else:
					# 卡住检测：每 0.3s 看一次位移，想走却几乎没动（撞隐形墙/平台边缘）
					# → 记住被挡，站着待机；组合技好了就远程惩罚，不再原地反复迈步
					_chase_probe_t += delta
					if _chase_probe_t >= 0.3:
						if absf(global_position.x - _chase_probe_x) < 4.0 and d > melee_distance:
							_stuck_blocked = true
							_stuck_player_x = p.global_position.x
							if _cd_combo <= 0.0 and _fight_time >= combo_lock_time:
								_cd_combo = combo_cd
								_enter_cast(p)
								return
							_enter_idle(randf_range(idle_gap_min, idle_gap_max))
							return
						_chase_probe_t = 0.0
						_chase_probe_x = global_position.x
		State.WINDUP:
			# 起势 → 高举（抬得高、节奏快，砸下去才有力）
			_show_attack_frame(0 if _state_timer < windup_time * 0.35 else 1)
			if _state_timer >= windup_time:
				_enter_slam()
		State.SLAM:
			# 连贯挥下：第 3 → 第 4 幅，接触瞬间迸溅
			_show_attack_frame(2 if _state_timer < swing_time * 0.5 else 3)
			if _state_timer >= swing_time:
				_enter_recover()
		State.RECOVER:
			if _state_timer < impact_time:
				_show_attack_frame(4)     # 砸地迸溅
			else:
				_show_hurt_frame(1)       # 身体压低贴地，不再悬空
			if _state_timer >= impact_time + recover_time:
				_enter_rest()
		State.SWEEP:
			# 起手→后拉→挥出（判定）→弧光→收势，一气呵成
			var st := _state_timer
			var fi := 0
			if st < 0.08:
				fi = 0
			elif st < 0.18:
				fi = 1
			elif st < 0.28:
				fi = 2
			elif st < 0.38:
				fi = 3
			elif st < 0.46:
				fi = 4
			else:
				fi = 5
			_show_atk2_frame("sweep", fi)
			if st >= 0.18 and not _sweep_hit_done:
				_sweep_hit_done = true
				var slash: Area2D = SLASH_SCENE.instantiate()
				var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
				parent.add_child(slash)
				slash.setup(global_position, sweep_damage, _facing > 0)
				print("[苔林遗迹守卫 %s] 横扫！身前弧光（伤害 %d）" % [name, sweep_damage])
			if st >= 0.55:
				_enter_rest()
		State.CAST:
			# 施放动画自动播帧；0.45s 时在玩家脚下及两侧迸发地刺（二阶段 5 根）
			_play_anim("cast")
			if _state_timer >= 0.45 and not _cast_spawned:
				_cast_spawned = true
				if p != null:
					_spawn_spikes_row(p)
				print("[苔林遗迹守卫 %s] 施放地刺（P%d：%d 根，每根伤害 %d）" % [
					name, phase, _spike_count_now(), spikes_damage])
			if _state_timer >= 0.7:
				# 地刺组合技固定衔接：地刺动画结束 → 立刻执行横扫（整套共用 combo CD）
				_enter_sweep(true)
		State.REST:
			# 强制待机观察窗口：打完一招后 1.2~2s 随机空档，只站着轻微呼吸
			_play_anim("idle")
			if _state_timer >= _idle_wait:
				_decide_next(p)
		State.HURT:
			# 受击：低头蜷身 0.22s（能看清被打到的反应），然后回到待机
			if _state_timer >= 0.22:
				state = State.IDLE
				_state_timer = 0.0
				_idle_wait = 0.2
		State.PHASE:
			# 阶段转换 1.5s 无敌（动画 loop=false 播完停在最后一帧）
			if _state_timer >= 1.5:
				_enter_rest()

## --- 砸地 ---
func _enter_windup(p: Node2D) -> void:
	state = State.WINDUP
	_state_timer = 0.0
	_face_player(p)
	_show_attack_frame(0)
	# 砸地中心 = Boss 自己的脚底：以自身为圆心向四周炸，玩家要跑出半径才躲得掉
	_slam_target = global_position + Vector2(0, FOOT_OFFSET)
	print("[苔林遗迹守卫 %s] 起手：抬起藤蔓锤（%.2fs 起势后高举）" % [name, windup_time * 0.35])

func _enter_slam() -> void:
	state = State.SLAM
	_state_timer = 0.0

## 迸溅瞬间：以 Boss 自身脚下为中心生成全向爆炸（一次性范围伤害）
func _enter_recover() -> void:
	state = State.RECOVER
	_state_timer = 0.0
	var blast: Area2D = BLAST_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(blast)
	blast.setup(global_position + Vector2(0, FOOT_OFFSET), slam_damage, slam_radius,
			impact_time, _facing > 0)
	print("[苔林遗迹守卫 %s] 砸地！以自身为中心半径 %.0f 迸溅，伤害 %d" % [
		name, slam_radius, slam_damage])

## --- 横扫（贴身近战，与砸地交替）---
## from_combo=true 表示这是【地刺+横扫】组合技的固定衔接横扫（不占横扫独立 CD）
func _enter_sweep(from_combo := false) -> void:
	state = State.SWEEP
	_state_timer = 0.0
	_sweep_hit_done = false
	_show_atk2_frame("sweep", 0)
	if from_combo:
		print("[苔林遗迹守卫 %s] 组合技衔接：地刺落 → 立刻横扫" % name)
	else:
		print("[苔林遗迹守卫 %s] 蓄力横扫" % name)

## --- 施放地刺（中远程惩罚）---
func _enter_cast(p: Node2D) -> void:
	state = State.CAST
	_state_timer = 0.0
	_cast_spawned = false
	_face_player(p)
	_play_anim("cast")
	print("[苔林遗迹守卫 %s] 捶地施法，地面隆起石刺" % name)

func _spike_count_now() -> int:
	return spikes_count if phase == 1 else phase2_spikes_count

## 朝 Boss 面前方向依次迸发一排地刺（不追踪玩家脚下）：
## 全部落在 Boss 所在平面，从身前 120px 开始每隔 spikes_spacing 一根，
## 一根一根连续冒出（间隔 spike_interval），玩家看第一根就有时间走位
func _spawn_spikes_row(_p: Node2D) -> void:
	var plane: float = global_position.y + FOOT_OFFSET   # Boss 自己脚下的地面
	var count := _spike_count_now()
	var order: Array[float] = []
	for i in count:
		order.append(global_position.x + _facing * (120.0 + spikes_spacing * i))
	_spawn_spikes_seq(order, plane)

## 逐根生成地刺（异步）：每根间隔 spike_interval；Boss 死亡即停止后续
func _spawn_spikes_seq(order: Array[float], plane: float) -> void:
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	for i in order.size():
		if i > 0:
			await get_tree().create_timer(spike_interval).timeout
		if not is_inside_tree() or state == State.DEATH:
			return    # 施放中被打断（死亡），剩余地刺不再冒出
		var spikes: Area2D = SPIKES_SCENE.instantiate()
		parent.add_child(spikes)
		spikes.setup(Vector2(order[i], plane), spikes_damage, i % 3)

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

func _enter_rest() -> void:
	state = State.REST
	_state_timer = 0.0
	_play_anim("idle")
	# 强制待机观察窗口：1.2~2s 随机空档，Boss 只站着轻微呼吸，窗口结束才检索冷却选招
	_idle_wait = randf_range(idle_gap_min, idle_gap_max)

## --- 跟随玩家 ---
## 玩家出了攻击范围 → 迈步跟过去；玩家一站进范围 → 回到待机，从待机起手出招
func _enter_chase() -> void:
	state = State.CHASE
	_state_timer = 0.0
	_chase_probe_t = 0.0
	_chase_probe_x = global_position.x
	_play_anim("walk")    # 追击时播放行走动画
	print("[苔林遗迹守卫 %s] 玩家太远，迈步跟过去" % name)

func _enter_idle(wait: float) -> void:
	state = State.IDLE
	_state_timer = 0.0
	_idle_wait = wait
	sprite.play("idle")

## --- 选招 ---
## 待机空档结束 → 检索所有技能冷却，在冷却完成的技能里随机选一个。
## 规则：
##   贴身(≤160)：砸地(CD 3.5) / 横扫(CD 2.8) 随机；
##   玩家在远处(>240)：组合技【地刺+横扫】(整套 CD 5.5，撞见玩家后前 3s 禁用)；
##   全部在冷却 → 继续追击或原地再观察。
func _decide_next(p: Node2D) -> void:
	if p == null:
		_enter_idle(0.4)
		return
	var d := absf(p.global_position.x - global_position.x)
	var options: Array[String] = []
	if d <= melee_distance:
		if _cd_slam <= 0.0:
			options.append("slam")
		if _cd_sweep <= 0.0:
			options.append("sweep")
	elif d > cast_distance and _cd_combo <= 0.0 and _fight_time >= combo_lock_time:
		options.append("combo")
	if options.is_empty():
		if d > engage_distance:
			# 被障碍挡住过且玩家没绕过来：不追（追也是走两步被挡回=原地踏步），
			# 站着待机，组合技 CD 好了直接远程惩罚
			if _stuck_blocked and absf(p.global_position.x - _stuck_player_x) <= 150.0:
				if _cd_combo <= 0.0 and _fight_time >= combo_lock_time:
					_cd_combo = combo_cd
					_enter_cast(p)
				else:
					_enter_idle(randf_range(idle_gap_min, idle_gap_max))
				return
			_enter_chase()      # 招式都在冷却 → 继续贴近/追击，CD 好了再打
		else:
			_enter_idle(0.3)    # 贴身但全在冷却 → 原地再观察一下
		return
	var pick: String = options[randi() % options.size()]
	match pick:
		"slam":
			_cd_slam = slam_cd
			_enter_windup(p)
		"sweep":
			_cd_sweep = sweep_cd
			_enter_sweep()
		"combo":
			_cd_combo = combo_cd
			_enter_cast(p)
	print("[苔林遗迹守卫 %s] 选招→%s（剩余CD 砸地%.1f 横扫%.1f 组合%.1f）" % [
		name, pick, _cd_slam, _cd_sweep, _cd_combo])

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
	if state in [State.IDLE, State.CHASE, State.REST]:
		state = State.HURT
		_state_timer = 0.0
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
	_play_anim("phase")      # 熔岩发光 5 帧，loop=false
	phase_changed.emit(2)
	_clear_bullets()
	print("[苔林遗迹守卫 %s] 血量过半，进入二阶段（无敌 1.5s，清弹幕）" % name)

## --- 死亡 ---
func _die() -> void:
	state = State.DEATH
	velocity = Vector2.ZERO
	body_collision.set_deferred("disabled", true)
	sprite.modulate = Color.WHITE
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
	var fi: int = clampi(i, 0, OFFSET_ATTACK.size() - 1)
	sprite.frame = fi
	sprite.offset.y = float(OFFSET_ATTACK[fi])

func _show_hurt_frame(i: int) -> void:
	if sprite.animation != "hurt":
		sprite.play("hurt")
	var fi: int = clampi(i, 0, OFFSET_HURT.size() - 1)
	sprite.frame = fi
	sprite.offset.y = float(OFFSET_HURT[fi])

func _show_death_frame(i: int) -> void:
	if sprite.animation != "death":
		sprite.play("death")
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
			return "跟随玩家"
		State.WINDUP:
			return "砸地前摇"
		State.SLAM:
			return "砸地"
		State.RECOVER:
			return "砸地后摇"
		State.SWEEP:
			return "横扫"
		State.CAST:
			return "施放地刺"
		State.REST:
			return "停手回合"
		State.HURT:
			return "受击硬直"
		State.PHASE:
			return "阶段转换"
		State.DEATH:
			return "死亡"
	return "未知"

func _face_towards(x: float) -> void:
	var dir := x - global_position.x
	if absf(dir) > 8.0:
		_facing = 1 if dir > 0.0 else -1
		sprite.flip_h = _facing < 0

func _face_player(p: Node2D) -> void:
	if p != null:
		_face_towards(p.global_position.x)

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
