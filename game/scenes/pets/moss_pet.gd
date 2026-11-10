extends CharacterBody2D
## 苔藓灵宠首版：独立受重力与地面碰撞影响，跟随、越障、近战攻击与Q技能。
## 索敌规则：优先攻击正在攻击的敌人；宠物空闲而玩家正在攻击时，跟随玩家去打玩家攻击的目标。

const SHEET := preload("res://assets/sprites/enemies/mossbud_stage123_spritesheet.png")
# 各阶段数值（见灵宠设定表“六、宠物经验与进化”）：attack_range 为进入攻击距离，命中判定额外 +8 像素。
const STAGE_STATS: Array[Dictionary] = [
	{"damage": 6, "interval": 1.0, "acquire": 180.0, "attack_range": 48.0},
	{"damage": 9, "interval": 0.9, "acquire": 210.0, "attack_range": 52.0},
	{"damage": 12, "interval": 0.8, "acquire": 240.0, "attack_range": 56.0},
]
const EVOLUTION_TIME := 3.0  # 进化演出总时长；进化行为 4 帧 × 8fps 循环，恰好播满 6 轮
const FOLLOW_DISTANCE := 52.0
const FOLLOW_SPEED := 150.0
const CATCHUP_SPEED := 320.0
const FOLLOW_STOP_DISTANCE := 2.0  # 距目标点该范围内即停下，避免在阈值边界逐帧微调
const FLIP_THRESHOLD := 8.0        # 偏差超过该值才翻转朝向，避免临界距离处每帧镜像
const GRAVITY := 980.0
const JUMP_SPEED := -300.0
const ATTACK_WINDUP := 0.2
const ATTACK_ANIMATION_TIME := 0.4
# 各动画帧内最低不透明像素（脚下草丛）到 region 底边的透明留白，按阶段分别取值
const ANIM_BOTTOM_GAP := {
	"idle": [18.0, 19.0, 18.0],
	"move": [23.0, 23.0, 22.0],
	"attack": [18.0, 11.0, 9.0],
	"skill": [19.0, 17.0, 15.0],
	"evolution": [28.0, 20.0, 5.0],
}
const GROUND_PROBE_OFFSET := 24.0  # 前方悬空探测点的水平偏移
const GROUND_PROBE_DEPTH := 32.0   # 悬空探测向下的长度
const STUCK_DISTANCE := 300.0      # 与玩家超过该距离视为被困
const STUCK_TIME := 2.0            # 被困持续该时长后传送回玩家身边
const FLOOR_GRACE := 0.1           # 贴地判定缓冲，抑制 is_on_floor 抖动
const ANIM_SWITCH_INTERVAL := 0.1  # 待机/移动动画最短切换间隔
const JUMP_COOLDOWN := 0.5         # 两次起跳最小间隔，防止被地形挡住时原地连续弹跳
const BLOCKED_GIVEUP_TIME := 1.2   # 持续被地形挡住该时长后暂时放弃移动目标
const BLOCKED_RETRY_DELAY := 2.0   # 放弃目标后原地等待的时长，之后重新尝试越障

var player: Node2D
var _sprite: AnimatedSprite2D
var _attack_cooldown := 0.0
var _attack_elapsed := 0.0
var _attack_target: Node2D
var _attacked_this_swing := false
var _attacking := false
var _using_skill := false
var _skill_elapsed := 0.0
var _moving := false
var _jump_queued := false
var _ground_probe: RayCast2D
var _stuck_elapsed := 0.0
var _floor_grace := 0.0
var _anim_switch_lock := 0.0
var _jump_cooldown := 0.0
var _blocked_elapsed := 0.0
var _blocked_wait := 0.0
var _stage := 1
var _evolving := false
var _evolve_elapsed := 0.0
var _next_stage := 1
var _exp_bar: ProgressBar


