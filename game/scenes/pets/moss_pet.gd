extends CharacterBody2D
## 苔藓灵宠首版：独立受重力与地面碰撞影响，跟随、越障、近战攻击与Q技能。
## 索敌规则：优先攻击正在攻击的敌人；宠物空闲而玩家正在攻击时，跟随玩家去打玩家攻击的目标。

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
const ANIMATION_FRAME_COUNTS := [
	{"idle": 4, "move": 7, "attack": 4, "skill": 4, "evolution": 4},
	{"idle": 4, "move": 6, "attack": 4, "skill": 4, "evolution": 4},
	{"idle": 4, "move": 7, "attack": 4, "skill": 4, "evolution": 4},
]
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
var _animation_metrics: Dictionary = {}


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
	# 各动画源图画布大小不同；按源图最底部的不透明像素校准脚底，保持贴地。
	var metrics: Dictionary = _animation_metrics.get(full_name, {})
	if not metrics.is_empty():
		_sprite.position.y = (float(metrics["height"]) * 0.5 - float(metrics["bottom_y"])) * _sprite.scale.y
	_sprite.play(full_name)


func _make_sprite_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	for stage in range(1, 4):
		var stage_counts: Dictionary = ANIMATION_FRAME_COUNTS[stage - 1]
		for animation_name in ["idle", "move", "attack", "skill", "evolution"]:
			var source_name := _animation_asset_name(animation_name)
			var path := "res://assets/sprites/enemies/mossbud_stage%d_%s.png" % [stage, source_name]
			var source_image := Image.new()
			var load_error := source_image.load(path)
			if load_error != OK:
				push_error("无法载入苔藓灵宠动画素材：" + path)
				continue
			var fps := 5.0
			var loop := true
			match animation_name:
				"move": fps = 10.0
				"attack":
					fps = 10.0
					loop = false
				"skill":
					fps = 8.0
					loop = false
				"evolution": fps = 8.0
			_add_animation_from_image(
				frames,
				"%s_%d" % [animation_name, stage],
				source_image,
				int(stage_counts[animation_name]),
				fps,
				loop
			)
	return frames


func _animation_asset_name(animation_name: String) -> String:
	match animation_name:
		"move": return "walk"
		"evolution": return "evolve"
		_: return animation_name


## 从独立动作图中按帧数自动找横向低谷切帧，并将帧居中补齐到统一宽度。
func _add_animation_from_image(
	frames: SpriteFrames,
	animation_name: String,
	image: Image,
	frame_count: int,
	fps: float,
	loop: bool
) -> void:
	var image_width := image.get_width()
	var image_height := image.get_height()
	image.convert(Image.FORMAT_RGBA8)
	var pixels := image.get_data()
	var column_alpha := PackedInt32Array()
	column_alpha.resize(image_width)
	var left := image_width
	var right := -1
	var bottom_y := -1
	for y in range(image_height):
		for x in range(image_width):
			var alpha_index := (y * image_width + x) * 4 + 3
			if pixels[alpha_index] > 2:
				column_alpha[x] += 1
				left = mini(left, x)
				right = maxi(right, x)
				bottom_y = maxi(bottom_y, y)
	if right < left or bottom_y < 0:
		push_error("苔藓灵宠动画图没有不透明像素：" + animation_name)
		return

	var cuts := PackedInt32Array([left])
	var occupied_width := right + 1 - left
	var pitch := float(occupied_width) / float(frame_count)
	for frame_index in range(1, frame_count):
		var target := roundi(float(left) + pitch * float(frame_index))
		var radius := maxi(2, roundi(pitch * 0.22))
		var lo := maxi(cuts[cuts.size() - 1] + 1, target - radius)
		var hi := mini(right, target + radius)
		var best_cut := target
		var lowest_alpha := 2147483647
		for candidate in range(lo, hi + 1):
			if column_alpha[candidate] < lowest_alpha:
				lowest_alpha = column_alpha[candidate]
				best_cut = candidate
		cuts.append(best_cut)
	cuts.append(right + 1)

	var max_frame_width := 1
	for frame_index in range(frame_count):
		max_frame_width = maxi(max_frame_width, cuts[frame_index + 1] - cuts[frame_index])
	frames.add_animation(animation_name)
	frames.set_animation_speed(animation_name, fps)
	frames.set_animation_loop(animation_name, loop)
	_animation_metrics[animation_name] = {"height": image_height, "bottom_y": bottom_y}
	for frame_index in range(frame_count):
		var frame_width := cuts[frame_index + 1] - cuts[frame_index]
		var frame_image := Image.create(max_frame_width, image_height, false, Image.FORMAT_RGBA8)
		frame_image.fill(Color.TRANSPARENT)
		var destination_x := floori(float(max_frame_width - frame_width) * 0.5)
		frame_image.blit_rect(
			image,
			Rect2i(cuts[frame_index], 0, frame_width, image_height),
			Vector2i(destination_x, 0)
		)
		frames.add_frame(animation_name, ImageTexture.create_from_image(frame_image))
