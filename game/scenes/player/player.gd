extends CharacterBody2D
## Reusable Momo controller. The preview room owns the scenery and contact damage.

signal health_changed(current: int, maximum: int)
signal notice_requested(message: String)
signal died
signal inventory_changed(coins: int, xp: int, potions_used: int)

@export var move_speed := 180.0
@export var jump_speed := -300.0
@export var second_jump_speed_multiplier := 1.15
@export var gravity := 980.0
@export var max_fall_speed := 600.0
@export var climb_speed := 120.0
@export var max_health := 120
@export var visual_scale_multiplier := 1.0
@export var attack_damage := 10
@export var attack_interval := 0.5
@export var dash_distance := 80.0
@export var dash_duration := 0.25
@export var dash_invulnerability := 0.18
@export var hurt_invulnerability := 0.8

@onready var body_visual: AnimatedSprite2D = $Sprite2D
@onready var attack_area: Area2D = $AttackArea
@onready var attack_shape: CollisionShape2D = $AttackArea/CollisionShape2D
@onready var climb_detector: Area2D = $ClimbDetector
@onready var pet_manager: Node2D = $PetManager

var health: int
var coins := 0
var xp := 0
var potions_used := 0
var facing := 1
var jumps_used := 0
var is_climbing_ladder := false
var attack_cooldown_remaining := 0.0
var empty_swing_lock_remaining := 0.0
var is_attacking := false
var attacked_target_ids: Dictionary = {}
var hurt_invulnerability_remaining := 0.0
var hurt_animation_remaining := 0.0
var dash_remaining := 0.0
var dash_queued := false
var dash_invulnerability_remaining := 0.0
var dash_end_lag_remaining := 0.0
var dash_direction := 1
var dead := false


func _ready() -> void:
	add_to_group("players")
	health = max_health
	body_visual.animation_finished.connect(_on_sprite_animation_finished)
	_update_attack_position()
	body_visual.play("idle")
	health_changed.emit(health, max_health)
	inventory_changed.emit(coins, xp, potions_used)


func _physics_process(delta: float) -> void:
	if dead:
		return
	attack_cooldown_remaining = maxf(0.0, attack_cooldown_remaining - delta)
	empty_swing_lock_remaining = maxf(0.0, empty_swing_lock_remaining - delta)
	hurt_invulnerability_remaining = maxf(0.0, hurt_invulnerability_remaining - delta)
	hurt_animation_remaining = maxf(0.0, hurt_animation_remaining - delta)
	dash_invulnerability_remaining = maxf(0.0, dash_invulnerability_remaining - delta)
	dash_end_lag_remaining = maxf(0.0, dash_end_lag_remaining - delta)

	var horizontal := Input.get_axis("move_left", "move_right")
	if not is_zero_approx(horizontal):
		facing = 1 if horizontal > 0.0 else -1
		body_visual.flip_h = facing < 0
	_update_attack_position()

	var climb_axis := Input.get_axis("climb_up", "climb_down")
	var overlaps_ladder := climb_detector.has_overlapping_areas()
	if not is_climbing_ladder and overlaps_ladder and not is_zero_approx(climb_axis):
		is_climbing_ladder = true
	if is_climbing_ladder and (not overlaps_ladder or not is_zero_approx(horizontal)):
		is_climbing_ladder = false
	if dash_remaining > 0.0:
		player_dash_step(delta, horizontal)
	elif dash_end_lag_remaining > 0.0:
		velocity.x = 0.0
		_apply_gravity(delta)
	elif is_climbing_ladder:
		velocity.x = 0.0
		velocity.y = climb_axis * climb_speed
	else:
		velocity.x = horizontal * move_speed
		_apply_gravity(delta)

	if is_on_floor():
		jumps_used = 0
	if Input.is_action_just_pressed("jump") and jumps_used < 2 and not is_climbing_ladder and dash_remaining <= 0.0:
		velocity.y = jump_speed if jumps_used == 0 else jump_speed * second_jump_speed_multiplier
		jumps_used += 1

	if Input.is_action_just_pressed("interact"):
		_try_pickup_nearby()
	if Input.is_action_just_pressed("pet_skill"):
		if pet_manager.has_method("try_use_heal"):
			pet_manager.call("try_use_heal")

	if dash_queued and dash_remaining <= 0.0:
		dash_queued = false
		_try_start_dash(horizontal)
	elif Input.is_action_just_pressed("dash"):
		_try_start_dash(horizontal)
	if Input.is_action_just_pressed("attack"):
		_try_start_attack(is_climbing_ladder)
	_update_attack()
	move_and_slide()
	_update_locomotion_animation(horizontal)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + gravity * delta, max_fall_speed)