func _ready() -> void:
	if is_instance_valid(player) and player is PhysicsBody2D:
		add_collision_exception_with(player as PhysicsBody2D)
	# 脚底前方的向下射线：探测下一步是否踩空。
	_ground_probe = RayCast2D.new()
	_ground_probe.name = "GroundProbe"
	_ground_probe.position = Vector2(0.0, -2.0)
	_ground_probe.target_position = Vector2(0.0, GROUND_PROBE_DEPTH)
	_ground_probe.collision_mask = 3
	_ground_probe.enabled = true
	add_child(_ground_probe)
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Sprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2(0.34, 0.34)
	_sprite.position.y = -18.7
	add_child(_sprite)
	_sprite.sprite_frames = _make_sprite_frames()
	_play("idle")
	# 宠物头顶的经验条，随阶段进化清空重填。
	_exp_bar = ProgressBar.new()
	_exp_bar.name = "ExpBar"
	_exp_bar.show_percentage = false
	_exp_bar.position = Vector2(-20.0, -34.0)
	_exp_bar.size = Vector2(40.0, 5.0)
	_exp_bar.z_index = 5
	add_child(_exp_bar)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if _evolving:
		_evolve_elapsed += delta
		velocity.x = 0.0
		if not is_on_floor():
			velocity.y += GRAVITY * delta
		move_and_slide()
		if _evolve_elapsed >= EVOLUTION_TIME:
			_evolving = false
			_stage = _next_stage
			_play("idle", true)
		return
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_anim_switch_lock = maxf(0.0, _anim_switch_lock - delta)
	_jump_cooldown = maxf(0.0, _jump_cooldown - delta)
	_blocked_wait = maxf(0.0, _blocked_wait - delta)
	_moving = false
	var desired_x := global_position.x
	if _using_skill:
		_skill_elapsed += delta
		if _skill_elapsed >= 0.5:
			_using_skill = false
		velocity.x = 0.0
	elif _attacking:
		_update_attack(delta)
	else:
		# 被地形持续挡住后的等待期内不重新索敌，否则下一帧又会扑回障碍物上弹跳。
		var target: Node2D = null if _blocked_wait > 0.0 else _find_target()
		# 索敌范围内没目标（宠物无事）时支援玩家：玩家正在攻击谁，就跟过去打谁（含下平台）。
		if target == null:
			target = _player_combat_target()
		if target != null:
			# 站位停在攻击距离边缘，不再试图跑到敌人身体中心（避免顶住敌人来回蹭）。
			var approach_dir := signf(target.global_position.x - global_position.x)
			if approach_dir != 0.0:
				desired_x = target.global_position.x - approach_dir * (float(_stats()["attack_range"]) - 16.0)
			var target_distance := global_position.distance_to(target.global_position)
			if target_distance <= float(_stats()["attack_range"]):
				if _attack_cooldown <= 0.0:
					_begin_attack(target)
				else:
					desired_x = global_position.x
		elif _blocked_wait > 0.0:
			desired_x = global_position.x # 刚被地形挡住：先原地歇一下，不对着墙反复弹跳
		else:
			var facing := int(player.get("facing"))
			desired_x = player.global_position.x - float(facing) * FOLLOW_DISTANCE
		if not _attacking:
			_move_toward_x(desired_x, delta)

	if _jump_queued:
		velocity.y = JUMP_SPEED
		_jump_queued = false
	elif is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y += GRAVITY * delta
	move_and_slide()
	# 贴地缓冲：避免 is_on_floor() 单帧抖动导致待机/移动动画来回切换。
	if is_on_floor():
		_floor_grace = FLOOR_GRACE
	else:
		_floor_grace = maxf(0.0, _floor_grace - delta)
	var horizontal_gap := absf(desired_x - global_position.x)
	# 只有追赶目标被实体障碍挡住时才自行跳跃；不会复制玩家的跳跃动作。
	# 起跳有冷却，避免贴墙时每一帧都重新起跳（表现为原地反复抽搐）。
	if is_on_wall() and is_on_floor() and horizontal_gap > 8.0 and not _using_skill and not _attacking:
		if _jump_cooldown <= 0.0:
			_jump_queued = true
			_jump_cooldown = JUMP_COOLDOWN
	# 前方踩空时提前起跳跨越沟壑，避免直接走进缺口掉落。
	elif is_on_floor() and horizontal_gap > 8.0 and not _using_skill and not _attacking and _jump_cooldown <= 0.0:
		_ground_probe.position.x = signf(desired_x - global_position.x) * GROUND_PROBE_OFFSET
		_ground_probe.force_raycast_update()
		if not _ground_probe.is_colliding():
			_jump_queued = true
			_jump_cooldown = JUMP_COOLDOWN
	# 持续被地形挡住时暂时放弃目标、原地等待，之后重试，不再无限撞墙弹跳。
	if is_on_wall() and horizontal_gap > 8.0 and not _using_skill and not _attacking:
		_blocked_elapsed += delta
		if _blocked_elapsed >= BLOCKED_GIVEUP_TIME:
			_blocked_elapsed = 0.0
			_blocked_wait = BLOCKED_RETRY_DELAY
			_attacking = false
			_attack_target = null
	else:
		_blocked_elapsed = 0.0
	_update_stuck_teleport(delta)
	_update_locomotion_animation()


