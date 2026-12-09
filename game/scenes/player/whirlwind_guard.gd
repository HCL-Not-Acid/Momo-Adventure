extends Node2D
## 两把光剑的实际碰撞形状扫描敌人Hurtbox，伤害沿用敌人take_damage接口。

@export var orbit_radius := 60.0
@export var orbit_height := 30.0
@export var revolution_seconds := 1.2
@export var damage := 6
@export var hit_interval := 0.5
@onready var swords: Array[Area2D] = [$SwordA, $SwordB]
var _active := false
var _angle := 0.0
var _elapsed := 0.0
var _next_hits: Dictionary = {}


func _ready() -> void:
	set_active(false)
	_update_orbit()


func set_active(enabled: bool) -> void:
	visible = enabled
	set_physics_process(enabled)
	if _active == enabled:
		return
	_active = enabled
	if not enabled:
		_next_hits.clear()
		_angle = 0.0
		_elapsed = 0.0
	_update_orbit()


func _update_orbit() -> void:
	for i in swords.size():
		var angle := _angle + PI * i
		swords[i].position = Vector2(cos(angle) * orbit_radius, sin(angle) * orbit_height)
		# 剑尖顺着椭圆轨道的切线方向。
		swords[i].rotation = Vector2(-sin(angle) * orbit_radius, cos(angle) * orbit_height).angle()
		swords[i].z_index = 2 if sin(angle) >= 0.0 else -1


func _physics_process(delta: float) -> void:
	var player := get_parent() as CharacterBody2D
	if not is_instance_valid(player) or bool(player.get("dead")) or float(player.get("guard_time_remaining")) <= 0.0:
		set_active(false)
		return
	_elapsed += delta
	_angle = fmod(_angle + TAU * delta / maxf(revolution_seconds, 0.1), TAU)
	_update_orbit()
	for sword in swords:
		var shape := sword.get_node("CollisionShape2D") as CollisionShape2D
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = shape.shape
		query.transform = shape.global_transform
		query.collision_mask = 4
		query.collide_with_areas = true
		query.collide_with_bodies = false
		for hit in get_world_2d().direct_space_state.intersect_shape(query, 32):
			var collider := hit["collider"] as Node
			var enemy := collider.get_parent() as Node2D
			if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or not enemy.has_method("take_damage"):
				continue
			if not (enemy.is_in_group("enemies") or enemy.is_in_group("attack_targets")):
				continue
			var id := enemy.get_instance_id()
			if _elapsed < float(_next_hits.get(id, -1.0)) or _blocked(player, enemy):
				continue
			_next_hits[id] = _elapsed + hit_interval
			enemy.call("take_damage", damage, player.global_position, "whirlwind_guard")


func _blocked(player: CharacterBody2D, enemy: Node2D) -> bool:
	var query := PhysicsRayQueryParameters2D.create(player.global_position, enemy.global_position, player.collision_mask)
	query.collide_with_areas = false
	var excluded: Array[RID] = [player.get_rid()]
	for teammate in get_tree().get_nodes_in_group("players"):
		if teammate is PhysicsBody2D and teammate != player:
			excluded.append((teammate as PhysicsBody2D).get_rid())
	if enemy is PhysicsBody2D:
		excluded.append((enemy as PhysicsBody2D).get_rid())
	query.exclude = excluded
	return not get_world_2d().direct_space_state.intersect_ray(query).is_empty()
