extends Node2D

@export var frame_count: int = 4
@export var required_hits: int = 3
@export var frame_duration: float = 0.12
@export var disappear_delay: float = 2.0
@export var block_collision_layer: int = 2
@export var player_collision_layer: int = 1

@onready var sprite: Sprite2D = $Sprite2D
@onready var block_area: Area2D = $Area2D

var attack_area: Area2D
var current_frame: int = 0
var hit_count: int = 0
var frame_width: float = 0.0
var frame_height: float = 0.0
var block_half_size: Vector2 = Vector2.ZERO
var is_playing: bool = false
var is_broken: bool = false
var play_timer: float = 0.0


func _ready() -> void:
	add_to_group("attack_targets")
	add_to_group("breakable_ice")

	_setup_block_area()
	_setup_attack_area()

	if sprite.texture == null:
		return

	frame_width = float(sprite.texture.get_width()) / float(maxi(frame_count, 1))
	frame_height = float(sprite.texture.get_height())
	sprite.region_enabled = true
	_show_frame(0)


func _setup_block_area() -> void:
	block_area.collision_layer = block_collision_layer
	block_area.collision_mask = player_collision_layer
	block_area.monitoring = true
	block_area.monitorable = false

	var shape_node := block_area.get_node("CollisionShape2D") as CollisionShape2D
	if shape_node != null and shape_node.shape is RectangleShape2D:
		block_half_size = (shape_node.shape as RectangleShape2D).size * 0.5


func _setup_attack_area() -> void:
	attack_area = Area2D.new()
	attack_area.name = "AttackDetectArea"
	attack_area.collision_layer = 4
	attack_area.collision_mask = 0
	attack_area.monitorable = true
	add_child(attack_area)

	var source_shape := block_area.get_node("CollisionShape2D") as CollisionShape2D
	if source_shape != null:
		var detect_shape := CollisionShape2D.new()
		detect_shape.shape = source_shape.shape
		attack_area.add_child(detect_shape)


func _physics_process(_delta: float) -> void:
	if is_broken:
		return

	for body in block_area.get_overlapping_bodies():
		if body.is_in_group("players"):
			_push_player_out(body)


func _process(delta: float) -> void:
	if not is_playing or is_broken:
		return

	var duration := maxf(frame_duration, 0.01)
	play_timer += delta
	while play_timer >= duration and current_frame < frame_count - 1:
		play_timer -= duration
		current_frame += 1
		_show_frame(current_frame)

	if current_frame >= frame_count - 1:
		_break_wall()


func _push_player_out(body: Node2D) -> void:
	var local := body.global_position - block_area.global_position
	var overlap_x := block_half_size.x - absf(local.x)
	var overlap_y := block_half_size.y - absf(local.y)
	if overlap_x <= 0.0 or overlap_y <= 0.0:
		return

	var push := Vector2.ZERO
	if overlap_x < overlap_y:
		push.x = overlap_x * (1.0 if local.x >= 0.0 else -1.0)
	else:
		push.y = overlap_y * (1.0 if local.y >= 0.0 else -1.0)
	body.global_position += push

	if body is CharacterBody2D:
		var character := body as CharacterBody2D
		var velocity: Vector2 = character.velocity
		if push.x != 0.0:
			velocity.x = 0.0
		else:
			velocity.y = 0.0
		character.velocity = velocity


func take_damage(_amount: int = 1) -> void:
	if is_broken or is_playing:
		return

	hit_count += 1
	if hit_count >= maxi(required_hits, 1):
		_start_animation()


func _start_animation() -> void:
	is_playing = true
	play_timer = 0.0
	current_frame = 0
	_show_frame(0)


func _break_wall() -> void:
	is_playing = false
	is_broken = true
	block_area.collision_layer = 0
	block_area.monitoring = false
	if is_instance_valid(attack_area):
		attack_area.collision_layer = 0
		attack_area.monitoring = false

	_schedule_disappear()


func _schedule_disappear() -> void:
	await get_tree().create_timer(maxf(disappear_delay, 0.0)).timeout
	if is_instance_valid(self):
		queue_free()


func _show_frame(index: int) -> void:
	sprite.region_rect = Rect2(float(index) * frame_width, 0.0, frame_width, frame_height)
