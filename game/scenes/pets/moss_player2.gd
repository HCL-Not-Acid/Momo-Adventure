extends CharacterBody2D
class_name MossPlayer2
## 玩家 2 操控的苔藓团子：独立移动、二段跳、根缚、荆棘爆发与生命/精力。

signal health_changed(current: int, maximum: int)
signal stamina_changed(current: int, maximum: int)
signal notice_requested(message: String)
signal died

const ANIMATION_FRAME_COUNTS := [
	{"idle": 4, "move": 7, "attack": 4, "skill": 4, "evolution": 4},
	{"idle": 4, "move": 6, "attack": 4, "skill": 4, "evolution": 4},
	{"idle": 4, "move": 7, "attack": 4, "skill": 4, "evolution": 4},
]
const MAX_STAMINA := 100
const STAMINA_REGEN_AMOUNT := 20
const STAMINA_REGEN_INTERVAL := 10.0
const MAX_HEALTH_BY_STAGE: Array[int] = [120, 135, 150]
const ATTACK_DAMAGE := 10
const ATTACK_RANGE := 140.0
const ATTACK_INTERVAL := 1.0
const ROOT_DURATION := 1.0
const SKILL_DAMAGE := 18
const SKILL_RADIUS := 80.0
const SKILL_COST := 30
const SKILL_COOLDOWN := 6.0
const ATTACK_HIT_DELAY := 0.12
const ATTACK_LOCK_TIME := 0.4
const SKILL_LOCK_TIME := 0.5
const HURT_INVULNERABILITY := 0.8
const GRAVITY := 980.0
const MAX_FALL_SPEED := 600.0
const MOVE_SPEED := 180.0
const JUMP_SPEED := -360.0
const DOUBLE_JUMP_SPEED := -390.0
const XP_REQUIRED: Array[int] = [200, 500]

var player: Node2D # 玩家 1 引用；玩家 2 的阶段经验由 PetManager 单独记录
var health := 120
var max_health := 120
var stamina := MAX_STAMINA
var stage := 1
var pet_exp := 0
var jumps_used := 0
var facing := 1
var dead := false
var hurt_invulnerability_remaining := 0.0
var _attack_cooldown := 0.0
var _skill_cooldown := 0.0
var _stamina_regen_elapsed := 0.0
var _action_lock := 0.0
var _attack_hit_pending := false
var _attack_hit_elapsed := 0.0
var _evolving := false
var _evolve_elapsed := 0.0
var _next_stage := 1
var _sprite: AnimatedSprite2D
var _attack_area: Area2D
var _exp_bar: ProgressBar
var _health_bar: ProgressBar
var _stamina_bar: ProgressBar
var _animation_metrics: Dictionary = {}


func _ready() -> void:
	add_to_group("players")
	add_to_group("player_two")
	if is_instance_valid(player) and player is PhysicsBody2D:
		add_collision_exception_with(player as PhysicsBody2D)
	max_health = MAX_HEALTH_BY_STAGE[stage - 1]
	health = max_health
	_sprite = AnimatedSprite2D.new()
	_sprite.name = "Sprite"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2(0.34, 0.34)
	add_child(_sprite)
	_sprite.sprite_frames = _make_sprite_frames()
	_play("idle", true)
	_attack_area = Area2D.new()
	_attack_area.name = "AttackArea"
	_attack_area.collision_layer = 0
	_attack_area.collision_mask = 4
	_attack_area.monitoring = false
	_attack_area.monitorable = false
	add_child(_attack_area)
	var attack_shape := CollisionShape2D.new()
	var capsule := CapsuleShape2D.new()
	capsule.radius = 12.0
	capsule.height = 34.0
	attack_shape.shape = capsule
	_attack_area.add_child(attack_shape)
	_health_bar = _make_bar("HealthBar", Vector2(-20.0, -37.0), Color(0.85, 0.2, 0.2, 1.0))
	_stamina_bar = _make_bar("StaminaBar", Vector2(-20.0, -30.0), Color(0.25, 0.75, 0.3, 1.0))
	_exp_bar = ProgressBar.new()
	_exp_bar.name = "ExpBar"
	_exp_bar.show_percentage = false
	_exp_bar.position = Vector2(-20.0, -44.0)
	_exp_bar.size = Vector2(40.0, 5.0)
	_exp_bar.z_index = 5
	add_child(_exp_bar)
	health_changed.emit(health, max_health)
	stamina_changed.emit(stamina, MAX_STAMINA)
	_update_resource_bars()
	_update_exp_bar()


