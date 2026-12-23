extends Node2D
## 冬季关卡敌人控制器（挂在 Enemies 节点下；点位坐标全部读场景，脚本不硬编码）。
## Enemies/Group 是触发并锁屏的点位（Gxx），Enemies/GroupBorn 是每波怪物出生点（GBxx），
## 两者按编号一一对应：当前 G01=(96,224) 触发 → GB01=(448,224) 出生，其余编号同理。
## 每波 5~6 只同类怪，20 秒内生成完，每只间隔 >=0.5s；
## 当前点位所有波次的怪全部被击败前，用隐形墙挡住玩家继续向右探索。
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
const EARLY_THRESHOLD_X := 5120.0
const SPAWN_INSET := 48.0          # 从屏幕右缘往里收，避免刷到墙外/镜头外
const SPAWN_JITTER_X := 40.0
const OWL_FLY_HEIGHT := 80.0
const WALL_FORWARD_MARGIN := 260.0 # 墙至少放在玩家前方这么远，给刷怪留空间
const SPAWN_FORWARD_MARGIN := 96.0 # 怪至少生成在玩家前方这么远，避免贴脸
const SAME_LEVEL_TOLERANCE := 32.0 # 只认玩家当前这一层地面（高台不算）
const GROUND_PROBE_UP := 80.0
const GROUND_PROBE_DOWN := 600.0

@export var enable_debug_print: bool = true

var _rng := RandomNumberGenerator.new()
var _points: Array[Dictionary] = []   # {marker, waves, triggered}
var _player: Node2D
var _wall: StaticBody2D
var _saved_player_mask := 0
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


## 一个点位：立墙锁玩家 → 依次刷完所有波 → 等全部怪被击败 → 撤墙解锁
func _run_point(point: Dictionary) -> void:
	_busy = true
	_dead_enemy_ids.clear()
	_lock_player(point)
	var waves := int(point["waves"])
	var spawn_marker := point["spawn"] as Marker2D
	for _w in waves:
		await _spawn_wave(spawn_marker)
		if not is_instance_valid(self):
			return
	if enable_debug_print:
		var sp_name: String = String(spawn_marker.name) if is_instance_valid(spawn_marker) else "无"
		print("[WinterEnemyCtrl] %s 的 %d 波刷完（出生点 %s），等待清怪（存活 %d）" % [
			(point["marker"] as Marker2D).name, waves, sp_name, _active_enemies.size()])
	await _wait_all_defeated()
	if not is_instance_valid(self):
		return
	_unlock_player()
	_busy = false


## 一波：5~6 只同类怪，间隔 >=0.5s，总时长 <=20s
func _spawn_wave(spawn_marker: Marker2D) -> void:
	var count := _rng.randi_range(WAVE_MIN, WAVE_MAX)
	# 三种怪都参与；只有地面怪在 _find_spawn_position 里额外避开跳台
	var type_idx: int = _rng.randi_range(0, ENEMY_SCENES.size() - 1)
	var max_interval := maxf(MIN_INTERVAL, WAVE_WINDOW / float(count - 1))
	var interval := _rng.randf_range(MIN_INTERVAL, max_interval)
	for i in count:
		if not is_instance_valid(self):
			return
		_spawn_one(type_idx, spawn_marker)
		if i < count - 1:
			await get_tree().create_timer(interval).timeout


## 在对应 GBxx 出生点生成一只怪；没有出生点时回退屏幕右侧
func _spawn_one(type_idx: int, spawn_marker: Marker2D) -> void:
	var packed := ENEMY_SCENES[type_idx] as PackedScene
	if packed == null:
		return
	var enemy := packed.instantiate() as Node2D
	if enemy == null:
		return
	var spawn_pos := _find_spawn_position(type_idx, enemy, spawn_marker)
	enemy.position = spawn_pos
	add_child(enemy)
	_active_enemies.append(enemy)
	_connect_drop(enemy)
	if enemy.has_signal("died"):
		enemy.connect("died", Callable(self, "_on_enemy_died").bind(enemy.get_instance_id()))
	if enable_debug_print:
		var sp_name: String = String(spawn_marker.name) if is_instance_valid(spawn_marker) else "屏幕右侧"
		print("[WinterEnemyCtrl] 生成 %s @ %s（出生点 %s）" % [enemy.name, enemy.position, sp_name])


## 优先用对应 GBxx 出生点；地面怪会避开跳台，雪鸮照常出生
func _find_spawn_position(type_idx: int, enemy: Node2D, spawn_marker: Marker2D) -> Vector2:
	if not is_instance_valid(spawn_marker):
		return _find_screen_right_position(type_idx, enemy)
	var x := spawn_marker.global_position.x + _rng.randf_range(-SPAWN_JITTER_X, SPAWN_JITTER_X)
	var marker_y := spawn_marker.global_position.y
	if type_idx == OWL_INDEX:
		# 飞行怪不受地形限制，出生点 y 只作为参考高度
		var owl_gy := _ray_ground_y(x, marker_y - GROUND_PROBE_UP, marker_y + GROUND_PROBE_DOWN)
		if is_nan(owl_gy) or absf(owl_gy - marker_y) > GROUND_PROBE_UP:
			owl_gy = marker_y
		return _enemy_position(type_idx, enemy, x, owl_gy)
	# 地面怪：在出生点附近找一个不是跳台的落点
	var offsets := [0.0, -SPAWN_JITTER_X, SPAWN_JITTER_X,
		-(SPAWN_JITTER_X * 2.0), SPAWN_JITTER_X * 2.0]
	for raw_dx in offsets:
		var gx := x + float(raw_dx)
		var hit := _ray_ground_hit(gx, marker_y - GROUND_PROBE_UP, marker_y + GROUND_PROBE_DOWN)
		var collider: Object = hit.get("collider", null) as Object
		if hit.is_empty() or _is_jump_platform(collider):
			continue
		var gy := float(hit["position"].y)
		if is_nan(gy) or absf(gy - marker_y) > GROUND_PROBE_UP:
			continue
		return _enemy_position(type_idx, enemy, gx, gy)
	# 兜底：玩家当前地面层；仍避开跳台
	var fallback_y := _probe_ground_y_at_player_level(x, _player_foot_y())
	if is_nan(fallback_y):
		fallback_y = marker_y
	return _enemy_position(type_idx, enemy, x, fallback_y)


