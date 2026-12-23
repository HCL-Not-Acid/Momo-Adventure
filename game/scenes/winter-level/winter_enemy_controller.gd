extends Node2D
## 冬季关卡敌人控制器（挂在 Enemies 节点下；点位坐标全部读场景，脚本不硬编码）。
## Enemies/Group 是触发点位（Gxx），玩家经过即触发一场遭遇战。
## 触发后：镜头固定在当前位置、左右屏幕边缘各立一道只挡玩家的隐形墙（玩家不能出镜头），
## 怪物从镜头左或右边缘外走进画面；当前点位所有波次全部击败后撤墙、镜头重新跟随玩家。
## 每波 5~6 只同类怪，20 秒内生成完，每只间隔 >=0.5s，同屏最多 MAX_ON_SCREEN 只；
## 地面怪落地时避开跳台，雪鸮照常飞。
##
## 点位波次分配：
## - x < 5120：随机 3 个点位各 2 波，其余各 1 波
## - x >= 5120：随机 4 个点位各 3 波，其余各 2 波

## 三种小怪都参与：冰雪孢子菇 / 霜角鹿 / 雪鸮；地面怪生成时会避开跳台，雪鸮照常飞。
const ENEMY_SCENES := [
	preload("res://scenes/enemies/ice_spore_enemy.tscn"),
	preload("res://scenes/enemies/ice_stag_enemy.tscn"),
	preload("res://scenes/enemies/ice_owl_enemy.tscn"),
]
const OWL_INDEX := 2
const WALL_LAYER := 128       # 专用碰撞层（位掩码 1<<7），只挡玩家，不影响敌人
const WAVE_MIN := 5
const WAVE_MAX := 6
const WAVE_WINDOW := 20.0     # 每波生成总时长上限（秒）
const MIN_INTERVAL := 0.5     # 每只怪之间的最小间隔（秒）
const MAX_ON_SCREEN := 8      # 最大同屏怪数：达到上限先等玩家清怪再继续刷，避免波次堆积
const EARLY_THRESHOLD_X := 5120.0
const SPAWN_OFFSCREEN_MARGIN := 48.0 # 在镜头左/右边缘外这么远出生，走进画面
const SPAWN_JITTER_X := 40.0
const OWL_FLY_HEIGHT := 80.0
const WALL_THICKNESS := 16.0
const SAME_LEVEL_TOLERANCE := 32.0 # 只认玩家当前这一层地面（高台不算）
const GROUND_PROBE_UP := 80.0
const GROUND_PROBE_DOWN := 600.0

@export var enable_debug_print: bool = true
## 固定的相机世界 Y：镜头高度始终保持在这个值，不随人物上下移动（跳上平台也不上移），
## 让底部 JumpFloor 始终保持在画面同一角度；X 仍正常水平跟随玩家。按试玩手感微调即可。
@export var camera_lock_y: float = 200.0

var _rng := RandomNumberGenerator.new()
var _points: Array[Dictionary] = []   # {marker, waves, triggered}
var _player: Node2D
var _walls: Array[StaticBody2D] = []
var _saved_player_mask := 0
var _cam: Camera2D
var _cam_orig_parent: Node
var _cam_orig_local_pos := Vector2.ZERO
var _cam_frozen_pos := Vector2.ZERO
var _cam_locked := false
var _locked := false
var _busy := false
var _active_enemies: Array[Node2D] = []
var _dead_enemy_ids: Dictionary = {}
var _point_group_name := ""
var _born_group_name := ""


func _ready() -> void:
	_rng.randomize()
	_assign_points()
	if enable_debug_print:
		print("[WinterEnemyCtrl] 触发点 Enemies/%s，出生点 Enemies/%s，共 %d 点" % [
			_point_group_name, _born_group_name if _born_group_name != "" else "(无)", _points.size()])
		for p in _points:
			var m := p["marker"] as Marker2D
			var sp := p["spawn"] as Marker2D
			print("[WinterEnemyCtrl] %s(出生 %s) @ %s waves=%d" % [
				m.name, sp.name if sp != null else "无", m.position, p["waves"]])


