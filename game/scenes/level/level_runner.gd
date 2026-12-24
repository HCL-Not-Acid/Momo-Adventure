extends Node2D

## 统一关卡入口：从选关点「开始」后由本场景按 GameSession.level 搭出一局。
##   地图 + 玩家 + 相机 + HUD + 掉落生成器 + 关卡怪 + 死亡→失败页
## 关卡差异（地图、出生点、相机边界、是否刷怪、是否补背景）集中在 LEVELS 表里。
## Boss 洞窟仍由地图自带的 BossDoor/BossEnter 负责转场。

const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const FAILURE_SCENE := preload("res://scenes/ui/failure_screen.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")
const BG_FOREST_DAY := preload("res://assets/backgrounds/Background_0.png")
const ENEMY_SCENES := [
	preload("res://scenes/enemies/spore_enemy.tscn"),
	preload("res://scenes/enemies/slime_enemy.tscn"),
	preload("res://scenes/enemies/boar_enemy.tscn"),
	preload("res://scenes/enemies/vine_lobber_enemy.tscn"),
]

const LEVELS := {
	1: {
		"map": "res://scenes/forest_level/new_forest.tscn",
		"spawn": Vector2(200.0, 252.0),
		"cam_limits": Rect2(-500.0, -900.0, 10500.0, 2200.0),
		"use_markers": true,
		"add_background": false,
	},
	2: {
		"map": "res://scenes/winter-level/winter_level.tscn",
		"spawn": Vector2(120.0, 200.0),
		"cam_limits": Rect2(-500.0, -900.0, 10500.0, 2200.0),
		"use_markers": false,
		"add_background": false,
	},
}

var level := 1
var player: CharacterBody2D
var hud: Control
var drop_spawner: Node2D
var failure: CanvasLayer


func _ready() -> void:
	var session := get_node_or_null("/root/GameSession")
	level = int(session.get("level")) if session != null else 1
	if not LEVELS.has(level):
		level = 1
	var cfg: Dictionary = LEVELS[level]

	var map_scene := load(cfg["map"]) as PackedScene
	if map_scene == null:
		push_error("关卡地图加载失败：" + str(cfg["map"]))
		return
	var map := map_scene.instantiate()
	add_child(map)

	if bool(cfg["add_background"]):
		_build_background()

	_spawn_player(cfg["spawn"])
	_build_camera(cfg["cam_limits"])
	_build_hud()

	drop_spawner = Node2D.new()
	drop_spawner.name = "DropSpawner"
	drop_spawner.set_script(DROP_SPAWNER_SCRIPT)
	add_child(drop_spawner)

	_spawn_level_enemies(bool(cfg["use_markers"]))


func _build_background() -> void:
	var parallax := ParallaxBackground.new()
	parallax.name = "LevelBackground"
	add_child(parallax)
	move_child(parallax, 0)
	var layer := ParallaxLayer.new()
	layer.name = "BgForestDay"
	layer.motion_scale = Vector2(0.2, 0.12)
	parallax.add_child(layer)
	var sprite := Sprite2D.new()
	sprite.name = "BgForestDaySprite"
	sprite.texture = BG_FOREST_DAY
	sprite.centered = false
	sprite.position = Vector2(0.0, -16.0)
	layer.add_child(sprite)
	layer.motion_mirroring = Vector2(BG_FOREST_DAY.get_width(), 0.0)


func _spawn_player(spawn: Vector2) -> void:
	player = PLAYER_SCENE.instantiate() as CharacterBody2D
	player.name = "Player"
	player.position = spawn
	player.collision_mask = 3 | (1 << 4)
	player.set("visual_scale_multiplier", 1.15)
	add_child(player)
	player.death_animation_finished.connect(_on_player_died)


func _build_camera(limits: Rect2) -> void:
	var cam := Camera2D.new()
	cam.name = "LevelCamera"
	cam.position_smoothing_enabled = false
	cam.offset = Vector2(0.0, -80.0)
	cam.zoom = Vector2(0.85, 0.85)
	cam.limit_left = int(limits.position.x)
	cam.limit_top = int(limits.position.y)
	cam.limit_right = int(limits.position.x + limits.size.x)
	cam.limit_bottom = int(limits.position.y + limits.size.y)
	player.add_child(cam)
	cam.make_current()


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "GameHUD"
	canvas.layer = 5
	add_child(canvas)
	hud = HUD_SCENE.instantiate() as Control
	canvas.add_child(hud)
	hud.call("bind_player", player)


## 按地图里的 Enemy/Marker2D 点位放关卡怪（只放固定点，不做随机撒怪）
func _spawn_level_enemies(use_markers: bool) -> void:
	if not use_markers:
		return
	var markers := find_child("Enemy", true, false)
	if markers == null:
		return
	var index := 0
	for marker in markers.get_children():
		var pos: Vector2 = (marker as Node2D).global_position if marker is Node2D else Vector2.ZERO
		var packed: PackedScene = ENEMY_SCENES[index % ENEMY_SCENES.size()]
		var enemy := packed.instantiate() as Node2D
		enemy.position = pos
		add_child(enemy)
		if enemy.has_signal("drop_requested"):
			# 掉落请求自带参数，直接接生成器上的 spawn(item_id, at_pos)
			enemy.connect("drop_requested", Callable(drop_spawner, "spawn"))
		index += 1


func _on_player_died() -> void:
	if is_instance_valid(failure):
		return
	failure = FAILURE_SCENE.instantiate() as CanvasLayer
	failure.restart_requested.connect(_on_retry)
	add_child(failure)


func _on_retry() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()
