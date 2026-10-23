extends Node2D
## Standalone graybox arena. All visuals and collision shapes are temporary primitives.

const MOVE_SPEED := 180.0
const JUMP_SPEED := -350.0
const GRAVITY := 980.0
const MAX_FALL_SPEED := 600.0
const CLIMB_SPEED := 120.0
const PLAYER_MAX_HEALTH := 120
const PLAYER_HIT_DAMAGE := 20
const PLAYER_HURT_INVULN := 0.8
const ATTACK_DAMAGE := 10
const ATTACK_INTERVAL := 0.5
const ATTACK_ACTIVE_TIME := 0.25
const DASH_DISTANCE := 64.0
const DASH_DURATION := 0.25
const DASH_COOLDOWN := 1.2
const DASH_INVULN := 0.18
const DASH_COST := 25.0
const DASH_END_LAG := 0.1
const MAX_STAMINA := 100.0
const COMBAT_WINDOW := 3.0

var player: CharacterBody2D
var player_visual: Polygon2D
var attack_area: Area2D
var attack_shape: CollisionShape2D
var ladder_area: Area2D
var dummy: StaticBody2D
var dummy_hurtbox: Area2D
var dummy_contact_area: Area2D
var dummy_visual: Polygon2D
var health_label: Label
var stamina_label: Label
var stamina_bar: ProgressBar
var status_label: Label
var death_layer: Control

var health := PLAYER_MAX_HEALTH
var stamina := MAX_STAMINA
var facing := 1
var jumps_used := 0
var attack_cooldown := 0.0
var attack_remaining := 0.0
var attacked_ids: Dictionary = {}
var hurt_invuln := 0.0
var dash_remaining := 0.0
var dash_cooldown := 0.0
var dash_invuln := 0.0
var dash_lag := 0.0
var dash_direction := 1
var stamina_regen_delay := 0.0
var combat_remaining := 0.0
var contact_cooldown := 0.0
var status_remaining := 0.0
var dead := false


func _ready() -> void:
	_build_arena()
	_build_player()
	_build_dummy()
	_build_hud()
	_update_hud()


func _physics_process(delta: float) -> void:
	if dead:
		return

	attack_cooldown = maxf(0.0, attack_cooldown - delta)
	hurt_invuln = maxf(0.0, hurt_invuln - delta)
	dash_cooldown = maxf(0.0, dash_cooldown - delta)
	dash_invuln = maxf(0.0, dash_invuln - delta)
	dash_lag = maxf(0.0, dash_lag - delta)
	contact_cooldown = maxf(0.0, contact_cooldown - delta)
	combat_remaining = maxf(0.0, combat_remaining - delta)
	stamina_regen_delay = maxf(0.0, stamina_regen_delay - delta)
	status_remaining = maxf(0.0, status_remaining - delta)

	if stamina_regen_delay <= 0.0 and stamina < MAX_STAMINA:
		var regen_rate := 8.0 if combat_remaining > 0.0 else 15.0
		stamina = minf(MAX_STAMINA, stamina + regen_rate * delta)

	var horizontal := Input.get_axis("move_left", "move_right")
	if not is_zero_approx(horizontal):
		facing = 1 if horizontal > 0.0 else -1
		player_visual.scale.x = float(facing)
	_update_attack_hitbox()

	if ladder_area.overlaps_body(player) and not is_zero_approx(Input.get_axis("climb_up", "climb_down")) and dash_remaining <= 0.0:
		_handle_climbing(horizontal)
	else:
		_handle_ground_air(horizontal, delta)

	if Input.is_action_just_pressed("jump") and jumps_used < 2 and dash_remaining <= 0.0:
		player.velocity.y = JUMP_SPEED
		jumps_used += 1

	if Input.is_action_just_pressed("dash"):
		_try_start_dash(horizontal)

	if dash_remaining > 0.0:
		dash_remaining = maxf(0.0, dash_remaining - delta)
		player.velocity.x = dash_direction * DASH_DISTANCE / DASH_DURATION
		player.velocity.y = 0.0
	elif dash_lag > 0.0:
		player.velocity.x = 0.0

	if Input.is_action_just_pressed("attack"):
		_try_start_attack()

	if attack_remaining > 0.0:
		attack_remaining = maxf(0.0, attack_remaining - delta)
		attack_area.monitoring = true
		_apply_attack_hits()
	else:
		attack_area.monitoring = false

	if dummy_contact_area_overlaps_player() and contact_cooldown <= 0.0 and not bool(dummy.call("is_defeated")):
		contact_cooldown = 0.8
		_take_player_damage(PLAYER_HIT_DAMAGE)

	player.move_and_slide()
	if player.is_on_floor():
		jumps_used = 0
	_update_hud()


