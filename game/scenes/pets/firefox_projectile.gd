extends Area2D

const SPEED := 400.0
const MAX_DISTANCE := 180.0
const DAMAGE := 10
const TERRAIN_MASK := 3
const FIREBALL_SHEET := preload("res://assets/sprites/enemies/fox_spirit_sheet_transparent.png")
const FIREBALL_REGION := Rect2(1014, 514, 135, 81)
const MOSS_SEED := preload("res://assets/sprites/enemies/moss_volley_seed.png")
var direction := 1
var angle := 0.0
var moss_seed := false
var hit_handler: Callable
var launch_origin := Vector2.INF
var _travelled := 0.0

func _ready() -> void:
	collision_layer = 0
	collision_mask = 4
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 6.0
	shape.shape = circle
	add_child(shape)
	var texture := AtlasTexture.new()
	texture.atlas = FIREBALL_SHEET
	texture.region = FIREBALL_REGION
	var visual := Sprite2D.new()
	visual.texture = MOSS_SEED if moss_seed else texture
	visual.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visual.scale = Vector2.ONE * (0.55 if moss_seed else 0.14)
	visual.flip_h = direction < 0
	visual.rotation = angle * direction
	add_child(visual)
	area_entered.connect(_on_area_entered)

func _physics_process(delta: float) -> void:
	var reach := 220.0 if moss_seed else MAX_DISTANCE
	var step := minf(SPEED * delta, reach - _travelled)
	var next_position := global_position + Vector2(direction * step, 0.0).rotated(angle * direction)
	# 第一帧从火狐身体扫到弹体前方，贴墙出手时也不能越过墙。
	var from := launch_origin if _travelled == 0.0 and launch_origin != Vector2.INF else global_position
	var query := PhysicsRayQueryParameters2D.create(from, next_position, TERRAIN_MASK)
	var excluded: Array[RID] = []
	for teammate in get_tree().get_nodes_in_group("players"):
		if teammate is PhysicsBody2D:
			excluded.append((teammate as PhysicsBody2D).get_rid())
	query.exclude = excluded
	query.hit_from_inside = true
	var wall := get_world_2d().direct_space_state.intersect_ray(query)
	if not wall.is_empty():
		global_position = wall["position"]
		queue_free()
		return
	global_position = next_position
	_travelled += step
	if _travelled >= reach:
		queue_free()

func _on_area_entered(area: Area2D) -> void:
	if is_queued_for_deletion():
		return
	var enemy := area.get_parent()
	if not is_instance_valid(enemy) or not enemy.is_in_group("attack_targets") or not enemy.has_method("take_damage"):
		return
	queue_free()
	if hit_handler.is_valid():
		hit_handler.call(enemy, DAMAGE)
	else:
		enemy.call("take_damage", DAMAGE)