func _physics_process(delta: float) -> void:
	if dead:
		return
	_update_timers(delta)
	if _evolving:
		_evolve_elapsed += delta
		_apply_gravity(delta)
		move_and_slide()
		if _evolve_elapsed >= 3.0:
			_evolving = false
			stage = _next_stage
			max_health = MAX_HEALTH_BY_STAGE[stage - 1]
			health = mini(health, max_health)
			health_changed.emit(health, max_health)
			_update_resource_bars()
			_play("idle", true)
		return

	var horizontal := Input.get_axis("p2_left", "p2_right")
	if is_instance_valid(player):
		var view_width := get_viewport_rect().size.x
		var active_camera := get_viewport().get_camera_2d()
		if active_camera != null:
			view_width /= active_camera.zoom.x
		var max_gap := maxf(160.0, view_width - 64.0)
		var player_gap := global_position.x - player.global_position.x
		if player_gap > max_gap and horizontal > 0.0:
			horizontal = 0.0
		elif player_gap < -max_gap and horizontal < 0.0:
			horizontal = 0.0
	if not is_zero_approx(horizontal):
		facing = 1 if horizontal > 0.0 else -1
		_sprite.flip_h = facing < 0
	velocity.x = horizontal * MOVE_SPEED if _action_lock <= 0.0 else 0.0
	_apply_gravity(delta)
	if is_on_floor():
		jumps_used = 0
	if Input.is_action_just_pressed("p2_jump") and jumps_used < 2 and _action_lock <= 0.0:
		velocity.y = JUMP_SPEED if jumps_used == 0 else DOUBLE_JUMP_SPEED
		jumps_used += 1
	_update_attack_hit(delta)
	move_and_slide()
	_update_locomotion_animation(horizontal)


func _input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	# 直接识别数字小键盘实体按键，同时保留 InputMap 动作，避免不同键盘布局
	# 或 Godot 对 NumLock 状态的映射差异导致拾取/攻击输入丢失。
	var pickup_pressed := key_event.is_action_pressed("p2_pickup") \
			or key_event.keycode == KEY_KP_4 or key_event.physical_keycode == KEY_KP_4
	var attack_pressed := key_event.is_action_pressed("p2_attack") \
			or key_event.keycode == KEY_KP_5 or key_event.physical_keycode == KEY_KP_5
	var skill_pressed := key_event.is_action_pressed("p2_skill") \
			or key_event.keycode == KEY_KP_6 or key_event.physical_keycode == KEY_KP_6
	if pickup_pressed:
		_try_pickup_nearby()
	elif attack_pressed:
		_try_attack()
	elif skill_pressed:
		_try_skill()


func _update_timers(delta: float) -> void:
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_skill_cooldown = maxf(0.0, _skill_cooldown - delta)
	_action_lock = maxf(0.0, _action_lock - delta)
	hurt_invulnerability_remaining = maxf(0.0, hurt_invulnerability_remaining - delta)
	_stamina_regen_elapsed += delta
	while _stamina_regen_elapsed >= STAMINA_REGEN_INTERVAL:
		_stamina_regen_elapsed -= STAMINA_REGEN_INTERVAL
		_set_stamina(stamina + STAMINA_REGEN_AMOUNT)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + GRAVITY * delta, MAX_FALL_SPEED)
	else:
		velocity.y = 0.0


func _try_attack() -> void:
	if _action_lock > 0.0 or _attack_cooldown > 0.0 or _evolving:
		return
	_attack_cooldown = ATTACK_INTERVAL
	_action_lock = ATTACK_LOCK_TIME
	_attack_hit_elapsed = 0.0
	_attack_hit_pending = true
	_play("attack", true)


