extends Node2D
## 彩虹玻璃边缘推开敌人，并拦截敌方飞行弹体。

signal projectile_blocked

## 与 rainbow_shield_transparency.gdshader 中的玻璃边缘比例一致。
const AURA_LOCAL_RADII := Vector2(128.0 * 0.37, 192.0 * 0.405)
const EDGE_CLEARANCE := 1.0
const TERRAIN_MASK := 3
var _previous_projectile_offsets: Dictionary = {}


func _ready() -> void:
	visibility_changed.connect(_update_processing)
	_update_processing()


func _update_processing() -> void:
	set_physics_process(is_visible_in_tree())
	if not is_physics_processing():
		_previous_projectile_offsets.clear()


func _physics_process(_delta: float) -> void:
	var center := global_position
	var radii := AURA_LOCAL_RADII * global_scale.abs()
	# 在玩家和敌人本帧移动之后处理，包含用插值位置做俯冲的飞行怪。
	for candidate in get_tree().get_nodes_in_group("enemies"):
		var enemy := candidate as CharacterBody2D
		var bounds := _enemy_bounds(enemy)
		if not bounds.has_area():
			continue
		var nearest := center.clamp(bounds.position, bounds.end)
		var normalized := (nearest - center) / radii
		if normalized.length_squared() >= 1.0 or _has_wall_between(center, enemy):
			continue
		var motion := _outward_motion(center, radii, bounds, normalized, enemy.collision_mask == 0)
		# 使用怪物现有身体碰撞。被墙堵住时停在墙前，不能把怪物挤进墙里。
		enemy.move_and_collide(motion)
	_intercept_projectiles(center, radii)


func _enemy_bounds(enemy: CharacterBody2D) -> Rect2:
	if enemy == null or enemy.is_queued_for_deletion():
		return Rect2()
	var hurtbox := enemy.get_node_or_null("Hurtbox/CollisionShape2D") as CollisionShape2D
	if hurtbox == null or hurtbox.disabled or hurtbox.shape == null:
		return Rect2()
	return hurtbox.global_transform * hurtbox.shape.get_rect()


func _intercept_projectiles(center: Vector2, radii: Vector2) -> void:
	var offsets: Dictionary = {}
	var blocked := false
	for candidate in get_tree().get_nodes_in_group("enemy_bullets"):
		var projectile := candidate as Area2D
		if projectile == null or projectile.is_queued_for_deletion():
			continue
		var collider := projectile.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collider == null or collider.disabled or collider.shape == null:
			continue
		var bounds := collider.global_transform * collider.shape.get_rect()
		var id := projectile.get_instance_id()
		var offset := (bounds.get_center() - center) / (radii + bounds.size * 0.5)
		var previous: Vector2 = _previous_projectile_offsets.get(id, offset)
		var travel := offset - previous
		var along := clampf(-previous.dot(travel) / travel.length_squared(), 0.0, 1.0) if not travel.is_zero_approx() else 0.0
		var closest := previous + travel * along
		if closest.length_squared() <= 1.0 and not _has_wall_between(center, projectile):
			projectile.hide()
			projectile.monitoring = false
			projectile.set_physics_process(false)
			projectile.queue_free()
			blocked = true
		else:
			offsets[id] = offset
	_previous_projectile_offsets = offsets
	if blocked:
		projectile_blocked.emit()


func _outward_motion(center: Vector2, radii: Vector2, bounds: Rect2, normalized: Vector2, flying: bool) -> Vector2:
	var right := bounds.get_center().x >= center.x
	var x_edge := radii.x * sqrt(1.0 - normalized.y * normalized.y) + EDGE_CLEARANCE
	var horizontal := center.x + x_edge - bounds.position.x if right else center.x - x_edge - bounds.end.x
	if flying:
		var below := bounds.get_center().y >= center.y
		var y_edge := radii.y * sqrt(1.0 - normalized.x * normalized.x) + EDGE_CLEARANCE
		var vertical := center.y + y_edge - bounds.position.y if below else center.y - y_edge - bounds.end.y
		if absf(vertical) < absf(horizontal):
			return Vector2(0.0, vertical)
	return Vector2(horizontal, 0.0)


func _has_wall_between(center: Vector2, target: Node2D) -> bool:
	var query := PhysicsRayQueryParameters2D.create(center, target.global_position, TERRAIN_MASK)
	var excluded: Array[RID] = []
	if target is PhysicsBody2D:
		excluded.append(target.get_rid())
	for player in get_tree().get_nodes_in_group("players"):
		if player is PhysicsBody2D:
			excluded.append((player as PhysicsBody2D).get_rid())
	query.exclude = excluded
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()
