extends Node2D
## 第二关（冰雪遗迹）整合验收场景：原样实例化 winter_level、正式玩家与第二关敌人。
## 不修改关卡源、玩家、project.godot，也不碰第一关测试场景。
## 敌人构成：
##   - 飞鸟（雪鸮 ice_owl）：群体出现，每组 2~3 只，在玩家附近上空盘旋
##   - 蓝色孢子菇（ice_spore）：群体出现，每组 2~3 只，落在地面
##   - 霜角鹿（ice_stag）：单独随机分布在地面
##   - 灯笼菇（forest_lamp_shroom）：单独随机分布在地面，正面灯焰横扫、背后回身杖砸
##   - 火狐：开头先是敌人形态（fox_spirit_enemy），击败后掉蛋，玩家捡蛋孵化成可控玩家2
##   - 第二关 Boss（幽林古树灵 boss_forest_ancient）：固定在地图末端（最后一段地面）出现
## 操作：A/D 移动 空格跳 J攻击 K冲刺 E拾取；玩家2用 p2 方向键/攻击键，不按键就不动；
##       调试 N=伤害 Boss 20 / P=强制 Boss 二阶段

const WINTER_SCENE := preload("res://scenes/winter-level/winter_level.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const FIREFOX_ENEMY_SCENE := preload("res://scenes/enemies/fox_spirit_enemy.tscn")
const ICE_OWL_SCENE := preload("res://scenes/enemies/ice_owl_enemy.tscn")
const ICE_STAG_SCENE := preload("res://scenes/enemies/ice_stag_enemy.tscn")
const ICE_SPORE_SCENE := preload("res://scenes/enemies/ice_spore_enemy.tscn")
const LAMP_SHROOM_SCENE := preload("res://scenes/enemies/forest_lamp_shroom.tscn")
const BOSS_SCENE := preload("res://scenes/enemies/boss_forest_ancient.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const LEVEL_SELECT_SCENE := preload("res://scenes/ui/level_select.tscn")
const FAILURE_SCREEN_SCENE := preload("res://scenes/ui/failure_screen.tscn")
const BG_FOREST_DAY := preload("res://assets/backgrounds/Background_0.png")

# 群体规模：飞鸟与孢子菇每组 2~3 只
const GROUP_MIN := 2
const GROUP_MAX := 3
const OWL_GROUP_COUNT := 3      # 飞鸟群体组数
const SPORE_GROUP_COUNT := 3    # 孢子菇群体组数
const STAG_COUNT := 5           # 单独随机鹿数量
const LAMP_SHROOM_COUNT := 4    # 灯笼菇总数（含出生点固定 1 只）
const LAMP_SHROOM_START_X := 360.0  # 第一只在关卡最开始（首段地面 x=0..400）
const BOSS_X := 9040.0          # 地图末端地面段 x=8560..9520，Boss 放这里

var player: CharacterBody2D
var pet_player: MossPlayer2
var integration_camera: Camera2D
var boss: CharacterBody2D
var drop_spawner: Node2D
var game_hud: Control
var hp_label: Label
var pet_hp_label: Label
var pet_stamina_label: Label
var xp_label: Label
var boss_label: Label
var failure_screen: CanvasLayer

var _player_level := 1
var _player_xp := 0
var _player_xp_required := 0
var _random_serial := 0
var _ui_layer: CanvasLayer
var _world_started := false
var _boss_defeated := false


func _ready() -> void:
	# 正式整合：本场景由选关界面直接进入，启动即搭建关卡世界，不再自带封面/选关。
	_start_test()


func _start_test() -> void:
	if _world_started:
		return
	_world_started = true
	if is_instance_valid(_ui_layer):
		_ui_layer.queue_free()
		_ui_layer = null

	_build_background()
	_build_hud()

	# 原样实例化第二关关卡（不改地形/碰撞层）
	add_child(WINTER_SCENE.instantiate())

	drop_spawner = Node2D.new()
	drop_spawner.name = "TestDropSpawner"
	drop_spawner.set_script(DROP_SPAWNER_SCRIPT)
	# 第二关草丛比第一关厚（可视顶面比碰撞顶低约 16px），掉落物再上抬 8px 坐到草丛顶，不陷进土里
	drop_spawner.set("ground_lift_extra", 8.0)
	add_child(drop_spawner)

	player = PLAYER_SCENE.instantiate() as CharacterBody2D
	player.name = "Player"
	# 出生在最左地面段 x=0..400，顶面 y=256；玩家脚底 = y+20，故中心 y=236
	player.position = Vector2(200.0, 236.0)
	player.collision_mask = 3 | (1 << 4)
	player.set("visual_scale_multiplier", 1.15)
	player.add_to_group("players")
	player.health_changed.connect(_on_player_health_changed)
	player.stamina_changed.connect(_on_player_stamina_changed)
	player.inventory_changed.connect(_on_player_inventory_changed)
	player.level_changed.connect(_on_player_level_changed)
	player.notice_requested.connect(_on_player_notice)
	player.death_animation_finished.connect(_on_player_died)
	add_child(player)
	game_hud.call("bind_player", player)
	var pet_manager := player.get_node("PetManager")
	pet_manager.connect("pet_spawned", _on_pet_spawned)
	# 第二关开头先放敌人形态火狐，击败后再收服为玩家2
	_spawn_firefox_enemy()

	integration_camera = Camera2D.new()
	integration_camera.name = "IntegrationCamera"
	integration_camera.position_smoothing_enabled = false
	integration_camera.offset = Vector2(0.0, -80.0)
	integration_camera.zoom = Vector2(0.85, 0.85)
	integration_camera.limit_left = -200
	integration_camera.limit_top = -900
	integration_camera.limit_right = 10000
	integration_camera.limit_bottom = 1300
	player.add_child(integration_camera)
	integration_camera.make_current()

	_on_player_health_changed(player.health, player.max_health)
	_on_player_inventory_changed(player.coins, player.xp, player.potions_used)
	var level_info: Dictionary = player.call("get_level_info")
	_on_player_level_changed(int(level_info["level"]), int(level_info["xp"]), int(level_info["required"]))
	# 等关卡碰撞进入物理空间后再按地面撒怪
	await get_tree().physics_frame
	await get_tree().physics_frame
	_spawn_owls()
	_spawn_spores()
	_spawn_stags()
	_spawn_lamp_shrooms()
	_spawn_boss()


func _process(_delta: float) -> void:
	if not _world_started:
		return
	_update_pet_exp_label()
	_update_pet_hud()


## 第二关开头的火狐先是敌人形态：击败后掉火狐蛋，玩家捡到蛋再孵化成可控玩家2。
## 敌人形态脚底 = 节点 y+16，放在首段地面 x≈300、顶 y=256 → 节点 y=240。
func _spawn_firefox_enemy() -> void:
	var fox_enemy := FIREFOX_ENEMY_SCENE.instantiate() as Node2D
	fox_enemy.name = "FoxSpiritEnemy"
	fox_enemy.global_position = Vector2(300.0, 240.0)
	# 敌人脚本死亡时自行在脚下生成 pet_firefox_egg，捡到后由玩家侧 PetManager 孵化成玩家2
	add_child(fox_enemy)


## 飞鸟群体：每组 2~3 只，参差散落——每只独立随机 x、飞行高度、初始帧与朝向，
## 不再在同一高度并排、姿态一致。
func _spawn_owls() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _g in OWL_GROUP_COUNT:
		var size := rng.randi_range(GROUP_MIN, GROUP_MAX)
		var center_x := rng.randf_range(500.0, 3200.0)
		for _i in size:
			var x := center_x + rng.randf_range(-130.0, 130.0)
			var ground_y := _probe_top_ground_y(x)
			if is_nan(ground_y):
				continue
			_random_serial += 1
			var owl := ICE_OWL_SCENE.instantiate() as Node2D
			owl.name = "IceOwl_%02d" % _random_serial
			# 飞行单位：各自不同高度（地面上空 55~140px），错落分布
			owl.position = Vector2(x, ground_y - rng.randf_range(55.0, 140.0))
			owl.connect("drop_requested", _spawn_owl_drop)
			add_child(owl)
			# 随机初始帧与朝向，避免同组姿态一致
			_scatter_pose(owl, rng)


## 蓝色孢子菇群体：每组 2~3 只，参差散落——每只独立随机 x 与初始帧/朝向，
## 并按各自落点重新探地面（斜坡上不再并排等高）。
func _spawn_spores() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _g in SPORE_GROUP_COUNT:
		var size := rng.randi_range(GROUP_MIN, GROUP_MAX)
		var center_x := rng.randf_range(900.0, 7000.0)
		for _i in size:
			var x := center_x + rng.randf_range(-150.0, 150.0)
			var ground_y := _probe_top_ground_y(x)
			if is_nan(ground_y):
				continue
			_random_serial += 1
			var spore := ICE_SPORE_SCENE.instantiate() as Node2D
			spore.name = "IceSpore_%02d" % _random_serial
			spore.position = Vector2(x, ground_y - 24.0)
			spore.connect("drop_requested", drop_spawner.spawn)
			add_child(spore)
			_scatter_pose(spore, rng)


## 给群怪随机初始 idle 帧与朝向，让同组姿态各异、不并排雷同。
func _scatter_pose(enemy: Node, rng: RandomNumberGenerator) -> void:
	# 用敌人自己的 SpriteFrames 数 idle 帧，随机停一帧（两者都有 _show_frame 接口）
	var sprite := enemy.get_node_or_null("Sprite") as AnimatedSprite2D
	if sprite != null and sprite.sprite_frames != null and enemy.has_method("_show_frame"):
		var n: int = sprite.sprite_frames.get_frame_count("idle")
		if n > 0:
			enemy.call("_show_frame", "idle", rng.randi_range(0, n - 1))
	# 随机朝向：两者都用 _facing 驱动 flip_h
	if enemy.get("_facing") != null:
		enemy.set("_facing", -1.0 if rng.randf() < 0.5 else 1.0)


## 霜角鹿：单独随机分布在各地面段（脚底 = 节点 y + 24）。
func _spawn_stags() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var placed: Array[float] = []
	for _i in STAG_COUNT:
		for _attempt in 30:
			var x := rng.randf_range(600.0, 8400.0)
			var too_close := false
			for px in placed:
				if absf(px - x) < 260.0:
					too_close = true
					break
			if too_close:
				continue
			var ground_y := _probe_top_ground_y(x)
			if is_nan(ground_y):
				continue
			_random_serial += 1
			var stag := ICE_STAG_SCENE.instantiate() as Node2D
			stag.name = "IceStag_%02d" % _random_serial
			stag.position = Vector2(x, ground_y - 24.0)
			stag.connect("drop_requested", drop_spawner.spawn)
			add_child(stag)
			placed.append(x)
			break


## 灯笼菇：第一只固定在关卡最开始，其余单独随机分布在地面（脚底 = 节点 y + 24），
## 彼此拉开距离，避免同时围攻。
func _spawn_lamp_shrooms() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var placed: Array[float] = []
	_place_lamp_shroom(LAMP_SHROOM_START_X, rng, placed)
	for _i in LAMP_SHROOM_COUNT - 1:
		for _attempt in 30:
			var x := rng.randf_range(1200.0, 8400.0)
			var too_close := false
			for px in placed:
				if absf(px - x) < 300.0:
					too_close = true
					break
			if too_close:
				continue
			_place_lamp_shroom(x, rng, placed)
			break


func _place_lamp_shroom(x: float, rng: RandomNumberGenerator, placed: Array[float]) -> void:
	var ground_y := _probe_top_ground_y(x)
	if is_nan(ground_y):
		return
	_random_serial += 1
	var shroom := LAMP_SHROOM_SCENE.instantiate() as Node2D
	shroom.name = "ForestLampShroom_%02d" % _random_serial
	shroom.position = Vector2(x, ground_y - 24.0)
	shroom.connect("drop_requested", drop_spawner.spawn)
	add_child(shroom)
	_scatter_pose(shroom, rng)
	var sprite := shroom.get_node_or_null("Sprite") as AnimatedSprite2D
	if sprite != null:
		sprite.flip_h = float(shroom.get("_facing")) > 0.0
	placed.append(x)


## 第二关 Boss 放在地图末端地面段（最后出现），脚底 = 节点 y + 48。
func _spawn_boss() -> void:
	var ground_y := _probe_top_ground_y(BOSS_X)
	if is_nan(ground_y):
		push_warning("Boss 落点未探到地面，退回固定 y=96")
		ground_y = 96.0
	boss = BOSS_SCENE.instantiate() as CharacterBody2D
	boss.name = "BossForestAncient"
	boss.global_position = Vector2(BOSS_X, ground_y - 48.0)
	boss.drop_requested.connect(drop_spawner.spawn)
	add_child(boss)
	if is_instance_valid(boss_label):
		boss_label.text = "第二关 Boss：幽林古树灵（地图末端）"


## 飞鸟在空中死亡时，掉落物不落在鸟尸正下方的平台，而是落在玩家当前所站平台。
## 用玩家脚底向下短射线取脚下的那层地形（不能用 _probe_top_ground_y：它会先命中上层平台）。
func _spawn_owl_drop(drop_table_id: String, _death_pos: Vector2, enemy_id: String, is_boss: bool) -> void:
	var drop_pos := _death_pos
	var ground_y := _probe_ground_below_player()
	if not is_nan(ground_y) and is_instance_valid(player):
		drop_pos = Vector2(player.global_position.x, ground_y)
	drop_spawner.spawn(drop_table_id, drop_pos, enemy_id, is_boss)


## 玩家脚底正下方的地面顶边（只找脚下这层，排除玩家1/玩家2本体）。
func _probe_ground_below_player() -> float:
	if not is_instance_valid(player):
		return NAN
	var space := get_world_2d().direct_space_state
	var from := player.global_position + Vector2(0.0, 16.0)   # 脚底 = 节点 y+20，从脚底上方起射
	var params := PhysicsRayQueryParameters2D.create(from, from + Vector2(0.0, 120.0), 3)
	params.collide_with_areas = false
	var exclude: Array[RID] = []
	for n in get_tree().get_nodes_in_group("players"):
		var body := n as PhysicsBody2D
		if body != null:
			exclude.append(body.get_rid())
	params.exclude = exclude
	var hit := space.intersect_ray(params)
	if hit.is_empty():
		return NAN
	return float(hit["position"].y)


## 长射线找地面：第二关地面由 TileMapLayer 生成，没有 Floors 分组。
func _probe_top_ground_y(x: float) -> float:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(
		Vector2(x, -600.0), Vector2(x, 900.0), 3)
	query.collide_with_areas = false
	if is_instance_valid(player):
		query.exclude = [player.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return float(hit["position"].y)


func _build_background() -> void:
	var parallax := ParallaxBackground.new()
	parallax.name = "TestBackground"
	parallax.layer = -1
	parallax.scroll_ignore_camera_zoom = true
	add_child(parallax)
	var layer := ParallaxLayer.new()
	layer.name = "BgDay"
	layer.motion_scale = Vector2(0.2, 0.12)
	parallax.add_child(layer)
	var sprite := Sprite2D.new()
	sprite.name = "BgDaySprite"
	sprite.texture = BG_FOREST_DAY
	sprite.centered = false
	sprite.position = Vector2(0.0, -16.0)
	layer.add_child(sprite)
	layer.motion_mirroring = Vector2(BG_FOREST_DAY.get_width(), 0.0)


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "TestHUD"
	add_child(canvas)
	game_hud = HUD_SCENE.instantiate() as Control
	game_hud.name = "StatusHUD"
	canvas.add_child(game_hud)
	# 调试说明
	var help := Label.new()
	help.name = "HelpLabel"
	help.position = Vector2(12.0, 120.0)
	help.text = "飞鸟/孢子菇各 2~3 只成群 · 鹿/灯笼菇随机 · Boss 在地图末端\nN=伤害Boss20  P=强制Boss二阶段"
	help.modulate = Color(1.0, 1.0, 1.0, 0.8)
	canvas.add_child(help)
	boss_label = Label.new()
	boss_label.name = "BossLabel"
	boss_label.position = Vector2(12.0, 160.0)
	canvas.add_child(boss_label)


func _on_player_health_changed(current: int, maximum: int) -> void:
	if is_instance_valid(hp_label):
		hp_label.text = "Momo 生命值：%d / %d" % [current, maximum]


func _on_player_stamina_changed(current: int, _maximum: int) -> void:
	pass


func _on_pet_spawned(pet: Node2D) -> void:
	pet_player = pet as MossPlayer2
	if not is_instance_valid(pet_player):
		return
	pet_player.health_changed.connect(_on_pet_health_changed)
	pet_player.stamina_changed.connect(_on_pet_stamina_changed)
	pet_player.notice_requested.connect(_on_player_notice)
	pet_player.died.connect(_on_player_died)


func _on_pet_health_changed(current: int, maximum: int) -> void:
	if is_instance_valid(pet_hp_label):
		pet_hp_label.text = "苔藓生命值：%d / %d" % [current, maximum]


func _on_pet_stamina_changed(current: int, _maximum: int) -> void:
	pass


func _update_pet_hud() -> void:
	pass


func _on_player_died() -> void:
	if is_instance_valid(failure_screen):
		return
	failure_screen = FAILURE_SCREEN_SCENE.instantiate() as CanvasLayer
	failure_screen.restart_requested.connect(_restart_test)
	failure_screen.home_requested.connect(_return_to_level_select)
	add_child(failure_screen)
	get_tree().paused = true


func _update_pet_exp_label() -> void:
	pass


func _on_player_inventory_changed(_coins: int, xp: int, _potions_used: int) -> void:
	_player_xp = xp
	_refresh_xp_label()


func _on_player_level_changed(level: int, xp: int, xp_required: int) -> void:
	_player_level = level
	_player_xp = xp
	_player_xp_required = xp_required
	_refresh_xp_label()


func _refresh_xp_label() -> void:
	if is_instance_valid(xp_label):
		xp_label.text = "Lv.%d 经验：%d / %d" % [_player_level, _player_xp, _player_xp_required]


func _on_player_notice(message: String) -> void:
	print("[提示] ", message)


func _unhandled_input(event: InputEvent) -> void:
	if not _world_started or not is_instance_valid(boss):
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_N:
		if boss.state != boss.State.DEATH:
			boss.take_damage(20, player.global_position, "调试")
	elif key.keycode == KEY_P:
		if boss.phase == 1 and boss.state != boss.State.DEATH:
			boss.set("hp", boss.phase2_hp)
			boss.health_changed.emit(boss.hp, boss.max_hp)
			boss.call("_enter_phase2")


func _restart_test() -> void:
	get_tree().paused = false
	if is_instance_valid(failure_screen):
		failure_screen.queue_free()
	failure_screen = null
	for child in get_children():
		child.queue_free()
	_ui_layer = null
	_world_started = false
	_random_serial = 0
	player = null
	pet_player = null
	integration_camera = null
	boss = null
	drop_spawner = null
	game_hud = null
	boss_label = null
	call_deferred("_start_test")


func _return_to_level_select() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_packed(LEVEL_SELECT_SCENE)