func play_heal_skill() -> void:
	if _using_skill:
		return
	_using_skill = true
	_skill_elapsed = 0.0
	_attacking = false
	_attack_target = null
	_play("skill", true)


## 更新头顶经验条；满级时条保持满格。
func set_exp(current: int, required: int, maxed: bool) -> void:
	if _exp_bar == null:
		return
	if maxed or required <= 0:
		_exp_bar.max_value = 1.0
		_exp_bar.value = 1.0
		return
	_exp_bar.max_value = float(required)
	_exp_bar.value = float(current)


## 播放当前阶段的进化动画，结束后切换到目标阶段。
func play_evolution(next_stage: int) -> void:
	if _evolving:
		return
	_evolving = true
	_evolve_elapsed = 0.0
	_next_stage = clampi(next_stage, 1, 3)
	_attacking = false
	_attack_target = null
	_using_skill = false
	velocity.x = 0.0
	_play("evolution", true)


func _stats() -> Dictionary:
	return STAGE_STATS[clampi(_stage - 1, 0, STAGE_STATS.size() - 1)]


## 宠物被地形困住（掉沟、卡墙）且远离玩家时，超时后直接回到玩家身边。
func _update_stuck_teleport(delta: float) -> void:
	if not is_instance_valid(player):
		return
	if global_position.distance_to(player.global_position) <= STUCK_DISTANCE:
		_stuck_elapsed = 0.0
		return
	_stuck_elapsed += delta
	if _stuck_elapsed < STUCK_TIME:
		return
	_stuck_elapsed = 0.0
	_attacking = false
	_attack_target = null
	_using_skill = false
	var facing := int(player.get("facing"))
	global_position = player.global_position + Vector2(-float(facing) * FOLLOW_DISTANCE, 0.0)
	velocity = Vector2.ZERO
	_play("idle", true)


func _move_toward_x(target_x: float, delta: float) -> void:
	var difference := target_x - global_position.x
	if absf(difference) <= FOLLOW_STOP_DISTANCE:
		velocity.x = 0.0
		return
	_moving = true
	var speed := CATCHUP_SPEED if absf(difference) > 130.0 else FOLLOW_SPEED
	# 本帧位移不超过剩余距离：否则会冲过目标点，下一帧再反向移动，形成 60Hz 原地抽搐。
	velocity.x = clampf(difference / maxf(delta, 0.001), -speed, speed)
	# 朝向滞回：偏差足够大才翻面，避免停在目标点附近时每帧左右镜像。
	if absf(difference) > FLIP_THRESHOLD:
		_sprite.flip_h = difference < 0.0


