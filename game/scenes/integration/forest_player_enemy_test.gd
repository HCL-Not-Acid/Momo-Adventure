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
const BOSS_MOSS_SCENE := preload("res://scenes/enemies/boss_moss_guardian.tscn")
const RESULTS_SCREEN_SCENE := preload("res://scenes/forest_level/Results_Screen.tscn")
const BOSS_FOOT_OFFSET := 48.0        # 第一关 Boss 碰撞体 96 高，脚底 = 节点 y + 48

var player: CharacterBody2D
var pet_player: MossPlayer2
var integration_camera: Camera2D
var drop_spawner: Node2D
var game_hud: Control
var boss: CharacterBody2D
var _boss_spawned := false
var _boss_defeated := false
var _boss_trigger_x := 9088.0          # 关卡末端 Boss 触发点（取场景 Enemy/Boss/BossTrigger）
var _boss_born := Vector2(9904.0, 88.0) # 关卡末端 Boss 出生点（取场景 Enemy/Boss/BossBorn）
var _player1_spawn := Vector2(200.0, 252.0) # 玩家1出生点（取场景根 Player1）
var _results_screen: CanvasLayer = null # 击败 Boss 后的通关卡片

# --- 相机状态机：EXPLORE 缓随 / TRANSITION_IN 缓动进房 / LOCKED 完全固定机位 / CLEARED_PAUSE / CLEARED_ADVANCE ---
enum CamState { EXPLORE, TRANSITION_IN, LOCKED, CLEARED_PAUSE, CLEARED_ADVANCE }

const CAM_ENTRY_Y := 256.0          # 玩家进场时相机初始高度（世界坐标 y，不跟随玩家出生 y）
const CAM_Y_DEADZONE := 28.0        # 探索态竖向：站地高度死区（斜坡连续小起伏镜头不动）
const CAM_JUMP_RATIO := 0.25        # 探索态竖向：跳跃离地时相机只吃 25% 抬升
const CAM_X_DEADZONE := 80.0        # 探索态水平死区：人物/两人中点在此范围内镜头不追
const CAM_X_SMOOTH_TIME := 0.36     # 探索态水平 SmoothDamp 平滑时间（临界阻尼，无过冲）
const CAM_Y_SMOOTH_TIME := 0.50     # 探索态竖向 SmoothDamp 平滑时间
const CAM_TRANSITION_SPEED := 150.0    # 进房滑行时长 = 位移 / 该速度，再夹在 MIN/MAX 之间（带初速度衔接的 Hermite 缓动）
const CAM_TRANSITION_MIN_TIME := 0.85  # 进房滑行最短时长
const CAM_TRANSITION_MAX_TIME := 1.50  # 进房滑行最长时长
const CAM_CLEAR_PAUSE_TIME := 0.40  # 清怪后短暂停顿
const CAM_CLEAR_ADVANCE_SPEED := 160.0 # 清怪收尾二维缓动时长 = 位移 / 该速度 + SETTLE，再夹在 MIN/MAX 之间
const CAM_CLEAR_ADVANCE_SETTLE := 0.20 # 清怪收尾二维缓动基础时长
const CAM_CLEAR_ADVANCE_TIME_MIN := 0.70 # 清怪收尾二维缓动最短时长
const CAM_CLEAR_ADVANCE_TIME_MAX := 1.35 # 清怪收尾二维缓动最长时长
const CAM_CLEAR_ADVANCE_DISTANCE := 120.0 # 清怪后自动前移的理想距离（像素；实际落点会按玩家站位/探索稳态收放）
const COOP_MARGIN := 40.0           # 双人同屏时每个角色中心距画面边缘的最小留白
const COOP_VERTICAL_MARGIN := 44.0  # 玩家2 与玩家1 不同高度层时，镜头为她保留的画面留白
const ROOM_ENTRY_MARGIN := 57.0     # 进房触发时两人中心距新画面边缘的最小距离（同时保证都在闸门内侧）
const GATE_HALF_WIDTH := 18.0       # 闸门半宽（只挡玩家/灵宠）
const GATE_EDGE_INSET := 28.0       # 闸门中心放在可视区边缘内缩量