func _handle_ground_air(horizontal: float, delta: float) -> void:
	if dash_remaining > 0.0 or dash_lag > 0.0:
		return
	if ladder_area.overlaps_body(player) and is_zero_approx(Input.get_axis("climb_up", "climb_down")):
		player.velocity.x = horizontal * MOVE_SPEED
	else:
		player.velocity.x = horizontal * MOVE_SPEED
		if not player.is_on_floor():
			player.velocity.y = minf(player.velocity.y + GRAVITY * delta, MAX_FALL_SPEED)


func _handle_climbing(horizontal: float) -> void:
	if dash_remaining > 0.0 or dash_lag > 0.0:
		return
	var climb_axis := Input.get_axis("climb_up", "climb_down")
	player.velocity.x = horizontal * MOVE_SPEED
	player.velocity.y = climb_axis * CLIMB_SPEED
	if not is_zero_approx(climb_axis):
		jumps_used = 0


func _try_start_attack() -> void:
	if attack_cooldown > 0.0 or dash_remaining > 0.0 or dash_lag > 0.0 or is_climbing():
		return
	attack_cooldown = ATTACK_INTERVAL
	attack_remaining = ATTACK_ACTIVE_TIME
	attacked_ids.clear()
	_update_attack_hitbox()


func _try_start_dash(horizontal: float) -> void:
	if dash_cooldown > 0.0 or dash_remaining > 0.0 or dash_lag > 0.0:
		return
	if stamina < DASH_COST:
		status_label.text = "精力不足"
		status_remaining = 1.0
		return
	dash_direction = (1 if horizontal > 0.0 else -1) if not is_zero_approx(horizontal) else facing
	dash_remaining = DASH_DURATION
	dash_cooldown = DASH_COOLDOWN
	dash_invuln = DASH_INVULN
	dash_lag = DASH_DURATION + DASH_END_LAG
	stamina = maxf(0.0, stamina - DASH_COST)
	stamina_regen_delay = 1.0
	attack_remaining = 0.0
	attack_area.monitoring = false


func _take_player_damage(amount: int) -> void:
	if hurt_invuln > 0.0 or dash_invuln > 0.0 or dead:
		return
	health = maxi(0, health - amount)
	hurt_invuln = PLAYER_HURT_INVULN
	combat_remaining = COMBAT_WINDOW
	attack_remaining = 0.0
	attack_area.monitoring = false
	status_label.text = "受到 %d 点伤害" % amount
	status_remaining = 0.8
	if health <= 0:
		_show_death()


func _apply_attack_hits() -> void:
	for area in attack_area.get_overlapping_areas():
		var target := area.get_parent()
		if target == dummy and not attacked_ids.has(target.get_instance_id()):
			attacked_ids[target.get_instance_id()] = true
			dummy.call("take_damage", ATTACK_DAMAGE)
			combat_remaining = COMBAT_WINDOW


func _update_attack_hitbox() -> void:
	if is_instance_valid(attack_area):
		attack_area.position = Vector2(facing * 28.0, -4.0)


func is_climbing() -> bool:
	return ladder_area.overlaps_body(player) and not is_zero_approx(Input.get_axis("climb_up", "climb_down"))


