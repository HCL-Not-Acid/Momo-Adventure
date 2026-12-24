extends CharacterBody2D
class_name MossPlayer2
## 玩家 2 操控的苔藓团子：独立移动、二段跳、根缚、荆棘爆发与生命/精力。

signal health_changed(current: int, maximum: int)
signal stamina_changed(current: int, maximum: int)
signal notice_requested(message: String)
signal rainbow_effect_acquired(effect: StringName)
signal died

const CoopMotion := preload("res://scenes/player/coop_motion.gd")
const PickupInteraction := preload("res://scenes/player/pickup_interaction.gd")
const JumpPuff := preload("res://scenes/player/jump_puff.gd")
const PickupFeedback := preload("res://scenes/ui/pickup_feedback.gd")
const PREBUILT_SPRITE_FRAMES := preload("res://scenes/pets/moss_player2_frames.tres")
const COOP_VERTICAL_VIEW_MARGIN := 120.0
const MAX_STAMINA := 100
const PET_BUFF_DURATION := 20.0
const SPLASH_RADIUS := 90.0
const SPLASH_DAMAGE := 5
const PET_BOLT := preload("res://scenes/pets/firefox_projectile.tscn")
const SPLASH_TEXTURE := preload("res://assets/sprites/enemies/pet_splash_impact.png")
const STAMINA_REGEN_AMOUNT := 20
const STAMINA_REGEN_INTERVAL := 10.0
const RUN_STEP_INTERVAL := 0.30   # 平缓跑步声的触发间隔（略短于单段 0.34s 音效，衔接不断档）
const MAX_HEALTH_BY_STAGE: Array[int] = [120, 135, 150]
const ATTACK_DAMAGE := 10
const ATTACK_RANGE := 140.0
const ATTACK_INTERVAL := 0.55
const ROOT_DURATION := 1.0
const SKILL_DAMAGE := 18
const SKILL_RADIUS := 80.0
const SKILL_COST := 30
const SKILL_COOLDOWN := 6.0
const ATTACK_HIT_DELAY := 0.15
const VOLLEY_SHOT_DELAY := 0.08
const ATTACK_LOCK_TIME := 0.28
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
var _pickup_pending := false
var facing := 1
var dead := false
var volley_remaining := 0.0
var _splash_color := Color(0.62, 1.0, 0.39)
var splash_remaining := 0.0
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


var _hurt_sfx := "pet_moss_hurt"
var _death_sfx := "pet_moss_death"
var _run_step_sfx := ""
var _run_step_timer := 0.0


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
	_sprite.sprite_frames = _get_sprite_frames()
	_animation_metrics = _sprite.sprite_frames.get_meta("animation_metrics", {})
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
	if _pickup_pending:
		_pickup_pending = false
		_try_pickup_nearby()
		if get_tree().paused:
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
	if not is_zero_approx(horizontal):
		facing = 1 if horizontal > 0.0 else -1
		_sprite.flip_h = facing < 0
	var movement_locked := _is_movement_locked()
	velocity.x = 0.0 if movement_locked else horizontal * MOVE_SPEED
	_apply_gravity(delta)
	if is_on_floor():
		jumps_used = 0
	if Input.is_action_just_pressed("p2_jump") and jumps_used < 2 and not movement_locked:
		var next_jump_speed := JUMP_SPEED if jumps_used == 0 else DOUBLE_JUMP_SPEED
		var jump_would_split := is_instance_valid(player) and _would_jump_exceed_coop_gap(next_jump_speed)
		if not jump_would_split:
			velocity.y = next_jump_speed
			jumps_used += 1
			if jumps_used == 2:
				var tint := Color("ffc78c") if get_scene_file_path().ends_with("/firefox_player2.tscn") else Color("bde99d")
				JumpPuff.spawn(self, Vector2.ZERO, tint)
	_update_attack_hit(delta)
	velocity.x = CoopMotion.limit_x(self, player, velocity.x, delta)
	move_and_slide()
	_update_locomotion_animation(horizontal)
	# 平缓的跑步声按固定间隔触发，不绑动画帧，避免一顿一顿的节奏
	if _run_step_sfx != "" and is_on_floor() and not is_zero_approx(horizontal) and _action_lock <= 0.1:
		_run_step_timer -= delta
		if _run_step_timer <= 0.0:
			SfxManager.play(_run_step_sfx, global_position, randf_range(0.96, 1.04), -26.0)
			_run_step_timer = RUN_STEP_INTERVAL
	else:
		_run_step_timer = minf(_run_step_timer, 0.06)