## 相机 y 上限（世界坐标，越小越高）：玩家跳到这个高度后镜头不再向上抬。
## 【实测记录】关卡最高可站立平台顶面 y=0（x≈4224 宝箱高台），玩家站立中心 y≈-20，
## 二段跳可达最高中心 y≈-126.6。原取 -20；按需求增大到 40，即"不动高度"再降低一截。
@export var cam_y_ceiling := 40.0
var _cam_state: int = CamState.EXPLORE
var _cam_next_room := 0             # 下一间待触发的战斗房间（按房间表顺序）
var _cam_room_index := -1           # 当前锁定/清怪收尾中的房间
var _cam_room_cam_x := 0.0          # 当前房间固定机位 x
var _cam_room_cam_y := 0.0          # 当前房间固定机位 y
var _cam_state_timer := 0.0
var _cam_transition_from := Vector2.ZERO
var _cam_transition_to := Vector2.ZERO
var _cam_transition_v0 := Vector2.ZERO   # 进房滑行起点速度（沿用探索态相机速度）
var _cam_transition_time := 0.85         # 本次进房滑行时长（按位移自适应）
var _cam_advance_from := Vector2.ZERO
var _cam_advance_to := Vector2.ZERO
var _cam_advance_time := 0.95            # 本次清怪收尾缓动时长（按位移自适应）
var _cam_advance_base_y := 0.0           # 清怪收尾对齐后的竖向层次基准（解锁后直接给探索态使用）
var _cam_vel := Vector2.ZERO        # 探索态 SmoothDamp 速度（x/y 分别用各自的平滑时间）
var _cam_ground_y := 0.0            # 探索态"地面层次基准"（只在真正跨平台层次时更新）

# --- 清怪闸门：房间锁定时在可视区左右缘立起不可见墙，把双人关在当前房间内 ---
var _enemy_spawner: Node            # 关卡 Enemy 节点上的房间刷怪器，相机据此取房间表/查清怪
var _advance_gate_left: StaticBody2D
var _advance_gate_left_shape: CollisionShape2D
var _advance_gate_right: StaticBody2D
var _advance_gate_right_shape: CollisionShape2D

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
	var boss_trigger := forest.get_node_or_null("Enemy/Boss/BossTrigger") as Node2D
	if boss_trigger != null:
		_boss_trigger_x = boss_trigger.global_position.x
	var boss_born := forest.get_node_or_null("Enemy/Boss/BossBorn") as Node2D
	if boss_born != null:
		_boss_born = boss_born.global_position
	var player1_marker := forest.get_node_or_null("Player1") as Node2D
	if player1_marker != null:
		_player1_spawn = player1_marker.global_position

	drop_spawner = Node2D.new()
	drop_spawner.name = "TestDropSpawner"
	drop_spawner.set_script(DROP_SPAWNER_SCRIPT)
	drop_spawner.add_to_group("drop_spawner") # 供 enemy_spawner.gd 自动连接掉落
	add_child(drop_spawner)

	player = PLAYER_SCENE.instantiate() as CharacterBody2D
	player.name = "Player"
	player.position = _player1_spawn # 取场景根 Player1 点位（默认 (200,252)，ground 顶面 y=272 时玩家中心 252）
	# 第1、2 层地形碰撞 + 第5层（Boss 身体，挡住玩家不让穿过）+ 第8层（清怪闸门专用碰撞层）
	player.collision_mask = 3 | (1 << 4) | (1 << 7)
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

	# 清怪闸门：房间锁定时在可视区左右缘立起不可见墙，把双人关在当前房间内（只挡玩家/灵宠）。
	var left_gate := _create_gate("AdvanceGateLeft")
	_advance_gate_left = left_gate["body"] as StaticBody2D
	_advance_gate_left_shape = left_gate["shape"] as CollisionShape2D
	var right_gate := _create_gate("AdvanceGateRight")
	_advance_gate_right = right_gate["body"] as StaticBody2D
	_advance_gate_right_shape = right_gate["shape"] as CollisionShape2D

	# 相机不再挂在玩家身上（否则会紧贴人物）：本脚本在 _process 里单独驱动。
	integration_camera = Camera2D.new()
	integration_camera.name = "IntegrationCamera"
	integration_camera.position_smoothing_enabled = false
	integration_camera.offset = Vector2(0.0, -80.0)
	integration_camera.zoom = Vector2(0.75, 0.75) # 拉远视野：可视约 853x480，画面更长，能提前看到后段高台与场景
	# limit 限制的是"屏幕边缘"：左/右/下限取内容边界，站在最左/最右/最底时人物不再被推出画面；
	# 上限 -900：顶层平台脚底 y=-560，人物可见要求 limit_top ≤ 脚底-280 ≈ -840，留余量取 -900。
	integration_camera.limit_left = -500
	integration_camera.limit_top = -900
	integration_camera.limit_right = 10000 # 新关卡宽 9600px，右边界放宽让玩家走到最右侧时相机仍能跟随
	integration_camera.limit_bottom = 1300
	add_child(integration_camera)
	var entry_y := _track_y_at_x(player.global_position.x)
	if is_nan(entry_y):
		entry_y = CAM_ENTRY_Y
	integration_camera.global_position = Vector2(player.global_position.x, entry_y)
	_cam_ground_y = entry_y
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
	_update_camera(delta)
	_update_boss_encounter()