func _process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("players") as Node2D
	if _cam_locked:
		_hold_camera()
	else:
		_pin_camera_y()
	if _player == null or _busy:
		return
	for p in _points:
		if p["triggered"]:
			continue
		var m := p["marker"] as Marker2D
		if not is_instance_valid(m):
			continue
		# 玩家 1 经过该点位的 x 坐标即触发
		if _player.global_position.x >= m.global_position.x:
			p["triggered"] = true
			_run_point(p)
			break


## Group=触发/锁屏点位，GroupBorn=出生点位；按名字里的数字一一对应（G01↔GB01）
func _assign_points() -> void:
	var trigger_group := _find_group("Group")
	var born_group := _find_group("GroupBorn")
	if trigger_group == null:
		trigger_group = born_group   # 老场景兜底：只有一组点时仍按原逻辑跑
	if trigger_group == null:
		push_warning("[WinterEnemyCtrl] 找不到 Enemies/Group 或 Enemies/GroupBorn")
		return
	_point_group_name = trigger_group.name
	_born_group_name = born_group.name if born_group != null else ""
	var born_by_num := _collect_born_markers(born_group)
	var early: Array[Dictionary] = []
	var late: Array[Dictionary] = []
	for c in trigger_group.get_children():
		var m := c as Marker2D
		if m == null:
			continue
		var num := _number_in_name(String(m.name))
		if num < 0:
			continue
		var spawn_marker := born_by_num.get(num, null) as Marker2D
		var point := {"marker": m, "spawn": spawn_marker, "waves": 0, "triggered": false}
		if m.global_position.x < EARLY_THRESHOLD_X:
			early.append(point)
		else:
			late.append(point)
	# x < 5120：随机 3 个点位各 2 波，其余各 1 波
	early.shuffle()
	for i in early.size():
		early[i]["waves"] = 2 if i < 3 else 1
		_points.append(early[i])
	# x >= 5120：随机 4 个点位各 3 波，其余各 2 波
	late.shuffle()
	for i in late.size():
		late[i]["waves"] = 3 if i < 4 else 2
		_points.append(late[i])
	# 随机分配波次之后按 x 重排：玩家必须从左到右依次遇到点位。
	_points.sort_custom(Callable(self, "_sort_points_by_x"))


func _find_group(group_name: String) -> Node2D:
	var g := get_node_or_null(group_name) as Node2D
	if g == null:
		g = find_child(group_name, true, false) as Node2D
	if g != null and _has_marker_children(g):
		return g
	return null


func _has_marker_children(group: Node2D) -> bool:
	for c in group.get_children():
		var m := c as Marker2D
		if m == null:
			continue
		if _number_in_name(String(m.name)) >= 0:
			return true
	return false


func _collect_born_markers(group: Node2D) -> Dictionary:
	var out := {}
	if group == null:
		return out
	for c in group.get_children():
		var m := c as Marker2D
		if m == null:
			continue
		var num := _number_in_name(String(m.name))
		if num >= 0:
			out[num] = m
	return out


func _number_in_name(node_name: String) -> int:
	var digits := ""
	for c in node_name:
		if c >= "0" and c <= "9":
			digits += c
	if digits == "":
		return -1
	return int(digits)


func _sort_points_by_x(a: Dictionary, b: Dictionary) -> bool:
	var ma := a["marker"] as Marker2D
	var mb := b["marker"] as Marker2D
	if ma == null or mb == null:
		return false
	return ma.global_position.x < mb.global_position.x


## 一个点位：固定镜头 + 左右立墙困住玩家 → 依次刷完所有波 → 等全部怪被击败 → 撤墙解锁镜头
func _run_point(point: Dictionary) -> void:
	_busy = true
	_dead_enemy_ids.clear()
	_freeze_camera()
	_lock_player()
	var waves := int(point["waves"])
	for w in waves:
		# 第一波只从镜头右缘出，后续波次左右随机
		await _spawn_wave(w == 0)
		if not is_instance_valid(self):
			return
	if enable_debug_print:
		print("[WinterEnemyCtrl] %s 的 %d 波刷完，等待清怪（存活 %d）" % [
			(point["marker"] as Marker2D).name, waves, _active_enemies.size()])
	await _wait_all_defeated()
	if not is_instance_valid(self):
		return
	_unlock_player()
	_release_camera()
	_busy = false