## 索敌：优先攻击正在攻击（蓄力/弹跳/瞄准）的敌人，其次选最近的；均在索敌范围内。
func _find_target() -> Node2D:
	var acquire := float(_stats()["acquire"])
	var closest: Node2D
	var closest_distance := acquire
	var closest_attacking: Node2D
	var closest_attacking_distance := acquire
	for candidate in get_tree().get_nodes_in_group("enemies"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var enemy := candidate as Node2D
		if not enemy.has_method("take_damage") or _is_defeated(enemy):
			continue
		var distance := global_position.distance_to(enemy.global_position)
		if distance <= closest_attacking_distance and _is_enemy_attacking(enemy):
			closest_attacking = enemy
			closest_attacking_distance = distance
		if distance <= closest_distance:
			closest = enemy
			closest_distance = distance
	return closest_attacking if closest_attacking != null else closest


## 敌人是否处于攻击动作中。不修改敌人脚本，只读取它们已有的公开数据：
## 1) 未来敌人若提供 is_attacking() 则直接用；2) 否则读 state 枚举值判断。
## 现有两类敌人的枚举：史莱姆 1=蓄力 2=弹跳；孢子菇 1=瞄准 2=射击后摇（也算刚攻击过）。
func _is_enemy_attacking(enemy: Node2D) -> bool:
	if enemy.has_method("is_attacking"):
		return bool(enemy.call("is_attacking"))
	var state := int(enemy.get("state"))
	return state == 1 or state == 2


## 玩家正在交战的敌人：优先取玩家本段攻击实际命中的目标，其次取玩家攻击判定区旁的最近敌人。
## 仅在玩家处于攻击动作或攻击冷却未结束时生效；宠物空闲时以此为支援目标，跟着玩家下平台去打。
func _player_combat_target() -> Node2D:
	if not is_instance_valid(player):
		return null
	var attacking := bool(player.get("is_attacking"))
	var cooldown := float(player.get("attack_cooldown_remaining"))
	if not attacking and cooldown <= 0.0:
		return null
	# 玩家本段攻击命中的目标最可信（attacked_target_ids 存实例 ID，挥砍结束前不清空）
	var hit_ids_variant: Variant = player.get("attacked_target_ids")
	if hit_ids_variant is Dictionary:
		for id in hit_ids_variant:
			var enemy := instance_from_id(int(id)) as Node2D
			if enemy != null and is_instance_valid(enemy) and enemy.has_method("take_damage") and not _is_defeated(enemy):
				return enemy
	if not attacking:
		return null
	# 挥砍前摇或落空：取玩家攻击判定区附近的最近敌人，视为玩家"正要打"的目标
	var anchor := global_position
	var attack_area := player.get_node_or_null("AttackArea") as Node2D
	if attack_area != null:
		anchor = attack_area.global_position
	var closest: Node2D
	var closest_distance := 80.0
	for candidate in get_tree().get_nodes_in_group("enemies"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var enemy := candidate as Node2D
		if not enemy.has_method("take_damage") or _is_defeated(enemy):
			continue
		var distance := anchor.distance_to(enemy.global_position)
		if distance <= closest_distance:
			closest = enemy
			closest_distance = distance
	return closest


func _is_defeated(enemy: Node) -> bool:
	for property in enemy.get_property_list():
		if str(property.get("name", "")) == "hp":
			return int(enemy.get("hp")) <= 0
	return false


func _begin_attack(target: Node2D) -> void:
	_attacking = true
	_attack_target = target
	_attack_elapsed = 0.0
	_attacked_this_swing = false
	_attack_cooldown = float(_stats()["interval"])
	_play("attack", true)


func _update_attack(delta: float) -> void:
	_attack_elapsed += delta
	velocity.x = 0.0
	if not _attacked_this_swing and _attack_elapsed >= ATTACK_WINDUP:
		_attacked_this_swing = true
		if is_instance_valid(_attack_target) and not _is_defeated(_attack_target):
			var stats := _stats()
			if global_position.distance_to(_attack_target.global_position) <= float(stats["attack_range"]) + 8.0:
				_attack_target.call("take_damage", int(stats["damage"]))
	if _attack_elapsed >= ATTACK_ANIMATION_TIME:
		_attacking = false
		_attack_target = null
		_update_locomotion_animation()


func _update_locomotion_animation() -> void:
	if _attacking or _using_skill:
		return
	# 用移动意图判定移动（速度在贴墙时会被 move_and_slide 削成 0），并用贴地缓冲代替 is_on_floor()。
	var moving_now := _moving or absf(velocity.x) > 5.0
	var airborne := _floor_grace <= 0.0
	var want := "move" if moving_now or airborne else "idle"
	if _sprite.animation == _anim_name(want):
		return
	if _anim_switch_lock > 0.0:
		return
	_anim_switch_lock = ANIM_SWITCH_INTERVAL
	_play(want)


func _anim_name(animation_name: String) -> String:
	return "%s_%d" % [animation_name, _stage]


func _play(animation_name: String, restart := false) -> void:
	if _sprite == null or _sprite.sprite_frames == null:
		return
	var full_name := _anim_name(animation_name)
	if not _sprite.sprite_frames.has_animation(full_name):
		full_name = animation_name
	if _sprite.animation == full_name and not restart:
		return
	var source_height := 110.0
	match animation_name:
		"attack": source_height = 116.0
		"skill": source_height = 130.0
		"evolution": source_height = 145.0
	# 让帧内最低不透明像素（脚下草丛）对齐碰撞体底边，按阶段取对应的透明留白。
	var gaps: Array = ANIM_BOTTOM_GAP.get(animation_name, [])
	var bottom_gap := float(gaps[clampi(_stage - 1, 0, gaps.size() - 1)]) if not gaps.is_empty() else 0.0
	_sprite.position.y = (-source_height * 0.5 + bottom_gap) * _sprite.scale.y
	_sprite.play(full_name)


func _make_sprite_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	var all_regions := _stage_regions()
	for stage in [1, 2, 3]:
		var stage_rows: Dictionary = all_regions[stage]
		for animation_name in stage_rows:
			var row: Dictionary = stage_rows[animation_name]
			_add_animation(frames, "%s_%d" % [animation_name, stage], row["regions"], float(row["fps"]), bool(row["loop"]))
	return frames


## 三个阶段各动作的切图区域，数据与灵宠设定表“三阶段的切图区域（实测）”一致。
func _stage_regions() -> Dictionary:
	return {
		1: {
			"idle": {
				"regions": [Rect2i(20, 145, 96, 110), Rect2i(115, 145, 96, 110), Rect2i(210, 145, 96, 110), Rect2i(305, 145, 96, 110)],
				"fps": 5.0, "loop": true,
			},
			"move": {
				"regions": [Rect2i(18, 310, 72, 110), Rect2i(87, 310, 82, 110), Rect2i(163, 310, 70, 110), Rect2i(220, 310, 82, 110), Rect2i(290, 310, 72, 110), Rect2i(345, 310, 82, 110), Rect2i(410, 310, 78, 110)],
				"fps": 10.0, "loop": true,
			},
			"attack": {
				"regions": [Rect2i(20, 470, 102, 116), Rect2i(121, 470, 102, 116), Rect2i(220, 470, 104, 116), Rect2i(321, 470, 104, 116)],
				"fps": 10.0, "loop": false,
			},
			"skill": {
				"regions": [Rect2i(18, 640, 104, 130), Rect2i(121, 640, 104, 130), Rect2i(222, 640, 108, 130), Rect2i(325, 640, 108, 130)],
				"fps": 8.0, "loop": false,
			},
			"evolution": {
				"regions": [Rect2i(18, 815, 116, 145), Rect2i(130, 815, 116, 145), Rect2i(245, 815, 116, 145), Rect2i(354, 815, 116, 145)],
				"fps": 8.0, "loop": true,
			},
		},
		2: {
			"idle": {
				"regions": [Rect2i(538, 145, 77, 110), Rect2i(632, 145, 77, 110), Rect2i(724, 145, 79, 110), Rect2i(822, 145, 82, 110)],
				"fps": 5.0, "loop": true,
			},
			"move": {
				"regions": [Rect2i(532, 310, 73, 110), Rect2i(603, 310, 70, 110), Rect2i(672, 310, 78, 110), Rect2i(749, 310, 77, 110), Rect2i(825, 310, 75, 110), Rect2i(899, 310, 78, 110)],
				"fps": 10.0, "loop": true,
			},
			"attack": {
				"regions": [Rect2i(532, 470, 113, 116), Rect2i(649, 470, 106, 116), Rect2i(762, 470, 104, 116), Rect2i(868, 470, 106, 116)],
				"fps": 10.0, "loop": false,
			},
			"skill": {
				"regions": [Rect2i(530, 640, 105, 130), Rect2i(645, 640, 103, 130), Rect2i(759, 640, 104, 130), Rect2i(872, 640, 107, 130)],
				"fps": 8.0, "loop": false,
			},
			"evolution": {
				"regions": [Rect2i(533, 815, 112, 145), Rect2i(651, 815, 114, 145), Rect2i(769, 815, 111, 145), Rect2i(885, 815, 114, 145)],
				"fps": 8.0, "loop": true,
			},
		},
		3: {
			"idle": {
				"regions": [Rect2i(1045, 145, 89, 110), Rect2i(1143, 145, 85, 110), Rect2i(1233, 145, 90, 110), Rect2i(1329, 145, 90, 110)],
				"fps": 5.0, "loop": true,
			},
			"move": {
				"regions": [Rect2i(1040, 310, 60, 110), Rect2i(1100, 310, 73, 110), Rect2i(1173, 310, 64, 110), Rect2i(1236, 310, 65, 110), Rect2i(1301, 310, 75, 110), Rect2i(1376, 310, 68, 110), Rect2i(1444, 310, 74, 110)],
				"fps": 10.0, "loop": true,
			},
			"attack": {
				"regions": [Rect2i(1038, 470, 111, 116), Rect2i(1154, 470, 113, 116), Rect2i(1275, 470, 113, 116), Rect2i(1395, 470, 115, 116)],
				"fps": 10.0, "loop": false,
			},
			"skill": {
				"regions": [Rect2i(1039, 640, 106, 130), Rect2i(1158, 640, 109, 130), Rect2i(1281, 640, 107, 130), Rect2i(1405, 640, 111, 130)],
				"fps": 8.0, "loop": false,
			},
			"evolution": {
				"regions": [Rect2i(1043, 815, 120, 145), Rect2i(1161, 815, 120, 145), Rect2i(1279, 815, 120, 145), Rect2i(1397, 815, 120, 145)],
				"fps": 8.0, "loop": true,
			},
		},
	}


func _add_animation(frames: SpriteFrames, animation_name: String, regions: Array, fps: float, loop: bool) -> void:
	frames.add_animation(animation_name)
	frames.set_animation_speed(animation_name, fps)
	frames.set_animation_loop(animation_name, loop)
	for region in regions:
		var atlas := AtlasTexture.new()
		atlas.atlas = SHEET
		atlas.region = Rect2(Vector2(region.position), Vector2(region.size))
		frames.add_frame(animation_name, atlas)