## 相机状态机：
##  EXPLORE          探索态：x 由 SmoothDamp 缓随双人（死区 + 双人同屏硬约束）；y 严格贴合 new_forest/CameraTrack
##                   轨迹曲线（y = track_y(cam_x)，镜头中心始终落在轨迹上，随平滑后的 x 连续移动），
##                   不受玩家跳跃/伙伴高低差拉扯；无有效轨道时退回地形层次跟随
##  TRANSITION_IN    进房：带初速度衔接的三次 Hermite 滑行到房间固定机位（x/y 同时、终点速度 0、时长按位移自适应），同时立起左右闸门
##  LOCKED           战斗：机位完全固定（无跟随、无呼吸），刷怪器按房间表从镜头外放敌人
##  CLEARED_PAUSE    清怪后短暂停顿
##  CLEARED_ADVANCE  清怪后单段二维缓动到"落点"（理想前移 120px 按玩家站位收放 + 竖向对齐到轨道高度），到位即探索稳态
func _update_camera(delta: float) -> void:
	if not is_instance_valid(player) or integration_camera == null:
		return
	match _cam_state:
		CamState.EXPLORE:
			_update_camera_explore(delta)
		CamState.TRANSITION_IN:
			_update_camera_transition(delta)
		CamState.LOCKED:
			_update_camera_locked()
		CamState.CLEARED_PAUSE:
			_update_camera_cleared_pause(delta)
		CamState.CLEARED_ADVANCE:
			_update_camera_cleared_advance(delta)


func _view_half_width() -> float:
	return get_viewport_rect().size.x / integration_camera.zoom.x * 0.5


## 镜头高度轨道由关卡 new_forest.tscn 的 CameraTrack (Path2D) 提供，
## 由 enemy_spawner.gd 负责读取与按世界 x 采样；这里只做转发。
## 探索态相机 y 由该曲线按相机 x 采样决定，房间战斗态仍锁固定机位。
func _track_y_at_x(x: float) -> float:
	if _enemy_spawner == null or not is_instance_valid(_enemy_spawner) \
			or not _enemy_spawner.has_method("track_y_at_x"):
		return NAN
	return float(_enemy_spawner.call("track_y_at_x", x))


func _has_camera_track() -> bool:
	return _enemy_spawner != null and is_instance_valid(_enemy_spawner) \
		and _enemy_spawner.has_method("has_camera_track") \
		and bool(_enemy_spawner.call("has_camera_track"))


