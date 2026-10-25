extends Node2D
## 森林地形 + 正式 player + 孢子菇 的集成测试场景

const LEVEL_SCENE := preload("res://scenes/forest_level/level_forest.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const SPORE_SCENE := preload("res://scenes/enemies/spore_enemy.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")

var player: CharacterBody2D
var spore: Node2D
var spawner: Node2D
var _hp_label: Label
var _spore_hp_label: Label
var _drop_label: Label

func _ready() -> void:
	# 地形
	var level := LEVEL_SCENE.instantiate()
	add_child(level)
	# 别人写的地形 StaticBody2D 默认 layer=1，但 main 约定地形在 layer=2，运行时修正
	for body in level.find_children("*", "StaticBody2D", true, false):
		body.collision_layer = 2

	# 掉落生成器
	spawner = Node2D.new()
	spawner.set_script(DROP_SPAWNER_SCRIPT)
	add_child(spawner)

	# 正式玩家（碰撞体 18x40，脚底在节点 y+20，站地面 y=192 则节点 y=172）
	player = PLAYER_SCENE.instantiate()
	player.position = Vector2(200, 172)
	player.add_to_group("players")
	player.health_changed.connect(_on_player_health)
	add_child(player)

	# 孢子菇（碰撞体底部即脚底在节点 y，地面 y=192，视觉底边靠 Sprite.offset 对齐）
	spore = SPORE_SCENE.instantiate()
	spore.position = Vector2(500, 192)
	add_child(spore)
	spore.drop_requested.connect(spawner.spawn)

	# 摄像机
	var cam := Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.zoom = Vector2(1.0, 1.0)
	cam.limit_left = -200
	cam.limit_top = -200
	cam.limit_right = 4000
	cam.limit_bottom = 720
	player.add_child(cam)
	cam.position = Vector2.ZERO
	cam.make_current()

	# HUD
	_build_hud()

func _process(_delta: float) -> void:
	if _spore_hp_label and is_instance_valid(spore):
		_spore_hp_label.text = "孢子菇 HP: %d / %d" % [spore.hp, spore.max_hp]
	if _drop_label and spawner:
		var drops = ""
		if spawner.get("coins") != null:
			drops += "金币 %d  " % spawner.coins
		if spawner.get("xp") != null:
			drops += "经验 %d  " % spawner.xp
		if spawner.get("potions") != null:
			drops += "血瓶 %d" % spawner.potions
		_drop_label.text = drops

func _on_player_health(current: int, maximum: int) -> void:
	if _hp_label:
		_hp_label.text = "玩家 HP: %d / %d" % [current, maximum]

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	var margin := MarginContainer.new()
	margin.offset_left = 12
	margin.offset_top = 12
	margin.offset_right = 600
	margin.offset_bottom = 120
	layer.add_child(margin)
	var vbox := VBoxContainer.new()
	margin.add_child(vbox)
	_hp_label = Label.new()
	_hp_label.text = "玩家 HP: 120 / 120"
	vbox.add_child(_hp_label)
	_spore_hp_label = Label.new()
	_spore_hp_label.text = "孢子菇 HP: 50 / 50"
	vbox.add_child(_spore_hp_label)
	_drop_label = Label.new()
	vbox.add_child(_drop_label)
	var help := Label.new()
	help.text = "A/D移动 空格跳 J攻击 K冲刺  走向掉落物自动拾取  死了按F6重开"
	vbox.add_child(help)