func _try_start_dash(horizontal: float) -> void:
	if dash_remaining > 0.0:
		dash_queued = true
		return
	dash_queued = false
	dash_direction = (1 if horizontal > 0.0 else -1) if not is_zero_approx(horizontal) else facing
	dash_remaining = dash_duration
	dash_invulnerability_remaining = dash_invulnerability
	_cancel_attack()
	attack_area.monitoring = false
	is_climbing_ladder = false


func player_dash_step(delta: float, horizontal: float) -> void:
	var previous_remaining := dash_remaining
	dash_remaining = maxf(0.0, dash_remaining - delta)
	# 冲刺中按住反方向键立即掉头，冲刺总时长不变
	if not is_zero_approx(horizontal):
		dash_direction = 1 if horizontal > 0.0 else -1
	velocity.x = dash_direction * dash_distance / dash_duration
	velocity.y = 0.0
	if previous_remaining > 0.0 and dash_remaining <= 0.0:
		dash_end_lag_remaining = 0.1


func _try_start_attack(climbing: bool) -> void:
	if attack_cooldown_remaining > 0.0 or empty_swing_lock_remaining > 0.0 or dash_remaining > 0.0 or dash_end_lag_remaining > 0.0 or hurt_animation_remaining > 0.0 or climbing:
		return
	attack_cooldown_remaining = attack_interval
	is_attacking = true
	attacked_target_ids.clear()
	body_visual.scale = Vector2(0.136, 0.136) * visual_scale_multiplier
	body_visual.position.y = -7.7
	body_visual.play("attack")


func _update_attack() -> void:
	var hit_frame_active := is_attacking and body_visual.animation == "attack" and body_visual.frame == 1
	attack_area.monitoring = hit_frame_active
	if not hit_frame_active:
		return
	for hitbox in attack_area.get_overlapping_areas():
		var target := hitbox.get_parent() as Node2D
		if not is_instance_valid(target):
			continue
		var target_id := target.get_instance_id()
		if target.is_in_group("attack_targets") and not attacked_target_ids.has(target_id) and target.has_method("take_damage") and not _is_attack_blocked(target):
			attacked_target_ids[target_id] = true
			target.call("take_damage", attack_damage)


func _is_attack_blocked(target: Node2D) -> bool:
	var query := PhysicsRayQueryParameters2D.create(global_position, target.global_position)
	query.collision_mask = collision_mask
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()


func _update_locomotion_animation(horizontal: float) -> void:
	if dash_remaining > 0.0 or dash_end_lag_remaining > 0.0:
		if body_visual.animation != "dash":
			body_visual.play("dash")
		body_visual.scale = Vector2(0.4, 0.4) * visual_scale_multiplier
		body_visual.position.y = -8.1
		return
	if is_attacking:
		return
	if hurt_animation_remaining > 0.0:
		if body_visual.animation != "hurt":
			body_visual.play("hurt")
		body_visual.scale = Vector2(0.08, 0.08) * visual_scale_multiplier
		body_visual.position.y = -7.7
		return
	if is_climbing_ladder:
		if body_visual.animation != "climb":
			body_visual.play("climb")
		body_visual.scale = Vector2(0.19, 0.19) * visual_scale_multiplier
		body_visual.position.y = -8.1
		if is_zero_approx(Input.get_axis("climb_up", "climb_down")):
			body_visual.pause()
		elif not body_visual.is_playing():
			body_visual.play("climb")
		return
	var moving := not is_zero_approx(horizontal) or dash_remaining > 0.0
	var animation_name := "jump" if not is_climbing_ladder and not is_on_floor() else ("run" if moving else "idle")
	if body_visual.animation != animation_name:
		body_visual.play(animation_name)
	if animation_name == "run":
		body_visual.scale = Vector2(0.12, 0.12) * visual_scale_multiplier
	elif animation_name == "jump":
		body_visual.scale = Vector2(0.08, 0.08) * visual_scale_multiplier
	else:
		body_visual.scale = Vector2(0.07, 0.07) * visual_scale_multiplier
	body_visual.position.y = -7.7 if animation_name == "jump" else -8.1