## 探索态：x 跟双人（死区 + 双人同屏），y 严格取镜头轨道在相机 x 处的采样值，使镜头中心
## 精确落在 new_forest/CameraTrack 轨迹上（无轨道时退回地形层次跟随）；
## 玩家1走到下一房间 trigger_x 且两人都在新画面安全区内时开始进房缓动。
func _update_camera_explore(delta: float) -> void:
	var px := player.global_position.x
	var py := player.global_position.y
	var on_floor := player.is_on_floor()
	var cam_x := integration_camera.global_position.x
	var cam_y := integration_camera.global_position.y
	var partner_pos := _partner_pos()
	var has_partner := not is_nan(partner_pos.x)
	var half_w := _view_half_width()
	var use_track := _has_camera_track()

	# --- 水平：以双人中点为焦点，死区 + 双人同屏安全区 ---
	var focus_x := px
	if has_partner:
		focus_x = (px + partner_pos.x) * 0.5
	var target_x := cam_x
	if focus_x > cam_x + CAM_X_DEADZONE:
		target_x = focus_x - CAM_X_DEADZONE
	elif focus_x < cam_x - CAM_X_DEADZONE:
		target_x = focus_x + CAM_X_DEADZONE
	var edge_lo := -INF
	var edge_hi := INF
	if has_partner:
		edge_lo = maxf(px, partner_pos.x) - half_w + COOP_MARGIN
		edge_hi = minf(px, partner_pos.x) + half_w - COOP_MARGIN
		if edge_lo <= edge_hi:
			target_x = clampf(target_x, edge_lo, edge_hi)
		else:
			target_x = (px + partner_pos.x) * 0.5

	# 临界阻尼平滑：水平/竖向分别用各自平滑时间，速度连续、无过冲。
	var x_step := _smooth_damp(cam_x, target_x, _cam_vel.x, CAM_X_SMOOTH_TIME, delta)
	var new_x: float = x_step[0]
	_cam_vel.x = float(x_step[1])

	# 双人同屏水平硬约束：平滑有惯性，再对最终机位钳一次（竖向在轨道态完全由轨道决定）。
	if has_partner and edge_lo <= edge_hi:
		var clamped_x := clampf(new_x, edge_lo, edge_hi)
		if not is_equal_approx(clamped_x, new_x):
			new_x = clamped_x
			if (new_x <= edge_lo and _cam_vel.x < 0.0) or (new_x >= edge_hi and _cam_vel.x > 0.0):
				_cam_vel.x = 0.0

	# --- 竖向：有轨道时镜头中心严格贴合轨迹（y = track_y(new_x)，不做竖向平滑，
	#         镜头中心始终在轨迹曲线上，x 平滑带动 y 连续移动、不随人物上下跳动）；
	#         无轨道时退回"地形层次" SmoothDamp 跟随 ---
	var new_y: float
	var ty := _track_y_at_x(new_x)
	if use_track and not is_nan(ty):
		new_y = ty
		_cam_vel.y = 0.0
	else:
		if on_floor:
			var dy := py - _cam_ground_y
			if absf(dy) > CAM_Y_DEADZONE:
				_cam_ground_y = py - signf(dy) * CAM_Y_DEADZONE
		elif py > _cam_ground_y + CAM_Y_DEADZONE:
			_cam_ground_y = py - CAM_Y_DEADZONE
		var target_y := _cam_ground_y
		if not on_floor and py < _cam_ground_y:
			target_y = _cam_ground_y + (py - _cam_ground_y) * CAM_JUMP_RATIO
		target_y = maxf(target_y, cam_y_ceiling)
		var y_step := _smooth_damp(cam_y, target_y, _cam_vel.y, CAM_Y_SMOOTH_TIME, delta)
		new_y = float(y_step[0])
		_cam_vel.y = float(y_step[1])
		# 仅无轨道时：双人高低差过大时把伙伴拉回画面；轨道态 y 由轨道独占，不做伙伴竖向夹紧。
		if has_partner:
			var half_h := get_viewport_rect().size.y / integration_camera.zoom.y * 0.5
			var view_center_y := new_y + integration_camera.offset.y
			if partner_pos.y < view_center_y - half_h + COOP_VERTICAL_MARGIN:
				new_y = partner_pos.y - integration_camera.offset.y + half_h - COOP_VERTICAL_MARGIN
				if _cam_vel.y > 0.0:
					_cam_vel.y = 0.0
			elif partner_pos.y > view_center_y + half_h - COOP_VERTICAL_MARGIN:
				new_y = partner_pos.y - integration_camera.offset.y - half_h + COOP_VERTICAL_MARGIN
				if _cam_vel.y < 0.0:
					_cam_vel.y = 0.0
	integration_camera.global_position = Vector2(new_x, new_y)
	_try_start_room_transition()


func _is_in_room_entry(x: float, room_cam_x: float, half_w: float) -> bool:
	return x >= room_cam_x - half_w + ROOM_ENTRY_MARGIN and x <= room_cam_x + half_w - ROOM_ENTRY_MARGIN


## 玩家1越过下一房间的 trigger_x，且双人（含孵化中的蛋）都在新画面安全区内时，开始进房缓动。
## 玩家2还没跟上时先保持探索态等她入画，避免固定机位把伙伴留在画外。
func _try_start_room_transition() -> bool:
	if _enemy_spawner == null or not is_instance_valid(_enemy_spawner):
		return false
	# 开局的苔藓团子先单独登场；玩家把它掉落的蛋孵化成玩家二之后，才开始刷房间里的其他敌人。
	if not _has_partner_formed():
		return false
	if not _enemy_spawner.has_method("get_room_count") or not _enemy_spawner.has_method("get_room"):
		return false
	var room_count := int(_enemy_spawner.call("get_room_count"))
	var half_w := _view_half_width()
	var partner_pos := _partner_pos()
	# 兜底：若“下一间”的进房安全区已整体落在双人身后（例如孵化前双人已跑过第一间，
	# 或途中跳过某间），把这间已错过的房间跳过、继续判断后面的房间，
	# 避免永远卡在“下一间”导致后面所有房间都不再触发。
	while _cam_next_room >= 0 and _cam_next_room < room_count:
		var passed_room: Dictionary = _enemy_spawner.call("get_room", _cam_next_room)
		if passed_room.is_empty():
			return false
		var passed_entry_hi := float(passed_room["cam_x"]) + half_w - ROOM_ENTRY_MARGIN
		var leftmost := player.global_position.x
		if not is_nan(partner_pos.x):
			leftmost = minf(leftmost, partner_pos.x)
		if leftmost > passed_entry_hi + 0.5:
			_cam_next_room += 1
			continue
		break
	if _cam_next_room < 0 or _cam_next_room >= room_count:
		return false
	var room: Dictionary = _enemy_spawner.call("get_room", _cam_next_room)
	if room.is_empty():
		return false
	if player.global_position.x < float(room["trigger_x"]):
		return false
	var target_cam_x := float(room["cam_x"])
	var target_cam_y := float(room["cam_y"])
	if not _is_in_room_entry(player.global_position.x, target_cam_x, half_w):
		return false
	if not is_nan(partner_pos.x) and not _is_in_room_entry(partner_pos.x, target_cam_x, half_w):
		return false
	_cam_room_index = _cam_next_room
	_cam_room_cam_x = target_cam_x
	_cam_room_cam_y = target_cam_y
	_cam_transition_from = integration_camera.global_position
	_cam_transition_to = Vector2(_cam_room_cam_x, _cam_room_cam_y)
	var span := maxf(absf(_cam_transition_to.x - _cam_transition_from.x), absf(_cam_transition_to.y - _cam_transition_from.y))
	_cam_transition_time = clampf(span / CAM_TRANSITION_SPEED, CAM_TRANSITION_MIN_TIME, CAM_TRANSITION_MAX_TIME)
	_cam_transition_v0 = _cam_vel   # 起点速度 = 当前探索态相机速度（_hermite_axis 内只保留朝目标分量并限幅）
	_cam_state = CamState.TRANSITION_IN
	_cam_state_timer = 0.0
	_cam_vel = Vector2.ZERO
	_apply_room_gates(_cam_room_cam_x, _cam_room_cam_y, true)
	return true


