extends Node2D
## 独立留在落点的冲击波；只调用敌人已有受伤接口，不改敌人移动状态。

@export var damage := 15
@export var max_radius := 100.0
@export var ground_tolerance := 24.0
var terrain_mask := 3
var source_player: Node2D
var _hit_ids: Dictionary = {}
var _elapsed := 0.0
@onready var wave_sprite: AnimatedSprite2D = $WaveSprite


func _ready() -> void:
	wave_sprite.animation_finished.connect(queue_free)
	wave_sprite.play("stomp")


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _elapsed > 0.25:
		return
	# 前五帧从中心扩散到100单位，之后只消散，不重复伤害。
	var radius := max_radius * minf(_elapsed / 0.25, 1.0)
	for candidate in get_tree().get_nodes_in_group("enemies"):
		var enemy := candidate as Node2D
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or not enemy.has_method("take_damage"):
			continue
		if _hit_ids.has(enemy.get_instance_id()) or absf(enemy.global_position.x - global_position.x) > radius:
			continue
		if enemy is CharacterBody2D and not (enemy as CharacterBody2D).is_on_floor():
			continue
		var feet_y := _enemy_feet_y(enemy)
		if absf(feet_y - global_position.y) > ground_tolerance or _blocked(enemy):
			continue
		_hit_ids[enemy.get_instance_id()] = true
		enemy.call("take_damage", damage, global_position, "giant_stomp")


func _enemy_feet_y(enemy: Node2D) -> float:
	var shape := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape == null or shape.shape == null:
		return enemy.global_position.y
	var bounds := shape.shape.get_rect()
	var bottom := -INF
	for corner in [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]:
		bottom = maxf(bottom, (shape.global_transform * corner).y)
	return bottom


func _blocked(enemy: Node2D) -> bool:
	var start := global_position + Vector2(0.0, -12.0)
	var end := Vector2(enemy.global_position.x, start.y)
	var query := PhysicsRayQueryParameters2D.create(start, end, terrain_mask)
	query.collide_with_areas = false
	var excluded: Array[RID] = []
	for player in get_tree().get_nodes_in_group("players"):
		if player is PhysicsBody2D:
			excluded.append((player as PhysicsBody2D).get_rid())
	if enemy is PhysicsBody2D:
		excluded.append((enemy as PhysicsBody2D).get_rid())
	query.exclude = excluded
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()