func _on_sprite_animation_finished() -> void:
	if body_visual.animation == "attack":
		if attacked_target_ids.is_empty():
			empty_swing_lock_remaining = 0.15
		_cancel_attack()
		_update_locomotion_animation(Input.get_axis("move_left", "move_right"))


func _cancel_attack() -> void:
	is_attacking = false
	attack_area.monitoring = false


func _update_attack_position() -> void:
	if is_instance_valid(attack_area):
		attack_area.position.x = 38.0 * facing


func take_damage(amount: int) -> bool:
	if dead or hurt_invulnerability_remaining > 0.0 or dash_invulnerability_remaining > 0.0:
		return false
	health = maxi(0, health - amount)
	hurt_invulnerability_remaining = hurt_invulnerability
	_cancel_attack()
	hurt_animation_remaining = 0.25
	body_visual.scale = Vector2(0.08, 0.08) * visual_scale_multiplier
	body_visual.position.y = -7.7
	body_visual.play("hurt")
	health_changed.emit(health, max_health)
	if health <= 0:
		dead = true
		died.emit()
	return true


## 灵宠治疗入口。返回实际恢复量；玩家倒下或满血时返回 0。
func heal(amount: int) -> int:
	if dead or amount <= 0:
		return 0
	var previous_health := health
	health = mini(max_health, health + amount)
	var restored := health - previous_health
	if restored > 0:
		health_changed.emit(health, max_health)
	return restored


func _try_pickup_nearby() -> void:
	var nearest: Node2D
	var nearest_distance_squared := 32.0 * 32.0
	for candidate in get_tree().get_nodes_in_group("pickups"):
		if not candidate is Node2D:
			continue
		var distance_squared := global_position.distance_squared_to(candidate.global_position)
		if distance_squared <= nearest_distance_squared:
			nearest = candidate
			nearest_distance_squared = distance_squared
	if not is_instance_valid(nearest):
		return
	var item_id := str(nearest.get("item_id"))
	var amount := int(nearest.get("amount"))
	if receive_pickup(item_id, amount, nearest.global_position):
		nearest.queue_free()
		if item_id == "pet_egg_moss":
			notice_requested.emit("拾取苔团蛋：开始孵化")
		else:
			notice_requested.emit("拾取：%s × %d" % [item_id, amount])


func receive_pickup(item_id: String, amount: int, pickup_position: Vector2 = Vector2.ZERO) -> bool:
	if dead or amount <= 0:
		return false
	match item_id:
		"coin":
			coins += amount
		"xp_shard":
			xp += 20 * amount
			_notify_pet_exp()
		"health_potion":
			potions_used += amount
			health = mini(max_health, health + 30 * amount)
			health_changed.emit(health, max_health)
		"pet_egg_moss":
			if amount != 1 or not pet_manager.has_method("start_moss_hatching"):
				return false
			var egg_position := pickup_position if pickup_position != Vector2.ZERO else global_position
			if not bool(pet_manager.call("start_moss_hatching", egg_position)):
				return false
		_:
			return false
	inventory_changed.emit(coins, xp, potions_used)
	return true


## 玩家获得经验时，出战宠物同步获得固定宠物经验（见灵宠设定表“六、宠物经验与进化”）。
func _notify_pet_exp() -> void:
	if is_instance_valid(pet_manager) and pet_manager.has_method("add_pet_exp"):
		pet_manager.call("add_pet_exp", 10)


func is_invulnerable() -> bool:
	return hurt_invulnerability_remaining > 0.0 or dash_invulnerability_remaining > 0.0
