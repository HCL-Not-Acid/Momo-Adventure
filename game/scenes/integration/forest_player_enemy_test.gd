extends Node2D
## 新建的整合验收场景：原样实例化森林关卡、正式玩家、普通敌人与苔藓敌对灵宠。
## 不修改主场景、关卡源文件或原有测试场景。

const FOREST_SCENE := preload("res://scenes/forest_level/level_forest.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const SPORE_SCENE := preload("res://scenes/enemies/spore_enemy.tscn")
const SLIME_SCENE := preload("res://scenes/enemies/slime_enemy.tscn")
const PET_MOSS_SCENE := preload("res://scenes/enemies/pet_moss_enemy.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")

var player: CharacterBody2D
var enemy: SporeEnemy
var slime: SlimeEnemy
var moss_enemy: PetMossEnemy
var drop_spawner: Node2D

var hp_label: Label
var xp_label: Label
var enemy_label: Label
var slime_label: Label
var moss_enemy_label: Label
var restart_panel: PanelContainer
var restart_button: Button


func _ready() -> void:
	_build_hud()

	# 使用关卡原场景实例，不对地形节点或碰撞层做运行时修正。
	add_child(FOREST_SCENE.instantiate())

	drop_spawner = Node2D.new()
	drop_spawner.name = "TestDropSpawner"
	drop_spawner.set_script(DROP_SPAWNER_SCRIPT)
	add_child(drop_spawner)

	player = PLAYER_SCENE.instantiate() as CharacterBody2D
	player.name = "Player"
	player.position = Vector2(200.0, 252.0) # 森林测试地面顶面 y=272，玩家碰撞体高40
	player.collision_mask = 3 # 测试中兼容地图第1、2层地形碰撞
	player.set("visual_scale_multiplier", 1.15) # 测试显示放大15%，不改变碰撞体
	player.add_to_group("players")
	player.health_changed.connect(_on_player_health_changed)
	player.inventory_changed.connect(_on_player_inventory_changed)
	player.died.connect(_on_player_died)
	add_child(player)

	var camera := Camera2D.new()
	camera.name = "IntegrationCamera"
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	camera.offset = Vector2(0.0, -80.0)
	camera.limit_left = 0
	camera.limit_top = -560
	camera.limit_right = 6528
	camera.limit_bottom = 864
	player.add_child(camera)
	camera.make_current()

	enemy = SPORE_SCENE.instantiate() as SporeEnemy
	enemy.name = "SporeEnemy"
	enemy.position = Vector2(430.0, 272.0) # 与玩家同处森林第一段地面
	enemy.drop_requested.connect(drop_spawner.spawn)
	add_child(enemy)

	slime = SLIME_SCENE.instantiate() as SlimeEnemy
	slime.name = "SlimeEnemy"
	slime.position = Vector2(800.0, 256.0) # 森林第一段连续地面 F02，顶面 y=272
	slime.drop_requested.connect(drop_spawner.spawn)
	add_child(slime)

	moss_enemy = PET_MOSS_SCENE.instantiate() as PetMossEnemy
	moss_enemy.name = "PetMossEnemy"
	moss_enemy.position = Vector2(510.0, 256.0) # 放在初始镜头右侧可见处，脚底对齐地面 y=272
	moss_enemy.drop_requested.connect(drop_spawner.spawn)
	add_child(moss_enemy)

	_on_player_health_changed(player.health, player.max_health)
	_on_player_inventory_changed(player.coins, player.xp, player.potions_used)
	_update_enemy_label()
	_update_slime_label()
	_update_moss_enemy_label()


func _process(_delta: float) -> void:
	_update_enemy_label()
	_update_slime_label()
	_update_moss_enemy_label()


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "TestHUD"
	add_child(canvas)

	var panel := PanelContainer.new()
	panel.position = Vector2(12.0, 12.0)
	panel.custom_minimum_size = Vector2(360.0, 0.0)
	canvas.add_child(panel)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 3)
	panel.add_child(rows)

	hp_label = Label.new()
	rows.add_child(hp_label)
	xp_label = Label.new()
	rows.add_child(xp_label)
	enemy_label = Label.new()
	rows.add_child(enemy_label)
	slime_label = Label.new()
	rows.add_child(slime_label)
	moss_enemy_label = Label.new()
	rows.add_child(moss_enemy_label)

	restart_panel = PanelContainer.new()
	restart_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	restart_panel.position = Vector2(-150.0, -44.0)
	restart_panel.custom_minimum_size = Vector2(300.0, 88.0)
	restart_panel.visible = false
	canvas.add_child(restart_panel)

	var restart_rows := VBoxContainer.new()
	restart_panel.add_child(restart_rows)
	var death_label := Label.new()
	death_label.text = "Momo 倒下了"
	death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	restart_rows.add_child(death_label)
	restart_button = Button.new()
	restart_button.text = "重新开始测试"
	restart_button.pressed.connect(_restart_test)
	restart_rows.add_child(restart_button)


func _on_player_health_changed(current: int, maximum: int) -> void:
	if is_instance_valid(hp_label):
		hp_label.text = "Momo 生命值：%d / %d" % [current, maximum]


func _on_player_died() -> void:
	restart_panel.visible = true
	restart_button.grab_focus()


func _update_enemy_label() -> void:
	if not is_instance_valid(enemy):
		enemy_label.text = "孢子菇：已击败"
	elif enemy.is_queued_for_deletion():
		enemy_label.text = "孢子菇：已击败"
	else:
		enemy_label.text = "孢子菇生命值：%d / %d" % [enemy.hp, enemy.max_hp]


func _update_slime_label() -> void:
	if not is_instance_valid(slime) or slime.is_queued_for_deletion():
		slime_label.text = "史莱姆：已击败"
	else:
		slime_label.text = "史莱姆生命值：%d / %d" % [slime.hp, slime.max_hp]


func _update_moss_enemy_label() -> void:
	if not is_instance_valid(moss_enemy) or moss_enemy.is_queued_for_deletion():
		moss_enemy_label.text = "苔藓敌人：已击败"
	else:
		moss_enemy_label.text = "苔藓敌人生命值：%d / %d" % [moss_enemy.hp, moss_enemy.max_hp]


func _on_player_inventory_changed(_coins: int, xp: int, _potions_used: int) -> void:
	if is_instance_valid(xp_label):
		xp_label.text = "经验：%d" % xp


func _restart_test() -> void:
	get_tree().reload_current_scene()