func _is_movement_locked() -> bool:
	return _action_lock > 0.0


func _input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if key_event.is_action_pressed("p2_pickup"):
		_pickup_pending = true
	elif key_event.is_action_pressed("p2_attack"):
		_try_attack()
	elif key_event.is_action_pressed("p2_skill"):
		_try_skill()


func _update_timers(delta: float) -> void:
	volley_remaining = maxf(0.0, volley_remaining - delta)
	splash_remaining = maxf(0.0, splash_remaining - delta)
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


func _would_jump_exceed_coop_gap(jump_velocity: float) -> bool:
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return false
	var visible_height := get_viewport_rect().size.y / maxf(absf(camera.zoom.y), 0.001)
	var max_gap := maxf(120.0, visible_height - COOP_VERTICAL_VIEW_MARGIN)
	var gap := global_position.y - player.global_position.y
	if gap >= 0.0:
		return false
	var jump_height := pow(absf(jump_velocity), 2.0) / (2.0 * GRAVITY)
	return absf(gap) + jump_height > max_gap




func _try_attack() -> void:
	if _action_lock > 0.0 or _attack_cooldown > 0.0 or _evolving:
		return
	_attack_cooldown = ATTACK_INTERVAL
	_action_lock = ATTACK_LOCK_TIME
	_attack_hit_elapsed = 0.0
	_attack_hit_pending = true
	_play("attack", true)
	SfxManager.play("moss_root_attack", global_position, 1.0, -4.0)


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
	SfxManager.play("moss_thorn_burst", global_position, 1.0, -3.0)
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
	# 去掉第 8 层（清怪闸门等只挡路的隐形墙）与第 5 层（Boss 身体专用层），
	# 避免玩家2贴身攻击 Boss 时被 Boss 自身身体或闸门误判成被遮挡
	query.collision_mask = collision_mask & ~(1 << 7) & ~(1 << 4)
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	if is_instance_valid(player) and player is PhysicsBody2D:
		query.exclude.append((player as PhysicsBody2D).get_rid())
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()


func _apply_root(enemy: Node2D) -> void:
	# 定身由敌人自己限制移动，使重力和地形碰撞继续运行。
	if is_instance_valid(enemy) and enemy.has_method("apply_root"):
		enemy.call("apply_root", ROOT_DURATION)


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
	PickupInteraction.collect(self, global_position, true)


func receive_pickup(item_id: String, amount: int, _pickup_position: Vector2 = Vector2.ZERO) -> bool:
	if dead or amount <= 0:
		return false
	if item_id == "rainbow_potion":
		if randi_range(0, 1) == 0:
			volley_remaining = PET_BUFF_DURATION
			notice_requested.emit("玩家 2 获得余火连发")
			rainbow_effect_acquired.emit(&"pet_volley")
		else:
			splash_remaining = PET_BUFF_DURATION
			notice_requested.emit("玩家 2 获得一锅端")
			rainbow_effect_acquired.emit(&"pet_splash")
		return true
	if item_id == "health_potion":
		var restored := heal(30 * amount)
		PickupFeedback.potion(self, restored)
		return restored > 0
	if item_id == "xp_shard":
		return is_instance_valid(player) and player.has_method("receive_pickup") \
			and bool(player.call("receive_pickup", item_id, amount))
	# 金币库存仍由玩家 1 管理。
	if is_instance_valid(player) and player.has_method("receive_pickup"):
		if item_id == "coin":
			return bool(player.call("receive_pickup", item_id, amount))
	return false


func has_volley() -> bool:
	return volley_remaining > 0.0