func _update_attack_hit(delta: float) -> void:
	if not _attack_hit_pending:
		return
	_attack_hit_elapsed += delta
	if _attack_hit_elapsed < ATTACK_HIT_DELAY:
		return
	_attack_hit_pending = false
	var target := _nearest_enemy_in_front(ATTACK_RANGE, 56.0)
	if target == null:
		return
	if target.has_method("take_damage"):
		target.call("take_damage", ATTACK_DAMAGE)
	_apply_root(target)


func _try_skill() -> void:
	if _action_lock > 0.0 or _evolving:
		return
	if _skill_cooldown > 0.0:
		notice_requested.emit("荆棘爆发冷却中")
		return
	if stamina < SKILL_COST:
		notice_requested.emit("苔藓精力不足")
		return
	_set_stamina(stamina - SKILL_COST)
	_skill_cooldown = SKILL_COOLDOWN
	_action_lock = SKILL_LOCK_TIME
	_play("skill", true)
	for candidate in get_tree().get_nodes_in_group("enemies"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var enemy := candidate as Node2D
		if not enemy.has_method("take_damage") or _is_defeated(enemy):
			continue
		if global_position.distance_to(enemy.global_position) > SKILL_RADIUS or _is_attack_blocked(enemy):
			continue
		enemy.call("take_damage", SKILL_DAMAGE)
		_apply_knockback(enemy, 90.0)


func _nearest_enemy_in_front(reach: float, vertical_tolerance: float) -> Node2D:
	var nearest: Node2D
	var nearest_distance := reach + 1.0
	for candidate in get_tree().get_nodes_in_group("enemies"):
		if not candidate is Node2D or not is_instance_valid(candidate):
			continue
		var enemy := candidate as Node2D
		if not enemy.has_method("take_damage") or _is_defeated(enemy):
			continue
		var offset := enemy.global_position - global_position
		if signf(offset.x) != float(facing) or absf(offset.y) > vertical_tolerance or _is_attack_blocked(enemy):
			continue
		if absf(offset.x) <= nearest_distance:
			nearest = enemy
			nearest_distance = absf(offset.x)
	return nearest


func _is_attack_blocked(target: Node2D) -> bool:
	# 根节点贴在脚底，射线从脚底发出会擦到地面；从碰撞体中心发射以避免
	# 地面把同层敌人误判为被遮挡。
	var ray_origin := global_position + Vector2(0.0, -10.0)
	var query := PhysicsRayQueryParameters2D.create(ray_origin, target.global_position)
	query.collision_mask = collision_mask
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	if is_instance_valid(player) and player is PhysicsBody2D:
		query.exclude.append((player as PhysicsBody2D).get_rid())
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()


func _apply_root(enemy: Node2D) -> void:
	# 优先调用敌人的原生控制效果接口；未提供接口时短暂停止其物理行为。
	if enemy.has_method("apply_root"):
		enemy.call("apply_root", ROOT_DURATION)
		return
	if enemy.is_in_group("bosses") or enemy.is_in_group("boss"):
		return
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = ROOT_DURATION
	enemy.add_child(timer)
	var was_processing := enemy.is_physics_processing()
	enemy.set_physics_process(false)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(enemy) and was_processing:
			enemy.set_physics_process(true)
		if is_instance_valid(timer):
			timer.queue_free()
	)
	timer.start()


func _apply_knockback(enemy: Node2D, force: float) -> void:
	if enemy is CharacterBody2D:
		var body := enemy as CharacterBody2D
		var direction := signf(enemy.global_position.x - global_position.x)
		if direction == 0.0:
			direction = float(facing)
		body.velocity.x = direction * force


func _is_defeated(enemy: Node) -> bool:
	for property in enemy.get_property_list():
		if str(property.get("name", "")) == "hp":
			return int(enemy.get("hp")) <= 0
	return false