## 一波：5~6 只同类怪，间隔 >=0.5s，总时长 <=20s，同屏不超过 MAX_ON_SCREEN
## right_only=true 时本波只从镜头右缘出怪
func _spawn_wave(right_only: bool) -> void:
	var count := _rng.randi_range(WAVE_MIN, WAVE_MAX)
	# 三种怪都参与；只有地面怪在 _find_spawn_position 里额外避开跳台
	var type_idx: int = _rng.randi_range(0, ENEMY_SCENES.size() - 1)
	var max_interval := maxf(MIN_INTERVAL, WAVE_WINDOW / float(count - 1))
	var interval := _rng.randf_range(MIN_INTERVAL, max_interval)
	for i in count:
		if not is_instance_valid(self):
			return
		# 同屏怪数到达上限时先等玩家清掉几只，再继续刷下一只
		while _alive_count() >= MAX_ON_SCREEN:
			if not is_instance_valid(self):
				return
			await get_tree().physics_frame
		_spawn_one(type_idx, right_only)
		if i < count - 1:
			await get_tree().create_timer(interval).timeout


## 当前仍存活的怪数（_active_enemies 累计本点位所有波次，只在清怪结束后清空）
func _alive_count() -> int:
	var n := 0
	for e in _active_enemies:
		if not is_instance_valid(e):
			continue
		if _dead_enemy_ids.has(e.get_instance_id()):
			continue
		if "hp" in e and int(e.get("hp")) <= 0:
			continue
		n += 1
	return n


## 从镜头左边或右边边缘外生成一只怪，让它走进画面
func _spawn_one(type_idx: int, right_only: bool) -> void:
	var packed := ENEMY_SCENES[type_idx] as PackedScene
	if packed == null:
		return
	var enemy := packed.instantiate() as Node2D
	if enemy == null:
		return
	var spawn_pos := _find_spawn_position(type_idx, enemy, right_only)
	enemy.position = spawn_pos
	add_child(enemy)
	_active_enemies.append(enemy)
	_connect_drop(enemy)
	if enemy.has_signal("died"):
		enemy.connect("died", Callable(self, "_on_enemy_died").bind(enemy.get_instance_id()))
	if enable_debug_print:
		var side: String = "左" if spawn_pos.x < _screen_center_x() else "右"
		print("[WinterEnemyCtrl] 生成 %s @ %s（镜头%s缘外）" % [enemy.name, enemy.position, side])


## 镜头左/右边缘外选一侧出生（right_only=true 时只从右缘）；地面怪找玩家同层非跳台地面，雪鸮照常飞
func _find_spawn_position(type_idx: int, enemy: Node2D, right_only: bool) -> Vector2:
	var center_x := _screen_center_x()
	var half_w := _screen_half_width()
	var from_left: bool = false if right_only else (_rng.randf() < 0.5)
	var sign: float = -1.0 if from_left else 1.0
	var edge_x := center_x + sign * (half_w + SPAWN_OFFSCREEN_MARGIN + _rng.randf_range(0.0, SPAWN_JITTER_X))
	var foot_y := _player_foot_y()
	if type_idx == OWL_INDEX:
		# 飞行怪不受地形限制：按玩家脚底上方悬空高度进场
		return Vector2(edge_x, foot_y - OWL_FLY_HEIGHT)
	# 地面怪：沿边缘前后找落点，只认玩家当前层、并避开跳台
	var offsets := [0.0, -SPAWN_JITTER_X, SPAWN_JITTER_X,
		-(SPAWN_JITTER_X * 2.0), SPAWN_JITTER_X * 2.0]
	for raw_dx in offsets:
		var gx := edge_x + sign * float(raw_dx)
		var gy := _probe_ground_y_at_player_level(gx, foot_y)
		if not is_nan(gy):
			return _enemy_position(type_idx, enemy, gx, gy)
	# 兜底：玩家脚底高度，位置仍在镜头边缘外
	return _enemy_position(type_idx, enemy, edge_x, foot_y)