func dummy_contact_area_overlaps_player() -> bool:
	return is_instance_valid(dummy_contact_area) and dummy_contact_area.overlaps_body(player)


func _build_arena() -> void:
	var background := Polygon2D.new()
	background.name = "GrayBackground"
	background.color = Color("#202b3b")
	background.polygon = PackedVector2Array([Vector2(-300, -100), Vector2(1200, -100), Vector2(1200, 600), Vector2(-300, 600)])
	add_child(background)
	_add_block("Ground", Vector2(480, 560), Vector2(1400, 60), Color("#69727e"), true)
	_add_block("UpperPlatform", Vector2(420, 410), Vector2(200, 20), Color("#87919b"), true)
	_add_block("DashTestWall", Vector2(900, 510), Vector2(28, 100), Color("#8f6570"), true)

	ladder_area = Area2D.new()
	ladder_area.name = "ClimbableLadder"
	ladder_area.collision_layer = 0
	ladder_area.collision_mask = 1
	ladder_area.position = Vector2(380, 462)
	add_child(ladder_area)
	var ladder_shape := CollisionShape2D.new()
	var ladder_rect := RectangleShape2D.new()
	ladder_rect.size = Vector2(38, 138)
	ladder_shape.shape = ladder_rect
	ladder_area.add_child(ladder_shape)
	var ladder_visual := Polygon2D.new()
	ladder_visual.color = Color("#b58d58")
	ladder_visual.polygon = PackedVector2Array([Vector2(-19, -69), Vector2(19, -69), Vector2(19, 69), Vector2(-19, 69)])
	ladder_area.add_child(ladder_visual)
	for y in [-48.0, -16.0, 16.0, 48.0]:
		var rung := Polygon2D.new()
		rung.color = Color("#e0bf8c")
		rung.polygon = PackedVector2Array([Vector2(-17, y - 2), Vector2(17, y - 2), Vector2(17, y + 2), Vector2(-17, y + 2)])
		ladder_area.add_child(rung)


func _add_block(node_name: String, position: Vector2, size: Vector2, color: Color, solid: bool) -> void:
	var body := StaticBody2D.new()
	body.name = node_name
	body.position = position
	body.collision_layer = 2 if solid else 0
	body.collision_mask = 0
	add_child(body)
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = size
	collision.shape = rectangle
	body.add_child(collision)
	var visual := Polygon2D.new()
	visual.color = color
	visual.polygon = PackedVector2Array([Vector2(-size.x / 2.0, -size.y / 2.0), Vector2(size.x / 2.0, -size.y / 2.0), Vector2(size.x / 2.0, size.y / 2.0), Vector2(-size.x / 2.0, size.y / 2.0)])
	body.add_child(visual)


func _build_player() -> void:
	player = CharacterBody2D.new()
	player.name = "TemporaryBlockPlayer"
	player.position = Vector2(150, 510)
	player.collision_layer = 1
	player.collision_mask = 2
	add_child(player)
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(20, 40)
	collision.shape = rectangle
	player.add_child(collision)
	player_visual = Polygon2D.new()
	player_visual.name = "TemporaryColorBlock"
	player_visual.color = Color("#5ac8fa")
	player_visual.polygon = PackedVector2Array([Vector2(-12, -24), Vector2(12, -24), Vector2(12, 24), Vector2(-12, 24)])
	player.add_child(player_visual)
	var camera := Camera2D.new()
	camera.name = "TestCamera"
	camera.enabled = true
	player.add_child(camera)

	attack_area = Area2D.new()
	attack_area.name = "AttackArea"
	attack_area.collision_layer = 0
	attack_area.collision_mask = 4
	attack_area.monitoring = false
	attack_area.monitorable = false
	player.add_child(attack_area)
	attack_shape = CollisionShape2D.new()
	var attack_rect := RectangleShape2D.new()
	attack_rect.size = Vector2(32, 24)
	attack_shape.shape = attack_rect
	attack_area.add_child(attack_shape)