## 进房过渡：三次 Hermite 滑行，起点速度衔接探索相机当前速度、终点速度 0，x/y 同时缓动，
## 时长按位移自适应（CAM_TRANSITION_SPEED / MIN / MAX），避免触发瞬间突然加速右冲。
func _update_camera_transition(delta: float) -> void:
	_cam_state_timer += delta
	var t := clampf(_cam_state_timer / _cam_transition_time, 0.0, 1.0)
	integration_camera.global_position = Vector2(
		_hermite_axis(_cam_transition_from.x, _cam_transition_to.x, _cam_transition_v0.x, t, _cam_transition_time),
		_hermite_axis(_cam_transition_from.y, _cam_transition_to.y, _cam_transition_v0.y, t, _cam_transition_time))
	if t < 1.0:
		return
	integration_camera.global_position = _cam_transition_to
	_cam_state = CamState.LOCKED
	_cam_state_timer = 0.0
	_cam_vel = Vector2.ZERO
	if _enemy_spawner != null and is_instance_valid(_enemy_spawner) and _enemy_spawner.has_method("activate_room"):
		_enemy_spawner.call("activate_room", _cam_room_index, _cam_transition_to)


## 战斗态：机位完全固定（不跟随玩家、不做竖向呼吸），清空本房间全部敌人后进入收尾。
func _update_camera_locked() -> void:
	integration_camera.global_position = Vector2(_cam_room_cam_x, _cam_room_cam_y)
	if _is_current_room_clear():
		_cam_state = CamState.CLEARED_PAUSE
		_cam_state_timer = 0.0
		_cam_vel = Vector2.ZERO


## 玩家二是否已经成形（苔藓蛋已孵化出出战宠物）。
func _has_partner_formed() -> bool:
	if not is_instance_valid(player):
		return false
	var manager := player.get_node_or_null("PetManager")
	if manager == null:
		return false
	return is_instance_valid(manager.get("active_pet"))


## 关卡末端 Boss：所有房间清完且玩家走到场景最后（超过 BossTrigger）时，第一关 Boss 出场。
func _update_boss_encounter() -> void:
	if _boss_spawned or _boss_defeated or not is_instance_valid(player):
		return
	if is_instance_valid(_results_screen) or is_instance_valid(failure_screen):
		return
	if player.global_position.x < _boss_trigger_x:
		return
	if _enemy_spawner != null and is_instance_valid(_enemy_spawner) and _enemy_spawner.has_method("get_room_count"):
		var room_count := int(_enemy_spawner.call("get_room_count"))
		if _cam_next_room < room_count:
			return
	_spawn_boss()


func _spawn_boss() -> void:
	if _boss_spawned or not is_instance_valid(player):
		return
	_boss_spawned = true
	var spawn_pos := _boss_born
	var gy := _probe_ground_y(spawn_pos.x, spawn_pos.y - 160.0)
	if not is_nan(gy):
		spawn_pos.y = gy - BOSS_FOOT_OFFSET
	boss = BOSS_MOSS_SCENE.instantiate() as CharacterBody2D
	boss.name = "BossMossGuardian"
	if boss.has_signal("drop_requested") and drop_spawner != null:
		boss.connect("drop_requested", Callable(drop_spawner, "spawn"))
	if boss.has_signal("boss_defeated"):
		boss.connect("boss_defeated", Callable(self, "_on_boss_defeated"))
	add_child(boss)
	boss.global_position = spawn_pos
	print("[Boss] 第一关 Boss 苔林遗迹守卫在场景最后出场 @ (%.0f, %.0f)" % [spawn_pos.x, spawn_pos.y])