func _try_pickup_nearby() -> void:
	var nearest: Node2D
	var nearest_distance := 48.0
	for candidate in get_tree().get_nodes_in_group("pickups"):
		if not candidate is Node2D or str(candidate.get("item_id")) == "pet_moss_egg":
			continue
		var distance := global_position.distance_to(candidate.global_position)
		if distance <= nearest_distance:
			nearest = candidate
			nearest_distance = distance
	if is_instance_valid(nearest) and nearest.has_method("try_pickup"):
		nearest.call("try_pickup", self)


func receive_pickup(item_id: String, amount: int, _pickup_position: Vector2 = Vector2.ZERO) -> bool:
	if dead or amount <= 0:
		return false
	if item_id == "health_potion":
		var previous := health
		health = mini(max_health, health + 30 * amount)
		if health == previous:
			return false
		health_changed.emit(health, max_health)
		return true
	if item_id == "xp_shard":
		if not is_instance_valid(player):
			return false
		var manager := player.get_node_or_null("PetManager")
		if manager == null or not manager.has_method("add_pet_exp") or not manager.has_method("get_exp_info"):
			return false
		var info: Dictionary = manager.call("get_exp_info")
		if bool(info.get("maxed", false)):
			notice_requested.emit("苔藓已满级")
			return true
		manager.call("add_pet_exp", 20 * amount)
		notice_requested.emit("玩家 2 经验 +%d" % (20 * amount))
		return true
	# 金币库存仍由玩家 1 管理；经验瓶不会转交给玩家 1。
	if is_instance_valid(player) and player.has_method("receive_pickup"):
		if item_id == "coin":
			return bool(player.call("receive_pickup", item_id, amount))
	return false


func take_damage(amount: int) -> bool:
	if dead or hurt_invulnerability_remaining > 0.0 or amount <= 0:
		return false
	health = maxi(0, health - amount)
	hurt_invulnerability_remaining = HURT_INVULNERABILITY
	_attack_hit_pending = false
	_action_lock = 0.25
	_sprite.modulate = Color(1.0, 0.55, 0.55, 1.0)
	var blink := create_tween()
	blink.tween_property(_sprite, "modulate", Color.WHITE, 0.18)
	health_changed.emit(health, max_health)
	_update_resource_bars()
	if health <= 0:
		dead = true
		died.emit()
	return true


func heal(amount: int) -> int:
	if dead or amount <= 0:
		return 0
	var previous := health
	health = mini(max_health, health + amount)
	if health != previous:
		health_changed.emit(health, max_health)
		_update_resource_bars()
	return health - previous


func set_exp(current: int, required: int, maxed: bool) -> void:
	if maxed or required <= 0:
		_exp_bar.max_value = 1.0
		_exp_bar.value = 1.0
	else:
		_exp_bar.max_value = float(required)
		_exp_bar.value = float(current)


func add_pet_exp(amount: int) -> void:
	if amount <= 0 or stage >= 3:
		return
	pet_exp += amount
	if pet_exp >= XP_REQUIRED[stage - 1]:
		pet_exp = 0
		play_evolution(stage + 1)
	_update_exp_bar()


func _update_exp_bar() -> void:
	var maxed := stage >= 3
	set_exp(pet_exp, 0 if maxed else XP_REQUIRED[stage - 1], maxed)


func play_evolution(next_stage: int) -> void:
	_evolving = true
	_evolve_elapsed = 0.0
	_next_stage = clampi(next_stage, 1, 3)
	_action_lock = 3.0
	velocity = Vector2.ZERO
	_play("evolution", true)


func _set_stamina(value: int) -> void:
	var next_value := clampi(value, 0, MAX_STAMINA)
	if next_value == stamina:
		return
	stamina = next_value
	stamina_changed.emit(stamina, MAX_STAMINA)
	_update_resource_bars()