## 老兜底：屏幕右侧 + 玩家同层地面 + 墙内侧
func _find_screen_right_position(type_idx: int, enemy: Node2D) -> Vector2:
	var foot_y := _player_foot_y()
	var limit_x := _screen_right_x() - SPAWN_INSET
	if is_instance_valid(_wall):
		limit_x = mini(limit_x, _wall.global_position.x - 24.0)
	var min_x := limit_x
	if is_instance_valid(_player):
		min_x = _player.global_position.x + SPAWN_FORWARD_MARGIN
	var hi := maxf(min_x, limit_x)
	var jitter := _rng.randf_range(0.0, SPAWN_JITTER_X)
	var candidates := [
		limit_x - jitter,
		limit_x - 40.0 - jitter,
		limit_x - 80.0 - jitter,
		min_x + jitter,
	]
	for raw_x in candidates:
		var x := clampf(float(raw_x), min_x, hi)
		var gy := _probe_ground_y_at_player_level(x, foot_y)
		if not is_nan(gy) and absf(gy - foot_y) <= SAME_LEVEL_TOLERANCE:
			return _enemy_position(type_idx, enemy, x, gy)
	# 兜底：玩家正前方同层；射线也没命中就用玩家脚底高度
	var fallback_x := maxf(min_x, limit_x)
	var fallback_y := _probe_ground_y_at_player_level(fallback_x, foot_y)
	if is_nan(fallback_y):
		fallback_y = foot_y
	return _enemy_position(type_idx, enemy, fallback_x, fallback_y)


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
	while true:
		var remaining := 0
		for e in _active_enemies:
			if not is_instance_valid(e):
				continue
			if _dead_enemy_ids.has(e.get_instance_id()):
				continue
			if "hp" in e and int(e.get("hp")) <= 0:
				continue
			remaining += 1
		if remaining == 0:
			break
		await get_tree().physics_frame
	_active_enemies.clear()
	_dead_enemy_ids.clear()


## 隐形墙：由 Group 触发，但必须放在出生点右侧，否则会把怪也挡在玩家对面
func _lock_player(point: Dictionary) -> void:
	if _locked:
		return
	_locked = true
	if is_instance_valid(_player):
		_saved_player_mask = _player.collision_mask
		_player.collision_mask = _saved_player_mask | WALL_LAYER
	var cam := get_viewport().get_camera_2d()
	var right_x := _screen_right_x() - 16.0
	var trigger := point["marker"] as Marker2D
	if is_instance_valid(trigger):
		right_x = maxf(right_x, trigger.global_position.x + WALL_FORWARD_MARGIN)
	var spawn := point["spawn"] as Marker2D
	if is_instance_valid(spawn):
		right_x = maxf(right_x, spawn.global_position.x + WALL_FORWARD_MARGIN)
	if is_instance_valid(_player):
		# 镜头 zoom 很大时屏幕右缘可能离玩家很近，留够前方空间给刷怪
		right_x = maxf(right_x, _player.global_position.x + WALL_FORWARD_MARGIN)
	var cy: float = cam.get_screen_center_position().y if cam != null else (
		_player.global_position.y if is_instance_valid(_player) else 0.0)
	var wall := StaticBody2D.new()
	wall.name = "EnemyEncounterWall"
	wall.collision_layer = WALL_LAYER
	wall.collision_mask = 0
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(16.0, 1600.0)
	cs.shape = shape
	wall.add_child(cs)
	add_child(wall)
	wall.global_position = Vector2(right_x, cy)
	_wall = wall
	if enable_debug_print:
		var spawn_x: float = spawn.global_position.x if is_instance_valid(spawn) else -1.0
		print("[WinterEnemyCtrl] 立墙 x=%.0f（出生点 x=%.0f），玩家 mask=%d" % [
			right_x, spawn_x, _player.collision_mask if is_instance_valid(_player) else -1])


func _unlock_player() -> void:
	if is_instance_valid(_player):
		# 清掉墙层，避免上一次锁残留导致解锁后仍被挡
		_player.collision_mask = _saved_player_mask & ~WALL_LAYER
	if is_instance_valid(_wall):
		_wall.queue_free()
	_wall = null
	_locked = false
	if enable_debug_print:
		print("[WinterEnemyCtrl] 清怪完成，撤墙，玩家 mask=%d" % [
			_player.collision_mask if is_instance_valid(_player) else -1])


## 当前屏幕右边缘的世界 x
func _screen_right_x() -> float:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return (_player.global_position.x + 400.0) if is_instance_valid(_player) else 640.0
	var center := cam.get_screen_center_position()
	var half_width := get_viewport_rect().size.x * 0.5 / maxf(cam.zoom.x, 0.01)
	return center.x + half_width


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