func _build_dummy() -> void:
	dummy = StaticBody2D.new()
	dummy.name = "StationaryTarget"
	dummy.position = Vector2(670, 510)
	dummy.collision_layer = 0
	dummy.collision_mask = 0
	dummy.set_script(load("res://scenes/test/graybox_target.gd"))
	dummy.add_to_group("attack_targets")
	add_child(dummy)
	var visual := Polygon2D.new()
	visual.name = "TargetBlock"
	visual.color = Color("#ed6a5a")
	visual.polygon = PackedVector2Array([Vector2(-18, -26), Vector2(18, -26), Vector2(18, 26), Vector2(-18, 26)])
	dummy.add_child(visual)
	dummy_visual = visual
	dummy_hurtbox = Area2D.new()
	dummy_hurtbox.name = "Hurtbox"
	dummy_hurtbox.collision_layer = 4
	dummy_hurtbox.collision_mask = 0
	dummy_hurtbox.monitoring = false
	dummy_hurtbox.monitorable = true
	dummy.add_child(dummy_hurtbox)
	var hurt_shape := CollisionShape2D.new()
	var hurt_rect := RectangleShape2D.new()
	hurt_rect.size = Vector2(36, 52)
	hurt_shape.shape = hurt_rect
	dummy_hurtbox.add_child(hurt_shape)
	dummy_contact_area = Area2D.new()
	dummy_contact_area.name = "ContactArea"
	dummy_contact_area.collision_layer = 0
	dummy_contact_area.collision_mask = 1
	dummy_contact_area.monitoring = true
	dummy_contact_area.monitorable = false
	dummy.add_child(dummy_contact_area)
	var contact_shape := CollisionShape2D.new()
	var contact_rect := RectangleShape2D.new()
	contact_rect.size = Vector2(58, 64)
	contact_shape.shape = contact_rect
	dummy_contact_area.add_child(contact_shape)


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "TestHUD"
	add_child(canvas)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	canvas.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	health_label = Label.new()
	column.add_child(health_label)
	stamina_label = Label.new()
	column.add_child(stamina_label)
	stamina_bar = ProgressBar.new()
	stamina_bar.custom_minimum_size = Vector2(230, 18)
	stamina_bar.max_value = MAX_STAMINA
	stamina_bar.show_percentage = false
	column.add_child(stamina_bar)
	status_label = Label.new()
	status_label.text = ""
	column.add_child(status_label)
	var controls := Label.new()
	controls.position = Vector2(16, 114)
	controls.text = "A/D 移动  Space 跳跃  W/S 攀爬  J 攻击  K 冲刺\n红色靶子：HP 30，接触会造成 20 伤害"
	canvas.add_child(controls)
	death_layer = Control.new()
	death_layer.name = "DeathOverlay"
	death_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	death_layer.visible = false
	canvas.add_child(death_layer)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.72)
	death_layer.add_child(dim)
	var box := PanelContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-190, -70)
	box.custom_minimum_size = Vector2(380, 140)
	death_layer.add_child(box)
	var death_column := VBoxContainer.new()
	death_column.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(death_column)
	var death_text := Label.new()
	death_text.text = "测试角色已死亡"
	death_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_column.add_child(death_text)
	var restart := Button.new()
	restart.text = "重新开始本关"
	restart.pressed.connect(_restart_test)
	death_column.add_child(restart)


func _show_death() -> void:
	dead = true
	attack_remaining = 0.0
	attack_area.monitoring = false
	death_layer.visible = true
	death_layer.mouse_filter = Control.MOUSE_FILTER_STOP


func _restart_test() -> void:
	get_tree().reload_current_scene()


func _update_hud() -> void:
	if not is_instance_valid(health_label):
		return
	health_label.text = "生命值：%d / %d" % [health, PLAYER_MAX_HEALTH]
	stamina_label.text = "精力：%d / %d" % [roundi(stamina), roundi(MAX_STAMINA)]
	stamina_bar.value = stamina
	if status_remaining <= 0.0:
		status_label.text = ""
