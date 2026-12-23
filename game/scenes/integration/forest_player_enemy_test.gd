extends Node2D
## 新建的整合验收场景：原样实例化森林关卡、正式玩家和各类敌人。
## 不修改主场景、关卡源文件或原有测试场景。

const FOREST_SCENE := preload("res://scenes/forest_level/new_forest.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")
const BG_FOREST_DAY := preload("res://assets/backgrounds/Background_0.png")
const LEVEL_SELECT_SCENE := preload("res://scenes/ui/level_select.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const FAILURE_SCREEN_SCENE := preload("res://scenes/ui/failure_screen.tscn")

var player: CharacterBody2D
var pet_player: MossPlayer2
var integration_camera: Camera2D
var drop_spawner: Node2D
var game_hud: Control

# --- 摄像头竖向：按"地形层次"平缓跟随；斜坡连续起伏忽略；跳跃只吃很小比例 ---
const CAM_Y_DEADZONE := 28.0        # 站地高度死区：斜坡的连续小起伏(±28px)镜头不动
const CAM_Y_LAYER_RATE := 2.2       # 跨到新平台层次时的竖向跟随速率（平缓、不突然）
const CAM_Y_FALL_RATE := 5.0        # 玩家掉到镜头下方时的跟随速率（避免掉出画面）
const CAM_JUMP_RATIO := 0.25        # 跳跃离地时相机只吃 25% 抬升，镜头基本不跟着蹦
const CAM_X_DEADZONE := 96.0        # 水平死区：人物在此范围内左右移动，相机不动
const CAM_X_FOLLOW_RATE := 2.5      # 水平缓随速度（画面只微微移动）
const CAM_CLEAR_ADVANCE_RATE := 3.4 # 清怪后缓慢前移的速率：只比平时(2.5)快一点，不猛冲
const CAM_CLEAR_ADVANCE_DISTANCE := 120.0 # 清怪后镜头缓慢前移的有限距离（像素）
const CAM_SOLO_FREEZE_AFTER_CLEAR := true  # 清掉最后一个敌人后不猛冲，只缓慢前移一段距离
const COOP_MARGIN := 40.0           # 双人同屏时每个角色距画面边缘的最小留白（两人须同时在画面）

## 相机 y 上限（世界坐标，越小越高）：玩家跳到这个高度后镜头不再向上抬。
## 【实测记录】关卡最高可站立平台顶面 y=0（x≈4224 宝箱高台），玩家站立中心 y≈-20，
## 二段跳可达最高中心 y≈-126.6。原取 -20；按需求增大到 40，即"不动高度"再降低一截。
@export var cam_y_ceiling := 40.0

var _cam_ground_y := 0.0            # 相机跟随的"地面层次基准"（只在真正跨平台层次时更新）
var _cam_x_locked := false          # 右侧来敌人时锁定相机 x（右边界固定）
var _cam_lock_x := 0.0              # 锁定的相机中心 x
var _cam_clear_advance_active := false  # 清怪后的缓慢前移期：玩家静止也会前移一段有限距离
var _cam_clear_advance_target := 0.0    # 这段缓慢前移的目标相机 x（清怪瞬间位置 + 有限距离）

# --- 清怪闸门：当前波次还有活敌人时，挡住玩家继续向右前进 ---
const GATE_EDGE_INSET := 16.0       # 闸门放在可视区右缘内缩一点
var _enemy_spawner: Node            # 关卡 Enemy 节点上的波次刷怪器，闸门据此判断
var _advance_gate: StaticBody2D
var _advance_gate_shape: CollisionShape2D

var hp_label: Label
var player_stamina_label: Label
var pet_hp_label: Label
var pet_stamina_label: Label
var xp_label: Label
var enemy_label: Label
var slime_label: Label
var pet_exp_label: Label

var failure_screen: CanvasLayer

var _player_level := 1
var _player_xp := 0
var _player_xp_required := 0

var _ui_layer: CanvasLayer   # 开局展示游戏正式选关界面用的图层
var _world_started := false  # 点过第一关图标、开始搭测试世界


func _ready() -> void:
	# 正式整合：本场景由选关界面直接进入，启动即搭建关卡世界，不再自带封面/选关。
	_start_test()


## 搭建关卡世界：背景、地形、玩家、敌人和 HUD。
func _start_test() -> void:
	if _world_started:
		return
	_world_started = true
	if is_instance_valid(_ui_layer):
		_ui_layer.queue_free()
		_ui_layer = null

	_build_background()
	_build_hud()

	# 关卡原场景实例：Enemy 节点上挂着 enemy_spawner.gd，按波次从屏幕外刷怪；
	# 本脚本只负责玩家、相机、闸门与 HUD。
	var forest := FOREST_SCENE.instantiate()
	add_child(forest)
	_enemy_spawner = forest.get_node_or_null("Enemy") # 波次刷怪器，闸门据此判断

	drop_spawner = Node2D.new()
	drop_spawner.name = "TestDropSpawner"
	drop_spawner.set_script(DROP_SPAWNER_SCRIPT)
	drop_spawner.add_to_group("drop_spawner") # 供 enemy_spawner.gd 自动连接掉落
	add_child(drop_spawner)

	player = PLAYER_SCENE.instantiate() as CharacterBody2D
	player.name = "Player"
	player.position = Vector2(200.0, 252.0) # 森林测试地面顶面 y=272，玩家碰撞体高40
	# 第1、2 层地形碰撞 + 第8层（清怪闸门专用碰撞层，避免影响敌人/掉落/地面射线）
	player.collision_mask = 3 | (1 << 7)
	# 相机由本场景独占驱动（地形1:1跟随/跳跃30%/右边界锁定），禁用 player.gd 的中点抢相机
	player.set("external_camera_control", true)
	player.set("visual_scale_multiplier", 1.15) # 测试显示放大15%，不改变碰撞体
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

	# 清怪闸门：画面内还有活敌人时立起一道不可见墙，挡住玩家继续向右。
	_advance_gate = StaticBody2D.new()
	_advance_gate.name = "AdvanceGate"
	_advance_gate.collision_layer = 1 << 7 # 第8层，只有玩家 mask 包含它
	_advance_gate.collision_mask = 0
	_advance_gate_shape = CollisionShape2D.new()
	var gate_shape := RectangleShape2D.new()
	gate_shape.size = Vector2(40.0, 4000.0) # 足够高，跳不过去
	_advance_gate_shape.shape = gate_shape
	_advance_gate.add_child(_advance_gate_shape)
	add_child(_advance_gate)
	_advance_gate_shape.disabled = true

	# 相机不再挂在玩家身上（否则会紧贴人物）：本脚本在 _process 里单独驱动。
	integration_camera = Camera2D.new()
	integration_camera.name = "IntegrationCamera"
	integration_camera.position_smoothing_enabled = false
	integration_camera.offset = Vector2(0.0, -80.0)
	integration_camera.zoom = Vector2(0.85, 0.85) # 稍微拉远：单屏视野约放大 1.18 倍，人物视觉略小但更易观察走位
	# limit 限制的是"屏幕边缘"：左/右/下限取内容边界，站在最左/最右/最底时人物不再被推出画面；
	# 上限 -900：顶层平台脚底 y=-560，人物可见要求 limit_top ≤ 脚底-280 ≈ -840，留余量取 -900。
	integration_camera.limit_left = -500
	integration_camera.limit_top = -900
	integration_camera.limit_right = 10000 # 新关卡宽 9600px，右边界放宽让玩家走到最右侧时相机仍能跟随
	integration_camera.limit_bottom = 1300
	add_child(integration_camera)
	integration_camera.global_position = Vector2(player.global_position.x, player.global_position.y)
	_cam_ground_y = player.global_position.y
	integration_camera.make_current()

	_on_player_health_changed(player.health, player.max_health)
	_on_player_inventory_changed(player.coins, player.xp, player.potions_used)
	var level_info: Dictionary = player.call("get_level_info")
	_on_player_level_changed(int(level_info["level"]), int(level_info["xp"]), int(level_info["required"]))
	_update_pet_exp_label()


func _process(delta: float) -> void:
	if not _world_started:
		return # 还在选关界面，测试世界尚未生成
	_update_pet_exp_label()
	_update_pet_hud()
	# 先判定画面内是否有敌人（敌人从右缘外走入、进入画面才算），相机据此锁定右边界
	var enemies_in_view := _count_enemies_in_view()
	_update_camera(delta, enemies_in_view > 0)
	_update_advance_gate(enemies_in_view > 0)


## 画面内存活敌人数：由刷怪器统计（不含高台藤蔓投手）。
func _count_enemies_in_view() -> int:
	if _enemy_spawner != null and is_instance_valid(_enemy_spawner) \
			and _enemy_spawner.has_method("live_enemies_in_view"):
		return int(_enemy_spawner.call("live_enemies_in_view"))
	return 0


## 相机：
##  - 竖向：人物站在地面（含上下坡）时 1:1 跟随其 y，坡高度变化多少画面就移动多少，
##    地面占比不变；只有跳跃离地时才按起跳基准只上移跳跃高度的 30%。
##  - 水平：死区缓随，画面只微微移动；画面内出现第一个敌人(enemies_in_view)时锁定 x，
##    右边界固定，直到清空画面内敌人才继续前移。
func _update_camera(delta: float, enemies_in_view: bool) -> void:
	if not is_instance_valid(player) or integration_camera == null:
		return
	var px := player.global_position.x
	var py := player.global_position.y
	var on_floor := player.is_on_floor()

	# --- 竖向：按"地形层次"平缓跟随（不随斜坡/跳跃大幅上下）---
	# 关键：镜头跟的是"地面层次基准" _cam_ground_y，而不是玩家实时 y。
	# 只有真正跨平台层次（站地高度差超过死区）才更新基准，斜坡的连续起伏被死区过滤，
	# 跳上平台落地时基准用慢速趋近，不会"上移一大截"。
	if on_floor:
		var dy := py - _cam_ground_y
		if absf(dy) > CAM_Y_DEADZONE:
			# 真正跨了一个平台层次：把基准往玩家方向推一个死区量，剩余由 lerp 平缓补上
			_cam_ground_y = py - signf(dy) * CAM_Y_DEADZONE
	elif py > _cam_ground_y + CAM_Y_DEADZONE:
		# 玩家掉到基准下方（走低处/掉落）：基准跟随，避免掉出画面
		_cam_ground_y = py - CAM_Y_DEADZONE
	var target_y := _cam_ground_y
	if not on_floor and py < _cam_ground_y:
		# 跳跃离地：只在基准上吃很小比例抬升，镜头基本不动
		target_y = _cam_ground_y + (py - _cam_ground_y) * CAM_JUMP_RATIO
	# 高度上限：y 越小越高；站上最高平台（-20）后再跳，镜头不再上移
	if target_y < cam_y_ceiling:
		target_y = cam_y_ceiling

	# --- 水平：死区缓随 + 双人同屏钳制 + 敌人锁定 + 清怪后缓慢前移 ---
	var cam_x := integration_camera.global_position.x
	var partner_x := _partner_x()

	# 锁定/解锁状态切换
	if enemies_in_view and not _cam_x_locked:
		_cam_x_locked = true
		_cam_lock_x = cam_x       # 第一个敌人进入画面的瞬间锁定当前相机位置
		_cam_clear_advance_active = false
	elif not enemies_in_view:
		if _cam_x_locked and CAM_SOLO_FREEZE_AFTER_CLEAR:
			# 刚清空：不猛冲，只以略快于平时的速度缓慢前移一段有限距离（玩家静止也前移）。
			_cam_clear_advance_active = true
			_cam_clear_advance_target = cam_x + CAM_CLEAR_ADVANCE_DISTANCE
		_cam_x_locked = false

	# 先按玩家位置算基础目标
	var target_x := cam_x
	if _cam_x_locked:
		# 锁定：右边界不前进，但仍允许玩家往回走时相机左移（目标取两者较小值）
		var wanted := cam_x
		if px > cam_x + CAM_X_DEADZONE:
			wanted = px - CAM_X_DEADZONE
		elif px < cam_x - CAM_X_DEADZONE:
			wanted = px + CAM_X_DEADZONE
		target_x = minf(wanted, _cam_lock_x)
	elif _cam_clear_advance_active:
		# 清怪收尾：镜头朝"清怪瞬间位置 + 有限距离"缓慢推进，玩家原地不动也会前移一段；
		# 若玩家往左走远则取消这次前移，回到普通死区跟随。
		target_x = _cam_clear_advance_target
		if px < cam_x - CAM_X_DEADZONE:
			_cam_clear_advance_active = false
			target_x = px + CAM_X_DEADZONE
	else:
		if px > cam_x + CAM_X_DEADZONE:
			target_x = px - CAM_X_DEADZONE
		elif px < cam_x - CAM_X_DEADZONE:
			target_x = px + CAM_X_DEADZONE

	# 双人同屏钳制：玩家1 与宠物须同时在画面内。
	# 谁先走到画面边缘，镜头就跟到"另一个还勉强在画面里"为止，不再继续前进。
	if not is_nan(partner_x):
		var half_w := get_viewport_rect().size.x / integration_camera.zoom.x * 0.5
		var lo := maxf(px, partner_x) - half_w + COOP_MARGIN   # 右边的人不越过右缘
		var hi := minf(px, partner_x) + half_w - COOP_MARGIN   # 左边的人不越过左缘
		if lo <= hi:
			target_x = clampf(target_x, lo, hi)
		else:
			# 两人距离超过单屏：取中点，保证都在画面（player.gd 的距离约束一般不会到这里）
			target_x = (px + partner_x) * 0.5
		# 敌人锁定时右边界优先：钳制后不得比锁定位更靠右（画面固定要求优先于双人跟随）
		if _cam_x_locked:
			target_x = minf(target_x, _cam_lock_x)

	# 水平速率：清怪后的缓慢前移段只用略快于平时的速率；
	# 到达前移目标（或被同屏钳制停住）后恢复普通慢随，不会一直快速移动。
	var x_rate := CAM_X_FOLLOW_RATE
	if _cam_clear_advance_active:
		if cam_x >= _cam_clear_advance_target - 0.5 or target_x <= cam_x + 0.5:
			_cam_clear_advance_active = false
		else:
			x_rate = CAM_CLEAR_ADVANCE_RATE
	var blend_x := 1.0 - exp(-x_rate * delta)
	# 竖向：跨层次用慢速(平缓不突然)；玩家掉到镜头下方时用较快速率避免掉出画面
	var y_rate := CAM_Y_FALL_RATE if py > integration_camera.global_position.y + CAM_Y_DEADZONE else CAM_Y_LAYER_RATE
	var blend_y := 1.0 - exp(-y_rate * delta)
	var new_pos := Vector2(
		lerpf(cam_x, target_x, blend_x),
		lerpf(integration_camera.global_position.y, target_y, blend_y))
	integration_camera.global_position = new_pos


## 当前同屏伙伴（宠物）的 x；宠物已孵化取宠物，孵化中取蛋位置，否则 NAN。
func _partner_x() -> float:
	if not is_instance_valid(player):
		return NAN
	var manager := player.get_node_or_null("PetManager")
	if manager == null:
		return NAN
	var pet := manager.get("active_pet") as Node2D
	if is_instance_valid(pet):
		return pet.global_position.x
	if manager.has_method("is_hatching") and bool(manager.call("is_hatching")) \
			and manager.has_method("hatch_camera_target"):
		var target: Variant = manager.call("hatch_camera_target")
		if target is Vector2:
			return (target as Vector2).x
	return NAN


## 清怪闸门：画面内出现敌人时把不可见墙立在可视区右缘，
## 玩家被挡住无法越过右边界；画面内敌人清空后放行。敌人从屏外走来会穿过墙（墙只挡玩家）。
func _update_advance_gate(enemies_in_view: bool) -> void:
	if _advance_gate == null or _advance_gate_shape == null or integration_camera == null:
		return
	if not is_instance_valid(player) or not enemies_in_view:
		_advance_gate_shape.disabled = true
		return
	# 立在可视区右缘（内缩一点），把人物挡在当前画面内。
	var view_size := get_viewport_rect().size / integration_camera.zoom
	var center := integration_camera.global_position + integration_camera.offset
	var right_edge := center.x + view_size.x * 0.5
	_advance_gate.global_position = Vector2(right_edge - GATE_EDGE_INSET, center.y)
	_advance_gate_shape.disabled = false


## 测试场景背景：Background_0 做一层远景视差，人物移动时只轻微位移，不会像静态贴图一样死板。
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
	# Background_0 高416；放在 y=-16 时覆盖开局镜头（约 y=-8~352），也能铺到地面线 y=272 以下。
	sprite.position = Vector2(0.0, -16.0)
	layer.add_child(sprite)
	# 横向平铺镜像，覆盖整张 6528 宽的地图
	layer.motion_mirroring = Vector2(BG_FOREST_DAY.get_width(), 0.0)



func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "TestHUD"
	add_child(canvas)
	game_hud = HUD_SCENE.instantiate() as Control
	game_hud.name = "StatusHUD"
	canvas.add_child(game_hud)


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
	if is_instance_valid(failure_screen):
		return
	failure_screen = FAILURE_SCREEN_SCENE.instantiate() as CanvasLayer
	failure_screen.restart_requested.connect(_restart_test)
	failure_screen.home_requested.connect(_return_to_level_select)
	add_child(failure_screen)
	get_tree().paused = true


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
	get_tree().paused = false
	if is_instance_valid(failure_screen):
		failure_screen.queue_free()
	failure_screen = null
	for child in get_children():
		child.queue_free()
	_ui_layer = null
	_world_started = false
	_player_level = 1
	_player_xp = 0
	_player_xp_required = 0
	_cam_ground_y = 0.0
	_cam_x_locked = false
	_cam_lock_x = 0.0
	_cam_clear_advance_active = false
	_cam_clear_advance_target = 0.0
	_enemy_spawner = null
	_advance_gate = null
	_advance_gate_shape = null
	player = null
	pet_player = null
	integration_camera = null
	drop_spawner = null
	game_hud = null
	call_deferred("_start_test")


func _return_to_level_select() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_packed(LEVEL_SELECT_SCENE)
