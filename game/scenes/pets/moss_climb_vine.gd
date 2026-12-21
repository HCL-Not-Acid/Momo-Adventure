extends Node2D
## 跟随苔藓身体的藤蔓。先伸到目标，再开放攀爬。

const TILE := preload("res://assets/sprites/enemies/mossbud_climb_vine_tile_moss.png")
const TILE_SIZE := 24.0
const GROW_SPEED := 440.0
const RETRACT_SPEED := 640.0
const GRAB_HALF_WIDTH := 16.0
const PLATFORM_CLEARANCE := 1.0
const TILE_PROBE_MARGIN := 0.1
const JUMP_FLOOR_MASK := (1 << 1) | (1 << 7)
const PLATFORM_GRAB_MARGIN := 4.0

@export var maximum_length := 192.0

var platform_body: Node2D
var platform_shape_index := -1
var platform_top_y := INF
var platform_bottom_y := INF
var _length := 0.0
var _climbable := false
var _platform_locked := false


func update_extension(delta: float, extending: bool, terrain_mask: int, excluded: Array[RID]) -> void:
	var target_length := 0.0
	if extending:
		if _platform_locked and is_instance_valid(platform_body):
			target_length = clampf(global_position.y - platform_bottom_y, 0.0, maximum_length)
		else:
			_platform_locked = false
			target_length = _find_reach(terrain_mask, excluded)
	var speed := GROW_SPEED if extending else RETRACT_SPEED
	var next_length := move_toward(_length, target_length, speed * delta)
	if next_length != _length:
		_length = next_length
		queue_redraw()
	_climbable = extending and target_length > 0.0 and _length == target_length
	if not extending and _length == 0.0:
		_platform_locked = false
		_clear_platform_contact()


func is_climbable() -> bool:
	return _climbable


func reaches_platform() -> bool:
	return _climbable and is_instance_valid(platform_body)


func lock_platform_contact() -> void:
	# 地形放行时可能暂时切换碰撞层，保持本次伸展命中的平台。
	_platform_locked = reaches_platform()


func get_climb_top_y(feet_offset: float) -> float:
	if reaches_platform():
		return platform_top_y - feet_offset - PLATFORM_CLEARANCE
	return global_position.y - _length


func can_grab_at(world_position: Vector2, feet_offset: float, climb_axis: float) -> bool:
	if climb_axis > 0.0 and can_descend_from_platform(world_position, feet_offset):
		return true
	if not can_hold_at(world_position, feet_offset):
		return false
	var top_margin := 2.0 if reaches_platform() else 0.1
	return climb_axis > 0.0 or world_position.y > get_climb_top_y(feet_offset) + top_margin


func can_descend_from_platform(world_position: Vector2, feet_offset: float) -> bool:
	var feet_y := world_position.y + feet_offset
	return reaches_platform() and absf(feet_y - platform_top_y) <= PLATFORM_GRAB_MARGIN \
			and absf(world_position.x - global_position.x) <= GRAB_HALF_WIDTH


func can_hold_at(world_position: Vector2, feet_offset: float) -> bool:
	return _climbable and absf(world_position.x - global_position.x) <= GRAB_HALF_WIDTH \
			and world_position.y >= get_climb_top_y(feet_offset) - 2.0 \
			and world_position.y <= global_position.y + 8.0


func _find_reach(terrain_mask: int, excluded: Array[RID]) -> float:
	_clear_platform_contact()
	var origin := global_position
	var end := origin + Vector2.UP * maximum_length
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(origin, end, terrain_mask, excluded)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return maximum_length
	var contact: Vector2 = hit["position"]
	var length_to_contact := clampf(origin.y - contact.y, 0.0, maximum_length)
	# 贴图停在平台下沿。攀爬可以走到台面高度，穿越权限由地形决定。
	var tiles := hit["collider"] as TileMapLayer
	if tiles != null:
		var cell := tiles.local_to_map(tiles.to_local(contact + Vector2.UP * TILE_PROBE_MARGIN))
		var half_tile_height := tiles.tile_set.tile_size.y * 0.5
		var cell_top := tiles.to_global(tiles.map_to_local(cell) + Vector2.UP * half_tile_height).y
		# 从命中瓦片的上方反查碰撞上沿，贴图留白不算台面。
		var surface_query := PhysicsRayQueryParameters2D.create(
			Vector2(contact.x, cell_top - TILE_PROBE_MARGIN),
			contact + Vector2.DOWN * TILE_PROBE_MARGIN, terrain_mask & JUMP_FLOOR_MASK, excluded)
		var surface_hit := space.intersect_ray(surface_query)
		if not surface_hit.is_empty() and surface_hit["rid"] == hit["rid"] and surface_hit["shape"] == hit["shape"]:
			var surface: Vector2 = surface_hit["position"]
			if surface.y >= end.y and surface.y < contact.y:
				platform_body = tiles
				platform_shape_index = int(hit["shape"])
				platform_top_y = surface.y
				platform_bottom_y = contact.y
		return length_to_contact
	var body := hit["collider"] as CollisionObject2D
	if body != null:
		var shape_index := int(hit["shape"])
		var owner_id := body.shape_find_owner(shape_index)
		var hit_shape := body.shape_owner_get_owner(owner_id) as CollisionShape2D
		if hit_shape != null and hit_shape.shape is RectangleShape2D:
			var rectangle := hit_shape.shape as RectangleShape2D
			var local_x := hit_shape.to_local(contact).x
			var surface := hit_shape.to_global(Vector2(local_x, -rectangle.size.y * 0.5))
			if surface.y >= end.y and surface.y < origin.y:
				platform_body = body
				platform_shape_index = shape_index
				platform_top_y = surface.y
				platform_bottom_y = contact.y
	return length_to_contact


func _clear_platform_contact() -> void:
	platform_body = null
	platform_shape_index = -1
	platform_top_y = INF
	platform_bottom_y = INF


func _draw() -> void:
	var drawn := 0.0
	var texture_size := TILE.get_size()
	while drawn < _length:
		var height := minf(TILE_SIZE, _length - drawn)
		var source_height := texture_size.y * height / TILE_SIZE
		draw_texture_rect_region(
			TILE,
			Rect2(-TILE_SIZE * 0.5, -drawn - height, TILE_SIZE, height),
			Rect2(0.0, texture_size.y - source_height, texture_size.x, source_height)
		)
		drawn += height