## 向下探测地形顶面 y（只打地形层 2）。
func _probe_ground_y(x: float, from_y: float) -> float:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(Vector2(x, from_y), Vector2(x, 900.0), 2)
	query.collide_with_areas = false
	if is_instance_valid(player) and player is CollisionObject2D:
		query.exclude = [(player as CollisionObject2D).get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return float((hit["position"] as Vector2).y)


func _on_boss_defeated() -> void:
	if _boss_defeated:
		return
	_boss_defeated = true
	print("[Boss] 苔林遗迹守卫被击败，通关卡片即将出现")
	var timer := get_tree().create_timer(1.0)
	timer.timeout.connect(_show_victory_card)


## 击败第一关 Boss 后弹出通关卡片（first.tscn：进入下一关 / 退出游戏），并记录第一关已通关。
func _show_victory_card() -> void:
	if not _boss_defeated:
		return
	if is_instance_valid(_results_screen) or is_instance_valid(failure_screen):
		return
	_results_screen = RESULTS_SCREEN_SCENE.instantiate() as CanvasLayer
	_results_screen.name = "VictoryResults"
	_results_screen.set("level", 1)
	add_child(_results_screen)
	if _results_screen.has_method("mark_cleared"):
		_results_screen.call("mark_cleared")


func _is_current_room_clear() -> bool:
	if _enemy_spawner == null or not is_instance_valid(_enemy_spawner):
		return true
	if _cam_room_index < 0 or not _enemy_spawner.has_method("is_room_clear"):
		return true
	return bool(_enemy_spawner.call("is_room_clear", _cam_room_index))


## 清怪后停顿：机位保持固定，闸门仍立着。
func _update_camera_cleared_pause(delta: float) -> void:
	integration_camera.global_position = Vector2(_cam_room_cam_x, _cam_room_cam_y)
	_cam_state_timer += delta
	if _cam_state_timer < CAM_CLEAR_PAUSE_TIME:
		return
	_cam_state = CamState.CLEARED_ADVANCE
	_cam_state_timer = 0.0
	_begin_cleared_advance()


## 清怪收尾的落点：不是固定"cam_x+120"，而是同时兼顾玩家站位与探索态稳态：
##   x = clamp(cam_x + 理想前移, 玩家焦点 ± 水平死区)，有伙伴时再钳进双人同屏安全区；
##   y = 与探索态一致的"地形层次基准"（以房间机位为基准套用 28px 死区 + 机位上限），
##       玩家站在高台时镜头边前移边抬升到高台层，而不是先横移完再单独上抬。
## 到位后相机正好落在探索态稳态点上，解锁时不再有第二段修正。
func _begin_cleared_advance() -> void:
	var cam_x := _cam_room_cam_x
	var cam_y := _cam_room_cam_y
	var target_x := cam_x + CAM_CLEAR_ADVANCE_DISTANCE
	_cam_advance_base_y = cam_y
	if _has_camera_track():
		# 轨道态：清怪收尾直接把竖向落点对齐到轨道在目标 x 处的高度，解锁即与探索态稳态一致。
		var ty := _track_y_at_x(target_x)
		if not is_nan(ty):
			_cam_advance_base_y = ty
		_cam_advance_from = Vector2(cam_x, cam_y)
		_cam_advance_to = Vector2(target_x, _cam_advance_base_y)
		var span := maxf(absf(target_x - cam_x), absf(_cam_advance_base_y - cam_y))
		_cam_advance_time = clampf(span / CAM_CLEAR_ADVANCE_SPEED + CAM_CLEAR_ADVANCE_SETTLE,
			CAM_CLEAR_ADVANCE_TIME_MIN, CAM_CLEAR_ADVANCE_TIME_MAX)
		return
	if is_instance_valid(player):
		var px := player.global_position.x
		var py := player.global_position.y
		var focus_x := px
		var partner_pos := _partner_pos()
		var has_partner := not is_nan(partner_pos.x)
		if has_partner:
			focus_x = (px + partner_pos.x) * 0.5
		target_x = clampf(target_x, focus_x - CAM_X_DEADZONE, focus_x + CAM_X_DEADZONE)
		if has_partner:
			var half_w := _view_half_width()
			var edge_lo := maxf(px, partner_pos.x) - half_w + COOP_MARGIN
			var edge_hi := minf(px, partner_pos.x) + half_w - COOP_MARGIN
			if edge_lo <= edge_hi:
				target_x = clampf(target_x, edge_lo, edge_hi)
		# 竖向：沿用探索态的 28px 死区规则；跳跃/空中高于机位时不抬镜头，已下落到机位下方超过死区才跟随
		if player.is_on_floor():
			var dy := py - cam_y
			if absf(dy) > CAM_Y_DEADZONE:
				_cam_advance_base_y = py - signf(dy) * CAM_Y_DEADZONE
		elif py > cam_y + CAM_Y_DEADZONE:
			_cam_advance_base_y = py - CAM_Y_DEADZONE
	var target_y := maxf(_cam_advance_base_y, cam_y_ceiling)
	# 竖向落点与"解锁后探索态稳态"保持一致：伙伴在另一高度层时，探索态的竖向夹紧同样作用在收尾落点上，
	# 避免收尾先抬到玩家所在层、解锁瞬间又被伙伴拉回（先上后下）。只保留一次平缓的微调。
	if is_instance_valid(player):
		var partner_pos := _partner_pos()
		if not is_nan(partner_pos.x):
			var half_h := get_viewport_rect().size.y / integration_camera.zoom.y * 0.5
			var view_center_y := target_y + integration_camera.offset.y
			if partner_pos.y < view_center_y - half_h + COOP_VERTICAL_MARGIN:
				target_y = partner_pos.y - integration_camera.offset.y + half_h - COOP_VERTICAL_MARGIN
			elif partner_pos.y > view_center_y + half_h - COOP_VERTICAL_MARGIN:
				target_y = partner_pos.y - integration_camera.offset.y - half_h + COOP_VERTICAL_MARGIN
	_cam_advance_from = Vector2(cam_x, cam_y)
	_cam_advance_to = Vector2(target_x, target_y)
	var span := maxf(absf(target_x - cam_x), absf(target_y - cam_y))
	_cam_advance_time = clampf(span / CAM_CLEAR_ADVANCE_SPEED + CAM_CLEAR_ADVANCE_SETTLE,
		CAM_CLEAR_ADVANCE_TIME_MIN, CAM_CLEAR_ADVANCE_TIME_MAX)


## 清怪收尾：单段二维缓动（x/y 同时，smoothstep，起止速度为 0）；到位即解锁回探索态。
func _update_camera_cleared_advance(delta: float) -> void:
	_cam_state_timer += delta
	var t := clampf(_cam_state_timer / _cam_advance_time, 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	integration_camera.global_position = _cam_advance_from.lerp(_cam_advance_to, eased)
	if t < 1.0:
		return
	integration_camera.global_position = _cam_advance_to
	_cam_state = CamState.EXPLORE
	_cam_state_timer = 0.0
	_cam_next_room += 1
	_cam_room_index = -1
	_apply_room_gates(0.0, 0.0, false)
	_reset_explore_follow_baseline(true)


## 解锁回探索态时重置跟随基准：竖向基准直接用清怪缓动已对齐的 _cam_advance_base_y
## （相机已停在探索稳态点上），不再把基线硬设成玩家当前 y，避免解锁后镜头再抬一次/回拉一次。
func _reset_explore_follow_baseline(aligned_to_settle := false) -> void:
	_cam_vel = Vector2.ZERO
	if _has_camera_track():
		if integration_camera != null:
			var ty := _track_y_at_x(integration_camera.global_position.x)
			_cam_ground_y = ty if not is_nan(ty) else CAM_ENTRY_Y
		return
	if aligned_to_settle:
		_cam_ground_y = maxf(_cam_advance_base_y, cam_y_ceiling)
	elif is_instance_valid(player):
		_cam_ground_y = player.global_position.y


## 单轴三次 Hermite 缓动：p0 处速度为 v0、p1 处速度为 0，t∈[0,1]。
## v0 只保留朝目标方向的分量并限幅到 2*|p1-p0|/T 内，保证不越过终点、不回头。
func _hermite_axis(p0: float, p1: float, v0: float, t: float, duration: float) -> float:
	var span := p1 - p0
	var limit := 2.0 * absf(span) / maxf(duration, 0.001)
	var v := 0.0
	if span >= 0.0:
		v = clampf(v0, 0.0, limit)
	else:
		v = clampf(v0, -limit, 0.0)
	var t2 := t * t
	var t3 := t2 * t
	var h00 := 2.0 * t3 - 3.0 * t2 + 1.0
	var h10 := t3 - 2.0 * t2 + t
	var h01 := -2.0 * t3 + 3.0 * t2
	return h00 * p0 + h10 * duration * v + h01 * p1


## 临界阻尼平滑（SmoothDamp）：返回 [新位置, 新速度]，无过冲、速度连续。
func _smooth_damp(current: float, target: float, velocity: float, smooth_time: float, delta: float) -> Array:
	var smooth := maxf(0.0001, smooth_time)
	var omega := 2.0 / smooth
	var x := omega * delta
	var decay := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := current - target
	var temp := (velocity + omega * change) * delta
	var new_velocity := (velocity - omega * temp) * decay
	var new_position := target + (change + temp) * decay
	return [new_position, new_velocity]


## 当前同屏伙伴（宠物/玩家2）的位置；宠物已孵化取宠物，孵化中取蛋位置，否则 NAN。
func _partner_pos() -> Vector2:
	if not is_instance_valid(player):
		return Vector2(NAN, NAN)
	var manager := player.get_node_or_null("PetManager")
	if manager == null:
		return Vector2(NAN, NAN)
	var pet := manager.get("active_pet") as Node2D
	if is_instance_valid(pet):
		return pet.global_position
	if manager.has_method("is_hatching") and bool(manager.call("is_hatching")) \
			and manager.has_method("hatch_camera_target"):
		var target: Variant = manager.call("hatch_camera_target")
		if target is Vector2:
			return target as Vector2
	return Vector2(NAN, NAN)


## 创建一道不可见闸门（第8层，只挡玩家/灵宠；敌人和掉落不受影响）。
func _create_gate(gate_name: String) -> Dictionary:
	var gate := StaticBody2D.new()
	gate.name = gate_name
	gate.collision_layer = 1 << 7
	gate.collision_mask = 0
	var shape_node := CollisionShape2D.new()
	var gate_shape := RectangleShape2D.new()
	gate_shape.size = Vector2(GATE_HALF_WIDTH * 2.0, 4000.0) # 足够高，跳不过去
	shape_node.shape = gate_shape
	gate.add_child(shape_node)
	add_child(gate)
	shape_node.disabled = true
	return {"body": gate, "shape": shape_node}


## 在当前房间固定机位的可视区左右缘立起/撤下闸门。
## 闸门内侧面离画面边缘：GATE_EDGE_INSET - GATE_HALF_WIDTH = 10px，角色中心被挡在距边缘约 55px 处，
## 两人都稳定落在 COOP_MARGIN(40px) 安全区内。
func _apply_room_gates(room_cam_x: float, room_cam_y: float, active: bool) -> void:
	if _advance_gate_left_shape != null and is_instance_valid(_advance_gate_left_shape):
		_advance_gate_left_shape.set_deferred("disabled", not active)
	if _advance_gate_right_shape != null and is_instance_valid(_advance_gate_right_shape):
		_advance_gate_right_shape.set_deferred("disabled", not active)
	if not active:
		return
	if integration_camera == null:
		return
	var half_w := _view_half_width()
	var gate_y := room_cam_y + integration_camera.offset.y
	if _advance_gate_left != null and is_instance_valid(_advance_gate_left):
		_advance_gate_left.global_position = Vector2(room_cam_x - half_w + GATE_EDGE_INSET, gate_y)
	if _advance_gate_right != null and is_instance_valid(_advance_gate_right):
		_advance_gate_right.global_position = Vector2(room_cam_x + half_w - GATE_EDGE_INSET, gate_y)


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
	_cam_state = CamState.EXPLORE
	_cam_next_room = 0
	_cam_room_index = -1
	_cam_room_cam_x = 0.0
	_cam_room_cam_y = 0.0
	_cam_state_timer = 0.0
	_cam_transition_from = Vector2.ZERO
	_cam_transition_to = Vector2.ZERO
	_cam_transition_v0 = Vector2.ZERO
	_cam_transition_time = 0.85
	_cam_advance_from = Vector2.ZERO
	_cam_advance_to = Vector2.ZERO
	_cam_advance_time = 0.95
	_cam_advance_base_y = 0.0
	_cam_vel = Vector2.ZERO
	_cam_ground_y = 0.0
	boss = null
	_boss_spawned = false
	_boss_defeated = false
	_boss_trigger_x = 9088.0
	_boss_born = Vector2(9904.0, 88.0)
	_results_screen = null
	_enemy_spawner = null
	_advance_gate_left = null
	_advance_gate_left_shape = null
	_advance_gate_right = null
	_advance_gate_right_shape = null
	player = null
	pet_player = null
	integration_camera = null
	drop_spawner = null
	game_hud = null
	call_deferred("_start_test")


func _return_to_level_select() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_packed(LEVEL_SELECT_SCENE)
