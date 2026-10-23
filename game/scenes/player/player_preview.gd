extends Node2D
## Temporary integration room for the reusable Player scene. Does not alter main.tscn.

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")

class PreviewTarget extends StaticBody2D:
	var health := 30
	var defeated := false
	var health_label: Label

	func _ready() -> void:
		health_label = Label.new()
		health_label.position = Vector2(-45, -57)
		health_label.size = Vector2(90, 20)
		health_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(health_label)
		_update_label()

	func take_damage(amount: int) -> void:
		if defeated:
			return
		health = maxi(0, health - amount)
		if health <= 0:
			defeated = true
			var contact_area := get_node_or_null("ContactArea") as Area2D
			if is_instance_valid(contact_area):
				contact_area.monitoring = false
				contact_area.collision_mask = 0
		_update_label()

	func is_defeated() -> bool:
		return defeated

	func _update_label() -> void:
		if is_instance_valid(health_label):
			health_label.text = "击败" if defeated else "靶子 HP：%d" % health

var player: CharacterBody2D
var target: StaticBody2D
var health_label: Label
var stamina_label: Label
var stamina_bar: ProgressBar
var notice_label: Label
var restart_button: Button
var notice_time := 0.0
var target_contact: Area2D
var target_contact_cooldown := 0.0


func _ready() -> void:
	_build_stage()
	_build_target()
	_build_hud()
	_build_player()


func _physics_process(delta: float) -> void:
	notice_time = maxf(0.0, notice_time - delta)
	target_contact_cooldown = maxf(0.0, target_contact_cooldown - delta)
	if notice_time <= 0.0:
		notice_label.text = ""
	if is_instance_valid(player) and is_instance_valid(target_contact) and target_contact.overlaps_body(player) and target_contact_cooldown <= 0.0 and not bool(target.call("is_defeated")):
		target_contact_cooldown = 0.8
		player.call("take_damage", 20)


func _build_stage() -> void:
	var background := ColorRect.new()
	background.position = Vector2(-300, -100)
	background.size = Vector2(1500, 700)
	background.color = Color("#202b3b")
	add_child(background)
	_add_block("Ground", Vector2(480, 560), Vector2(1400, 60), Color("#69727e"))
	_add_block("UpperPlatform", Vector2(420, 410), Vector2(200, 20), Color("#87919b"))
	_add_block("DashTestWall", Vector2(900, 510), Vector2(28, 100), Color("#8f6570"))
	var ladder := Area2D.new()
	ladder.name = "ClimbableLadder"
	ladder.position = Vector2(380, 462)
	ladder.collision_layer = 8
	ladder.collision_mask = 0
	add_child(ladder)
	var ladder_shape := CollisionShape2D.new()
	var ladder_rect := RectangleShape2D.new()
	ladder_rect.size = Vector2(38, 138)
	ladder_shape.shape = ladder_rect
	ladder.add_child(ladder_shape)
	var ladder_visual := ColorRect.new()
	ladder_visual.position = Vector2(-19, -69)
	ladder_visual.size = Vector2(38, 138)
	ladder_visual.color = Color("#b58d58")
	ladder.add_child(ladder_visual)


func _add_block(node_name: String, block_position: Vector2, block_size: Vector2, color: Color) -> void:
	var body := StaticBody2D.new()
	body.name = node_name
	body.position = block_position
	body.collision_layer = 2
	body.collision_mask = 0
	add_child(body)
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = block_size
	collision.shape = rectangle
	body.add_child(collision)
	var visual := Polygon2D.new()
	visual.color = color
	visual.polygon = PackedVector2Array([Vector2(-block_size.x / 2, -block_size.y / 2), Vector2(block_size.x / 2, -block_size.y / 2), Vector2(block_size.x / 2, block_size.y / 2), Vector2(-block_size.x / 2, block_size.y / 2)])
	body.add_child(visual)


func _build_target() -> void:
	target = PreviewTarget.new()
	target.name = "StationaryTarget"
	target.position = Vector2(670, 510)
	target.collision_layer = 0
	target.collision_mask = 0
	target.add_to_group("attack_targets")
	add_child(target)
	var visual := Polygon2D.new()
	visual.color = Color("#ed6a5a")
	visual.polygon = PackedVector2Array([Vector2(-18, -26), Vector2(18, -26), Vector2(18, 26), Vector2(-18, 26)])
	target.add_child(visual)
	var hurtbox := Area2D.new()
	hurtbox.name = "Hurtbox"
	hurtbox.collision_layer = 4
	hurtbox.collision_mask = 0
	hurtbox.monitoring = false
	target.add_child(hurtbox)
	var hurt_shape := CollisionShape2D.new()
	var hurt_rect := RectangleShape2D.new()
	hurt_rect.size = Vector2(36, 52)
	hurt_shape.shape = hurt_rect
	hurtbox.add_child(hurt_shape)
	target_contact = Area2D.new()
	target_contact.name = "ContactArea"
	target_contact.collision_layer = 0
	target_contact.collision_mask = 1
	target.add_child(target_contact)
	var contact_shape := CollisionShape2D.new()
	var contact_rect := RectangleShape2D.new()
	contact_rect.size = Vector2(58, 64)
	contact_shape.shape = contact_rect
	target_contact.add_child(contact_shape)


func _build_player() -> void:
	player = PLAYER_SCENE.instantiate()
	player.position = Vector2(150, 510)
	player.connect("health_changed", Callable(self, "_on_health_changed"))
	player.connect("stamina_changed", Callable(self, "_on_stamina_changed"))
	player.connect("notice_requested", Callable(self, "_on_notice_requested"))
	player.connect("died", Callable(self, "_on_player_died"))
	add_child(player)


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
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
	stamina_bar.max_value = 100.0
	stamina_bar.custom_minimum_size = Vector2(230, 18)
	stamina_bar.show_percentage = false
	column.add_child(stamina_bar)
	notice_label = Label.new()
	column.add_child(notice_label)
	restart_button = Button.new()
	restart_button.text = "重新开始本预览"
	restart_button.visible = false
	restart_button.pressed.connect(_restart_preview)
	column.add_child(restart_button)
	var controls := Label.new()
	controls.position = Vector2(16, 114)
	controls.text = "A/D 移动  Space 跳跃  W/S 攀爬  J 攻击  K 冲刺\n接触红色靶子会造成 20 点伤害。"
	canvas.add_child(controls)


func _on_health_changed(current: int, maximum: int) -> void:
	health_label.text = "生命值：%d / %d" % [current, maximum]
	if current <= 0:
		notice_label.text = "角色已死亡：重新运行预览场景即可重置。"


func _on_stamina_changed(current: float, maximum: float) -> void:
	stamina_label.text = "精力：%d / %d" % [roundi(current), roundi(maximum)]
	stamina_bar.max_value = maximum
	stamina_bar.value = current


func _on_notice_requested(message: String) -> void:
	notice_label.text = message
	notice_time = 1.0


func _on_player_died() -> void:
	notice_label.text = "角色已死亡：重新运行预览场景即可重置。"
	notice_time = 9999.0
	restart_button.visible = true


func _restart_preview() -> void:
	get_tree().reload_current_scene()