func _make_bar(bar_name: String, bar_position: Vector2, tint: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = bar_name
	bar.show_percentage = false
	bar.position = bar_position
	bar.size = Vector2(40.0, 5.0)
	bar.max_value = 100.0
	bar.modulate = tint
	bar.z_index = 5
	add_child(bar)
	return bar


func _update_resource_bars() -> void:
	if _health_bar != null:
		_health_bar.max_value = max_health
		_health_bar.value = health
	if _stamina_bar != null:
		_stamina_bar.max_value = MAX_STAMINA
		_stamina_bar.value = stamina


func _update_locomotion_animation(horizontal: float) -> void:
	if _evolving:
		return
	if _attack_hit_pending or _action_lock > 0.1:
		return
	var want := "move" if not is_zero_approx(horizontal) or not is_on_floor() else "idle"
	_play(want)


func _play(animation_name: String, restart := false) -> void:
	if _sprite == null or _sprite.sprite_frames == null:
		return
	var full_name := "%s_%d" % [animation_name, stage]
	if not _sprite.sprite_frames.has_animation(full_name):
		return
	if _sprite.animation == full_name and not restart:
		return
	var metrics: Dictionary = _animation_metrics.get(full_name, {})
	if not metrics.is_empty():
		_sprite.position.y = (float(metrics["height"]) * 0.5 - float(metrics["bottom_y"])) * _sprite.scale.y
	_sprite.play(full_name)


func _make_sprite_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	for current_stage in range(1, 4):
		for animation_name: String in ["idle", "move", "attack", "skill", "evolution"]:
			var asset_name: String = animation_name
			if animation_name == "move":
				asset_name = "walk"
			elif animation_name == "evolution":
				asset_name = "evolve"
			var image := Image.new()
			var path := "res://assets/sprites/enemies/mossbud_stage%d_%s.png" % [current_stage, asset_name]
			if image.load(path) != OK:
				push_error("无法载入苔藓动画素材：" + path)
				continue
			var counts: Dictionary = ANIMATION_FRAME_COUNTS[current_stage - 1]
			var fps := 5.0
			var looping: bool = animation_name in ["idle", "move", "evolution"]
			if animation_name == "move" or animation_name == "attack":
				fps = 10.0
			elif animation_name in ["skill", "evolution"]:
				fps = 8.0
			_add_image_animation(frames, "%s_%d" % [animation_name, current_stage], image, int(counts[animation_name]), fps, looping)
	return frames


func _add_image_animation(frames: SpriteFrames, animation_name: String, image: Image, frame_count: int, fps: float, looping: bool) -> void:
	image.convert(Image.FORMAT_RGBA8)
	var pixels := image.get_data()
	var width := image.get_width()
	var height := image.get_height()
	var columns := PackedInt32Array()
	columns.resize(width)
	var left := width
	var right := -1
	var bottom := -1
	for y in range(height):
		for x in range(width):
			if pixels[(y * width + x) * 4 + 3] > 2:
				columns[x] += 1
				left = mini(left, x)
				right = maxi(right, x)
				bottom = maxi(bottom, y)
	if right < left:
		return
	var cuts := PackedInt32Array([left])
	var pitch := float(right + 1 - left) / frame_count
	for i in range(1, frame_count):
		var target := roundi(left + pitch * i)
		var radius := maxi(2, roundi(pitch * 0.22))
		var lo := maxi(cuts[-1] + 1, target - radius)
		var hi := mini(right, target + radius)
		var best := target
		var least := 2147483647
		for x in range(lo, hi + 1):
			if columns[x] < least:
				least = columns[x]
				best = x
		cuts.append(best)
	cuts.append(right + 1)
	var max_frame_width := 1
	for i in range(frame_count):
		max_frame_width = maxi(max_frame_width, cuts[i + 1] - cuts[i])
	frames.add_animation(animation_name)
	frames.set_animation_speed(animation_name, fps)
	frames.set_animation_loop(animation_name, looping)
	_animation_metrics[animation_name] = {"height": height, "bottom_y": bottom}
	for i in range(frame_count):
		var frame_width := cuts[i + 1] - cuts[i]
		var frame_image := Image.create(max_frame_width, height, false, Image.FORMAT_RGBA8)
		frame_image.fill(Color.TRANSPARENT)
		var dx := floori(float(max_frame_width - frame_width) * 0.5)
		frame_image.blit_rect(image, Rect2i(cuts[i], 0, frame_width, height), Vector2i(dx, 0))
		frames.add_frame(animation_name, ImageTexture.create_from_image(frame_image))
