extends Area2D

const SPEED := 400.0
const MAX_DISTANCE := 180.0
const DAMAGE := 10
var direction := 1
var _travelled := 0.0

func _ready() -> void:
	collision_layer = 0
	collision_mask = 4
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 6.0
	shape.shape = circle
	add_child(shape)
	var visual := Polygon2D.new()
	visual.polygon = PackedVector2Array([Vector2(-5,-3), Vector2(0,-6), Vector2(5,-3), Vector2(6,0), Vector2(2,5), Vector2(-3,4), Vector2(-6,0)])
	visual.color = Color(1.0, 0.45, 0.08)
	add_child(visual)
	area_entered.connect(_on_area_entered)

func _physics_process(delta: float) -> void:
	var step := SPEED * delta
	position.x += direction * step
	_travelled += step
	if _travelled >= MAX_DISTANCE:
		queue_free()

func _on_area_entered(area: Area2D) -> void:
	var enemy := area.get_parent()
	if not is_instance_valid(enemy) or not enemy.is_in_group("attack_targets") or not enemy.has_method("take_damage"):
		return
	enemy.call("take_damage", DAMAGE)
	queue_free()