func _enemy_position(type_idx: int, enemy: Node2D, x: float, ground_y: float) -> Vector2:
	# 雪鸮照常参与：飞行怪按出生点高度悬空
	if type_idx == OWL_INDEX:
		return Vector2(x, ground_y - OWL_FLY_HEIGHT)
	return Vector2(x, ground_y - _half_height(enemy))


## 敌人的 died 信号兜底：即使以后换了没有 hp 字段的怪，也能正确判定已击败
func _on_enemy_died(_enemy_id: String, _is_boss: bool, instance_id: int) -> void:
	_dead_enemy_ids[instance_id] = true


## 等当前点位所有波次生成的怪全部被击败
func _wait_all_defeated() -> void:
	while _alive_count() > 0:
		await get_tree().physics_frame
	_active_enemies.clear()
	_dead_enemy_ids.clear()


## 固定镜头：记下当前相机和它的原始挂点/局部位置，之后每帧把相机钉在世界坐标原地
func _freeze_camera() -> void:
	if _cam_locked:
		return
	var cam := get_viewport().get_camera_2d() as Camera2D
	if cam == null:
		return
	_cam = cam
	_cam_orig_parent = cam.get_parent()
	_cam_orig_local_pos = cam.position
	# 只锁 X（跟随玩家前进到的位置），Y 固定为设定的高度，避免跳上平台时镜头上飘
	_cam_frozen_pos = Vector2(cam.global_position.x, camera_lock_y)
	_cam_locked = true
	if enable_debug_print:
		print("[WinterEnemyCtrl] 固定镜头 @ (%.0f, %.0f)" % [_cam_frozen_pos.x, _cam_frozen_pos.y])


## 平时也把相机 Y 钉在固定高度，只让 X 随玩家水平移动（相机是玩家子节点时抵消其 Y 跟随）
func _pin_camera_y() -> void:
	var cam := get_viewport().get_camera_2d() as Camera2D
	if cam == null:
		return
	var p := cam.global_position
	p.y = camera_lock_y
	cam.global_position = p


## 每帧把相机钉在锁定时位置（相机通常是玩家子节点，会跟着玩家动，这里抵消掉）
func _hold_camera() -> void:
	if not is_instance_valid(_cam):
		_cam_locked = false
		return
	_cam.global_position = _cam_frozen_pos


func _release_camera() -> void:
	if not _cam_locked:
		return
	if is_instance_valid(_cam):
		if is_instance_valid(_cam_orig_parent) and _cam.get_parent() != _cam_orig_parent:
			_cam.reparent(_cam_orig_parent, false)
		_cam.position = _cam_orig_local_pos
	_cam = null
	_cam_orig_parent = null
	_cam_locked = false
	if enable_debug_print:
		print("[WinterEnemyCtrl] 解锁镜头，恢复跟随")


## 隐形墙：镜头左右边缘各立一道，层 128、mask 0，只挡玩家（敌人层不含 128，可自由进出）
func _lock_player() -> void:
	if _locked:
		return
	_locked = true
	if is_instance_valid(_player):
		_saved_player_mask = _player.collision_mask
		_player.collision_mask = _saved_player_mask | WALL_LAYER
	var center_x := _screen_center_x()
	var half_w := _screen_half_width()
	var cy: float = _screen_center_y()
	var left_x := center_x - half_w + WALL_THICKNESS * 0.5
	var right_x := center_x + half_w - WALL_THICKNESS * 0.5
	_add_wall("EnemyEncounterWallLeft", left_x, cy)
	_add_wall("EnemyEncounterWallRight", right_x, cy)
	if enable_debug_print:
		print("[WinterEnemyCtrl] 立墙 左=%.0f 右=%.0f，玩家 mask=%d" % [
			left_x, right_x, _player.collision_mask if is_instance_valid(_player) else -1])


func _add_wall(wall_name: String, x: float, y: float) -> void:
	var wall := StaticBody2D.new()
	wall.name = wall_name
	wall.collision_layer = WALL_LAYER
	wall.collision_mask = 0
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(WALL_THICKNESS, 1600.0)
	cs.shape = shape
	wall.add_child(cs)
	add_child(wall)
	wall.global_position = Vector2(x, y)
	_walls.append(wall)


