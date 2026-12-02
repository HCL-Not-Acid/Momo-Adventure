extends Node2D
## 新建的整合验收场景：原样实例化森林关卡、正式玩家和孢子菇。
## 不修改主场景、关卡源文件或原有测试场景。

const FOREST_SCENE := preload("res://scenes/forest_level/new_forest.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const SPORE_SCENE := preload("res://scenes/enemies/spore_enemy.tscn")
const SLIME_SCENE := preload("res://scenes/enemies/slime_enemy.tscn")
const BOAR_SCENE := preload("res://scenes/enemies/boar_enemy.tscn")
const VINE_SCENE := preload("res://scenes/enemies/vine_lobber_enemy.tscn")
const PET_MOSS_SCENE := preload("res://scenes/enemies/pet_moss_enemy.tscn")
const ICE_OWL_SCENE := preload("res://scenes/enemies/ice_owl_enemy.tscn")
const ICE_STAG_SCENE := preload("res://scenes/enemies/ice_stag_enemy.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")
const BG_FOREST_DAY := preload("res://assets/backgrounds/bg_forest_day.png")
const MAIN_MENU_SCENE := preload("res://scenes/ui/main_menu.tscn")
const LEVEL_SELECT_SCENE := preload("res://scenes/ui/level_select.tscn")

var player: CharacterBody2D
var pet_player: MossPlayer2
var integration_camera: Camera2D
var enemy: SporeEnemy
var slime: SlimeEnemy
var pet_moss: PetMossEnemy
var drop_spawner: Node2D

var hp_label: Label
var player_stamina_label: Label
var pet_hp_label: Label
var pet_stamina_label: Label
var xp_label: Label
var enemy_label: Label
var slime_label: Label
var pet_exp_label: Label

var restart_panel: PanelContainer
var restart_button: Button

var _player_level := 1
var _player_xp := 0
var _player_xp_required := 0

# --- 随机补怪：四种小怪（孢子菇/史莱姆/棘背野猪/苔蔓投手）均匀轮流刷，覆盖整张地图的地面段 ---
const RANDOM_ENEMIES_PER_SEGMENT := 1 # 每个可站立地面段至少尝试生成一只
const RANDOM_ENEMY_MAX_COUNT := 24
const RANDOM_ENEMY_MIN_GAP := 220.0

var _random_enemy_serial := 0
var _ui_layer: CanvasLayer   # 开局展示游戏正式选关界面用的图层
var _world_started := false  # 点过第一关图标、开始搭测试世界


func _ready() -> void:
	_show_main_menu()


## 开局先展示游戏封面（原样实例化 main_menu.tscn），点"开始游戏"再进选关界面。
func _show_main_menu() -> void:
	var menu := _swap_ui(MAIN_MENU_SCENE)
	var start := menu.find_child("StartBtn", true, false) as Control
	if start == null:
		_show_level_select() # 找不到开始按钮就直接进选关，避免卡在封面
		return
	# 封面原本是 change_scene_to_file 跳到选关场景，这里改成在测试场景内部切换
	for conn in start.gui_input.get_connections():
		start.gui_input.disconnect(conn["callable"])
	start.gui_input.connect(_on_cover_start_gui_input)


func _on_cover_start_gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_show_level_select()


## 选关界面（原样实例化 level_select.tscn）：三张关卡卡片原本跳转空的 main.tscn，这里改接成本测试场景。
func _show_level_select() -> void:
	var screen := _swap_ui(LEVEL_SELECT_SCENE)
	for card_name in ["Level1", "Level2", "Level3"]:
		var card := screen.find_child(card_name, true, false) as BaseButton
		if card == null:
			continue
		for conn in card.pressed.get_connections():
			card.pressed.disconnect(conn["callable"])
		card.pressed.connect(_start_test)
	# "退出"按钮原本跳回 main_menu 场景，这里改成回到封面界面
	var back := screen.find_child("BackBtn", true, false) as BaseButton
	if back != null:
		for conn in back.pressed.get_connections():
			back.pressed.disconnect(conn["callable"])
		back.pressed.connect(_show_main_menu)


## 替换整块 UI 层（封面 / 选关共用），返回新界面根节点。
func _swap_ui(scene: PackedScene) -> Control:
	if is_instance_valid(_ui_layer):
		_ui_layer.queue_free()
		_ui_layer = null
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "StartScreenLayer"
	_ui_layer.layer = 10 # 盖在游戏世界与 HUD 之上
	add_child(_ui_layer)
	var screen := scene.instantiate() as Control
	_ui_layer.add_child(screen)
	return screen


## 点关卡图标后：收起选关界面，按原来的方式搭背景、地形、玩家、敌人和 HUD。
func _start_test() -> void:
	if _world_started:
		return
	_world_started = true
	if is_instance_valid(_ui_layer):
		_ui_layer.queue_free()
		_ui_layer = null

	_build_background()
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
	player.stamina_changed.connect(_on_player_stamina_changed)
	player.inventory_changed.connect(_on_player_inventory_changed)
	player.level_changed.connect(_on_player_level_changed)
	player.notice_requested.connect(_on_player_notice)
	player.died.connect(_on_player_died)
	add_child(player)
	var pet_manager := player.get_node("PetManager")
	pet_manager.connect("pet_spawned", _on_pet_spawned)

	integration_camera = Camera2D.new()
	integration_camera.name = "IntegrationCamera"
	integration_camera.position_smoothing_enabled = false
	integration_camera.offset = Vector2(0.0, -80.0)
	integration_camera.zoom = Vector2(0.85, 0.85) # 稍微拉远：单屏视野约放大 1.18 倍，人物视觉略小但更易观察走位
	# limit 限制的是"屏幕边缘"（含 offset 后的屏幕中心被夹在 limit 内圈）。
	# 实测 level_forest 内容包围盒：x -500~6619、y -311~1163（含贴图），
	# 视口 640x360（半宽320/半高180），offset 上移 80。
	# 左/右/下限取内容边界：站在最左（x≈-407）/最右（x≈6550）/最底时人物不再被推出画面，
	# 地图边缘内容也不再被裁掉；上限保持 -900：顶层平台脚底 y=-560，
	# 人物可见要求 limit_top ≤ 脚底-280 ≈ -840，留余量取 -900。
	integration_camera.limit_left = -500
	integration_camera.limit_top = -900
	integration_camera.limit_right = 10000 # 新关卡宽 9600px，右边界放宽让玩家走到最右侧时相机仍能跟随
	integration_camera.limit_bottom = 1300
	player.add_child(integration_camera)
	integration_camera.make_current()

	enemy = SPORE_SCENE.instantiate() as SporeEnemy
	enemy.name = "SporeEnemy"
	enemy.position = Vector2(1450.0, 272.0) # F05 地面（x1280~1680），离开局地面 F01 隔了两段
	enemy.drop_requested.connect(drop_spawner.spawn)
	add_child(enemy)

	slime = SLIME_SCENE.instantiate() as SlimeEnemy
	slime.name = "SlimeEnemy"
	slime.position = Vector2(1800.0, 256.0) # F06 地面（x1680~1920），顶面 y=272
	slime.drop_requested.connect(drop_spawner.spawn)
	add_child(slime)

	# 固定放置的苔藓敌人只生成一次；随机刷怪类型中不包含苔藓敌人。
	pet_moss = PET_MOSS_SCENE.instantiate() as PetMossEnemy
	pet_moss.name = "PetMossEnemy"
	pet_moss.position = Vector2(800.0, 256.0) # F02 地面，脚底对齐 y=272
	pet_moss.drop_requested.connect(drop_spawner.spawn)
	add_child(pet_moss)

	_on_player_health_changed(player.health, player.max_health)
	_on_player_inventory_changed(player.coins, player.xp, player.potions_used)
	var level_info: Dictionary = player.call("get_level_info")
	_on_player_level_changed(int(level_info["level"]), int(level_info["xp"]), int(level_info["required"]))
	_update_pet_exp_label()
	# 等关卡碰撞进入物理空间后再按地面段刷怪。
	await get_tree().physics_frame
	_spawn_random_enemies()
	_spawn_ice_enemies()


func _process(_delta: float) -> void:
	if not _world_started:
		return # 还在选关界面，测试世界尚未生成
	_update_pet_exp_label()
	_update_pet_hud()


## 在整张地图的地面段上随机撒怪，四种小怪按 i%4 轮换均匀分布。
func _spawn_random_enemies() -> void:
	var floors := find_child("Floors", true, false)
	if floors == null:
		return
	# 合并后关卡把地面段写成 Floors/F*、J* 分组（Node2D + StaticBody2D），
	# 这里按碰撞形状几何收集每个分组的可站立矩形，跳过窄条和竖直墙柱。
	var spans: Array[Rect2] = []
	for child in floors.get_children():
		var rect := _merged_shape_rect(child)
		if rect.size.x < 120.0 or rect.size.y > 48.0:
			continue
		spans.append(rect)
	if spans.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# 随机打乱地面段顺序，避免每次测试的敌人分布完全相同。
	var order: Array[int] = []
	for i in spans.size():
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap

	var placed: Array[Vector2] = []
	# 固定摆放的怪也算已占用，避免随机补怪和它们叠在一起。
	if is_instance_valid(enemy):
		placed.append(enemy.global_position + Vector2(0.0, 32.0))
	if is_instance_valid(slime):
		placed.append(slime.global_position + Vector2(0.0, 16.0))
	if is_instance_valid(pet_moss):
		placed.append(pet_moss.global_position + Vector2(0.0, 16.0))
	var spawn_x := player.global_position.x if is_instance_valid(player) else 0.0
	# 遍历所有可站立地面段，优先让每段至少有一只；长地面段可再补一只，最多 24 只。
	# 类型按孢子菇/史莱姆/野猪/投手轮换。苔藓敌人仅由 _start_test() 固定生成一次。
	var type_cursor := 0
	var placed_count := 0
	for si in order:
		if placed_count >= RANDOM_ENEMY_MAX_COUNT:
			break
		var span: Rect2 = spans[si]
		# 出生点所在地面留作安全区，其余地图区域都参与刷怪。
		if span.position.x <= spawn_x and spawn_x <= span.end.x:
			continue
		var segment_count := RANDOM_ENEMIES_PER_SEGMENT
		if span.size.x >= 560.0:
			segment_count += 1
		for _slot in segment_count:
			if placed_count >= RANDOM_ENEMY_MAX_COUNT:
				break
			var spawned := false
			for _attempt in 40:
				var x := rng.randf_range(span.position.x + 40.0, span.end.x - 40.0)
				var ground_y := _probe_ground_y(x, span.position.y)
				if is_nan(ground_y) or _has_enemy_near(placed, x, ground_y):
					continue
				_random_enemy_serial += 1
				var node := _spawn_random_enemy(x, ground_y, type_cursor)
				var landed := false
				for _i in 12:
					await get_tree().physics_frame
					if not is_instance_valid(node):
						break
					if (node as CharacterBody2D).is_on_floor():
						landed = true
						break
				if not landed:
					if is_instance_valid(node):
						node.queue_free()
					continue
				placed.append(Vector2(x, ground_y))
				type_cursor += 1
				placed_count += 1
				spawned = true
				break
			if not spawned:
				break


## 新增两种冰雪敌人：雪鸟（飞行）与霜角鹿（地面）。
## 前方 x≈520/820 各固定放一只方便开局验收，其余在整张 9600px 地图上随机撒。
func _spawn_ice_enemies() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var spots: Array[float] = []
	# 靠前位置各放一只：先雪鸟、后霜角鹿
	for front_x in [520.0, 820.0]:
		var front_y := _probe_ground_y_for_ice(front_x)
		if is_nan(front_y):
			continue
		_spawn_one_ice_enemy(front_x, front_y, front_x == 520.0)
		spots.append(front_x)
	# 其余 6 只随机分布在整张地图，两种类型交替，彼此至少隔 260px
	for i in 6:
		for _attempt in 30:
			var x := rng.randf_range(1200.0, 9200.0)
			var too_close := false
			for sx in spots:
				if absf(sx - x) < 260.0:
					too_close = true
					break
			if too_close:
				continue
			var ground_y := _probe_ground_y_for_ice(x)
			if is_nan(ground_y):
				continue
			_spawn_one_ice_enemy(x, ground_y, i % 2 == 0)
			spots.append(x)
			break


## 长射线找地面：新关卡是 TileMapLayer，没有 Floors 分组，单独用射线取落点。
func _probe_ground_y_for_ice(x: float) -> float:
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


func _spawn_one_ice_enemy(x: float, ground_y: float, is_owl: bool) -> void:
	_random_enemy_serial += 1
	var node: Node2D
	if is_owl:
		var owl := ICE_OWL_SCENE.instantiate() as Node2D
		owl.name = "IceOwl_%02d" % _random_enemy_serial
		# 飞行怪不参与地形碰撞，出生高度设在地面上空 80px 的盘旋层
		owl.position = Vector2(x, ground_y - 80.0)
		node = owl
	else:
		var stag := ICE_STAG_SCENE.instantiate() as Node2D
		stag.name = "IceStag_%02d" % _random_enemy_serial
		# 霜角鹿碰撞体 48x48，脚底 = 节点 y + 24
		stag.position = Vector2(x, ground_y - 24.0)
		node = stag
	node.connect("drop_requested", drop_spawner.spawn)
	add_child(node)


func _has_enemy_near(placed: Array[Vector2], x: float, y: float) -> bool:
	for other in placed:
		if absf(other.x - x) < RANDOM_ENEMY_MIN_GAP and absf(other.y - y) < 80.0:
			return true
	return false


## 合并一个地面分组下所有碰撞形状的全局矩形（无旋转假设，与关卡写法一致）。
func _merged_shape_rect(group: Node) -> Rect2:
	var combined := Rect2()
	var found := false
	for shape_node in group.find_children("*", "CollisionShape2D", true, false):
		var cs := shape_node as CollisionShape2D
		if cs == null or cs.shape == null:
			continue
		var size := Vector2.ZERO
		if cs.shape is RectangleShape2D:
			size = (cs.shape as RectangleShape2D).size
		elif cs.shape is CapsuleShape2D:
			var capsule := cs.shape as CapsuleShape2D
			size = Vector2(capsule.radius * 2.0, capsule.height)
		elif cs.shape is CircleShape2D:
			var circle := cs.shape as CircleShape2D
			size = Vector2.ONE * circle.radius * 2.0
		if size == Vector2.ZERO:
			continue
		size *= cs.global_scale
		var rect := Rect2(cs.global_position - size * 0.5, size)
		combined = rect if not found else combined.merge(rect)
		found = true
	return combined


## 从地面段表面向下打一条射线，返回真实碰撞面高度；没有地形时返回 NAN。
## 射程放宽到 240：部分分组的外接矩形顶面高于实际站立面（组内含内嵌几何），短射线会探空。
func _probe_ground_y(x: float, surface_y: float) -> float:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(
		Vector2(x, surface_y - 16.0), Vector2(x, surface_y + 240.0), 3)
	query.collide_with_areas = false
	if is_instance_valid(player):
		query.exclude = [player.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return float(hit["position"].y)


## 按类型撒怪：0 孢子菇 / 1 史莱姆 / 2 棘背野猪 / 3 苔蔓投手，脚底统一贴合真实地面。
## 返回生成的节点，供调用方做落地验证。
func _spawn_random_enemy(x: float, ground_y: float, type_index: int) -> Node2D:
	var enemy_node: Node2D
	match type_index % 4:
		0:
			var spore := SPORE_SCENE.instantiate() as SporeEnemy
			spore.name = "RandomSpore_%02d" % _random_enemy_serial
			spore.position = Vector2(x, ground_y - 34.0) # 孢子菇碰撞体 64x64，脚底 = 节点 y + 32
			enemy_node = spore
		1:
			var slime_enemy := SLIME_SCENE.instantiate() as SlimeEnemy
			slime_enemy.name = "RandomSlime_%02d" % _random_enemy_serial
			slime_enemy.position = Vector2(x, ground_y - 18.0) # 史莱姆碰撞体 32x32，脚底 = 节点 y + 16
			enemy_node = slime_enemy
		2:
			var boar := BOAR_SCENE.instantiate() as BoarEnemy
			boar.name = "RandomBoar_%02d" % _random_enemy_serial
			boar.position = Vector2(x, ground_y - 24.0) # 野猪碰撞体 48x48，脚底 = 节点 y + 24
			enemy_node = boar
		_:
			var vine := VINE_SCENE.instantiate() as VineLobberEnemy
			vine.name = "RandomVine_%02d" % _random_enemy_serial
			vine.position = Vector2(x, ground_y - 24.0) # 投手碰撞体 48x48，脚底 = 节点 y + 24
			enemy_node = vine
	enemy_node.connect("drop_requested", drop_spawner.spawn)
	add_child(enemy_node)
	return enemy_node


## 测试场景背景：bg_forest_day 做一层远景视差，人物移动时只轻微位移，不会像静态贴图一样死板。
func _build_background() -> void:
	var parallax := ParallaxBackground.new()
	parallax.name = "TestBackground"
	parallax.layer = -1 # 压在世界画布下面，地形、角色、掉落物始终盖在背景上
	parallax.scroll_ignore_camera_zoom = true
	add_child(parallax)

	var layer := ParallaxLayer.new()
	layer.name = "BgForestDay"
	# 0.2 / 0.12：远景色，比地形慢很多，跑动时背景只挪一点点，产生"人在动"的相对位移
	layer.motion_scale = Vector2(0.2, 0.12)
	parallax.add_child(layer)

	var sprite := Sprite2D.new()
	sprite.name = "BgForestDaySprite"
	sprite.texture = BG_FOREST_DAY
	sprite.centered = false
	# 相机横向 scroll 最小为 0（limit_left=0），所以从 x=0 起铺；
	# 纵向放到 -200，保证镜头跟到最高层/最低层时上下都不露空
	sprite.position = Vector2(0.0, -200.0)
	layer.add_child(sprite)
	# 横向平铺镜像，覆盖整张 6528 宽的地图
	layer.motion_mirroring = Vector2(BG_FOREST_DAY.get_width(), 0.0)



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
	player_stamina_label = Label.new()
	rows.add_child(player_stamina_label)
	pet_hp_label = Label.new()
	rows.add_child(pet_hp_label)
	pet_stamina_label = Label.new()
	rows.add_child(pet_stamina_label)
	var controls_label := Label.new()
	controls_label.text = "玩家2：方向键移动/跳跃｜小键盘4拾取 5普攻 6技能"
	controls_label.add_theme_font_size_override("font_size", 12)
	rows.add_child(controls_label)
	xp_label = Label.new()
	rows.add_child(xp_label)
	pet_exp_label = Label.new()
	rows.add_child(pet_exp_label)


	restart_panel = PanelContainer.new()
	restart_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	restart_panel.position = Vector2(-150.0, -44.0)
	restart_panel.custom_minimum_size = Vector2(300.0, 88.0)
	restart_panel.visible = false
	canvas.add_child(restart_panel)

	var restart_rows := VBoxContainer.new()
	restart_panel.add_child(restart_rows)
	var death_label := Label.new()
	death_label.text = "队伍失败"
	death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	restart_rows.add_child(death_label)
	restart_button = Button.new()
	restart_button.text = "重新开始测试"
	restart_button.pressed.connect(_restart_test)
	restart_rows.add_child(restart_button)


func _on_player_health_changed(current: int, maximum: int) -> void:
	if is_instance_valid(hp_label):
		hp_label.text = "Momo 生命值：%d / %d" % [current, maximum]


func _on_player_stamina_changed(current: int, maximum: int) -> void:
	if is_instance_valid(player_stamina_label):
		player_stamina_label.text = "Momo 精力：%d / %d" % [current, maximum]


func _on_pet_spawned(pet: Node2D) -> void:
	pet_player = pet as MossPlayer2
	if not is_instance_valid(pet_player):
		return
	pet_player.health_changed.connect(_on_pet_health_changed)
	pet_player.stamina_changed.connect(_on_pet_stamina_changed)
	pet_player.notice_requested.connect(_on_player_notice)
	pet_player.died.connect(_on_player_died)
	_on_pet_health_changed(pet_player.health, pet_player.max_health)
	_on_pet_stamina_changed(pet_player.stamina, MossPlayer2.MAX_STAMINA)


func _on_pet_health_changed(current: int, maximum: int) -> void:
	if is_instance_valid(pet_hp_label):
		pet_hp_label.text = "苔藓生命值：%d / %d" % [current, maximum]


func _on_pet_stamina_changed(current: int, maximum: int) -> void:
	if is_instance_valid(pet_stamina_label):
		pet_stamina_label.text = "苔藓精力：%d / %d" % [current, maximum]


func _update_pet_hud() -> void:
	if not is_instance_valid(pet_player):
		if is_instance_valid(pet_hp_label):
			pet_hp_label.text = "玩家 2：等待苔藓蛋孵化"
		if is_instance_valid(pet_stamina_label):
			pet_stamina_label.text = ""


func _on_player_died() -> void:
	restart_panel.visible = true
	restart_button.grab_focus()


func _update_pet_exp_label() -> void:
	if not is_instance_valid(player) or not is_instance_valid(pet_exp_label):
		return
	var manager := player.get_node_or_null("PetManager")
	if manager == null or not manager.has_method("get_exp_info"):
		pet_exp_label.text = "灵宠经验：—"
		return
	var info: Dictionary = manager.call("get_exp_info")
	if bool(info["maxed"]):
		pet_exp_label.text = "灵宠经验：MAX（阶段 3）"
	else:
		pet_exp_label.text = "灵宠经验：%d / %d（阶段 %d）" % [info["exp"], info["required"], info["stage"]]


func _on_player_inventory_changed(_coins: int, xp: int, _potions_used: int) -> void:
	_player_xp = xp
	_refresh_xp_label()


func _on_player_level_changed(level: int, xp: int, xp_required: int) -> void:
	_player_level = level
	_player_xp = xp
	_player_xp_required = xp_required
	_refresh_xp_label()


func _refresh_xp_label() -> void:
	if not is_instance_valid(xp_label):
		return
	if _player_xp_required <= 0:
		xp_label.text = "Lv.%d 经验：已满级" % _player_level
		return
	xp_label.text = "Lv.%d 经验：%d / %d" % [_player_level, _player_xp, _player_xp_required]


## HUD 不再显示提示文字（拾取/调试提示），改为打到控制台，避免反馈丢失。
func _on_player_notice(message: String) -> void:
	print("[提示] ", message)


## 调试键（仅测试场景，不属于正式设定）：P 直接给宠物 +50 经验，便于快速验收进化。
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode != KEY_P and key.physical_keycode != KEY_P:
		return
	_debug_add_pet_exp()


func _debug_add_pet_exp() -> void:
	if not is_instance_valid(player):
		return
	var manager := player.get_node_or_null("PetManager")
	if manager == null or not manager.has_method("add_pet_exp"):
		return
	if not is_instance_valid(manager.get("active_pet")):
		_on_player_notice("调试：先拾取宠物蛋并按 E 孵化")
		return
	var stage_before := int(manager.get("pet_stage"))
	manager.call("add_pet_exp", 50)
	var info: Dictionary = manager.call("get_exp_info")
	if int(info["stage"]) > stage_before:
		_on_player_notice("调试：宠物进化为阶段 %d（经验已清零）" % int(info["stage"]))
	elif bool(info["maxed"]):
		_on_player_notice("调试：宠物已满级")
	else:
		_on_player_notice("调试：宠物 +50 经验（%d / %d，阶段 %d）" % [info["exp"], info["required"], info["stage"]])


func _restart_test() -> void:
	get_tree().reload_current_scene()