func fire_pet_bolts(shot_facing: int, muzzle: Vector2, moss: bool, angles: Array[float]) -> void:
	var host := get_tree().current_scene
	if host == null:
		host = get_parent()
	# 同轮三枚弹共享直击记录，独立爆发的溅射不占用直击名额。
	var hits: Dictionary = {}
	for i in range(angles.size()):
		var delay := float(i) * VOLLEY_SHOT_DELAY
		if delay <= 0.0:
			_spawn_pet_bolt(host, shot_facing, muzzle, moss, float(angles[i]), hits)
		else:
			var timer := get_tree().create_timer(delay, false) # 暂停时连发也一起暂停
			timer.timeout.connect(_spawn_pet_bolt.bind(host, shot_facing, muzzle, moss, float(angles[i]), hits))


func _spawn_pet_bolt(host: Node, shot_facing: int, muzzle: Vector2, moss: bool, angle: float, hits: Dictionary) -> void:
	if not is_instance_valid(host) or dead:
		return
	var bolt := PET_BOLT.instantiate() as Node2D
	bolt.set("direction", shot_facing)
	bolt.set("angle", angle)
	bolt.set("moss_seed", moss)
	bolt.set("launch_origin", global_position + Vector2(0, muzzle.y))
	bolt.set("hit_handler", _resolve_pet_bolt.bind(hits))
	host.add_child(bolt)
	bolt.global_position = global_position + Vector2(muzzle.x * shot_facing, muzzle.y)


func _resolve_pet_bolt(enemy: Node2D, damage: int, hits: Dictionary) -> void:
	if _is_defeated(enemy) or hits.has(enemy.get_instance_id()):
		return
	hits[enemy.get_instance_id()] = true
	deal_pet_hit(enemy, damage)


func deal_pet_hit(enemy: Node2D, damage: int) -> void:
	var center := enemy.global_position
	# 首领有受击间隔，中心加伤须与直击一起送达。
	var splash := not dead and splash_remaining > 0.0
	var hp_before: Variant = enemy.get("hp")
	enemy.call("take_damage", damage + (SPLASH_DAMAGE if splash else 0))
	if not splash:
		return
	# 无敌期或转阶段拒绝了直击时不触发爆发。
	if is_instance_valid(enemy) and hp_before != null and enemy.get("hp") == hp_before:
		return
	for candidate in get_tree().get_nodes_in_group("attack_targets"):
		var target := candidate as Node2D
		if target != null and target != enemy and not target.is_queued_for_deletion() and target.has_method("take_damage") \
				and not _is_defeated(target) and center.distance_squared_to(target.global_position) <= SPLASH_RADIUS * SPLASH_RADIUS:
			target.call("take_damage", SPLASH_DAMAGE)
	var frames := SpriteFrames.new()
	frames.set_animation_speed("default", 20.0)
	frames.set_animation_loop("default", false)
	for i in range(4):
		var frame := AtlasTexture.new()
		frame.atlas = SPLASH_TEXTURE
		frame.region = Rect2(i * 96, 0, 96, 96)
		frames.add_frame("default", frame)
	var effect := AnimatedSprite2D.new()
	effect.name = "PetSplashImpact"
	effect.sprite_frames = frames
	effect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	effect.modulate = _splash_color
	effect.scale = Vector2(2.0, 2.0)
	effect.z_index = 4
	effect.animation_finished.connect(effect.queue_free)
	var host := get_tree().current_scene
	if host == null:
		host = get_parent()
	host.add_child(effect)
	effect.global_position = center
	effect.play("default")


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
		SfxManager.play(_death_sfx, global_position, 1.0, -3.0)
		_on_defeated()
	else:
		SfxManager.play(_hurt_sfx, global_position, randf_range(0.96, 1.04), -5.0)
	return true


func _on_defeated() -> void:
	died.emit()


func heal(amount: int) -> int:
	if dead or amount <= 0:
		return 0
	var previous := health
	health = mini(max_health, health + amount)
	if health != previous:
		SfxManager.play("pet_heal", global_position, 1.0, -6.0)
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


func _get_sprite_frames() -> SpriteFrames:
	return PREBUILT_SPRITE_FRAMES