func _unlock_player() -> void:
	if is_instance_valid(_player):
		# 清掉墙层，避免上一次锁残留导致解锁后仍被挡
		_player.collision_mask = _saved_player_mask & ~WALL_LAYER
	for w in _walls:
		if is_instance_valid(w):
			w.queue_free()
	_walls.clear()
	_locked = false
	if enable_debug_print:
		print("[WinterEnemyCtrl] 清怪完成，撤墙，玩家 mask=%d" % [
			_player.collision_mask if is_instance_valid(_player) else -1])


## 镜头中心 / 半宽（世界坐标），无相机时以玩家为中心兜底
func _screen_center_x() -> float:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return _player.global_position.x if is_instance_valid(_player) else 320.0
	return cam.get_screen_center_position().x


func _screen_center_y() -> float:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return _player.global_position.y if is_instance_valid(_player) else 180.0
	return cam.get_screen_center_position().y


func _screen_half_width() -> float:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return 400.0
	return get_viewport_rect().size.x * 0.5 / maxf(cam.zoom.x, 0.01)


## 玩家脚底 y：优先用本体碰撞盒，避免把上方悬挂平台当成“地面”
func _player_foot_y() -> float:
	if not is_instance_valid(_player):
		return 200.0
	for c in _player.find_children("*", "CollisionShape2D", true, false):
		var cs := c as CollisionShape2D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		if cs.shape is RectangleShape2D:
			var s := (cs.shape as RectangleShape2D).size
			return _player.global_position.y + cs.position.y + s.y * 0.5
		if cs.shape is CapsuleShape2D:
			return _player.global_position.y + cs.position.y + (cs.shape as CapsuleShape2D).height * 0.5
	return _player.global_position.y + 20.0


## 只找玩家当前这一层地面：先从脚底上方 8px 打，命中不到再放到 80px 兜底斜坡
## 地面怪不落到 JumpFloor / Pipe 这类跳台上
func _probe_ground_y_at_player_level(x: float, foot_y: float) -> float:
	var y := _ray_ground_y(x, foot_y - 8.0, foot_y + GROUND_PROBE_DOWN)
	if not is_nan(y):
		return y
	y = _ray_ground_y(x, foot_y - GROUND_PROBE_UP, foot_y + GROUND_PROBE_DOWN)
	if not is_nan(y) and y >= foot_y - SAME_LEVEL_TOLERANCE:
		return y
	return NAN


func _ray_ground_y(x: float, from_y: float, to_y: float) -> float:
	var hit := _ray_ground_hit(x, from_y, to_y)
	if hit.is_empty():
		return NAN
	var collider: Object = hit.get("collider", null) as Object
	if _is_jump_platform(collider):
		return NAN
	return float(hit["position"].y)


func _ray_ground_hit(x: float, from_y: float, to_y: float) -> Dictionary:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(Vector2(x, from_y), Vector2(x, to_y), 2)
	query.collide_with_areas = false
	if is_instance_valid(_player):
		query.exclude = [_player.get_rid()]
	return space.intersect_ray(query)


## 跳台/悬挂平台：地面怪不在这些碰撞体上生成
func _is_jump_platform(collider: Object) -> bool:
	if collider == null:
		return false
	var node := collider as Node
	if node == null:
		return false
	var n := String(node.name)
	return n == "JumpFloor" or n == "Pipe" or n.contains("Jump")


## 从预制体根节点本体碰撞体读半高，读不到用兜底值
func _half_height(enemy: Node2D) -> float:
	var cs := enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs != null and cs.shape is RectangleShape2D:
		return (cs.shape as RectangleShape2D).size.y * 0.5
	return 24.0


func _connect_drop(enemy: Node2D) -> void:
	if not enemy.has_signal("drop_requested"):
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var spawner := scene.find_child("DropSpawner", true, false)
	if spawner == null or not spawner.has_method("spawn"):
		return
	enemy.connect("drop_requested", Callable(spawner, "spawn"))
