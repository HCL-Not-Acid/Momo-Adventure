extends Node2D
## 梯子 <-> 地板 穿越桥接
## 挂载节点：level_forest.tscn 中的 Test_Collision/Floors
##
## 规则：
##   1) 底部相连地板：开启 One Way Collision，原生单向平台
##   2) 顶部相连地板：普通实心碰撞。玩家在梯子区域内，临时关闭这块地板碰撞；离开后延迟恢复，防止顶人
##   3) 其余地板、墙体、所有标记节点一律不改动。

@export var player_group: StringName = &"player"
@export var player_body_size := Vector2(24.0, 40.0)
@export var max_link_distance := 24.0
@export var link_margin := 1.0
@export var keep_disabled_while_embedded := true
@export var debug := false
## 【新增】离开梯子后，多久才恢复地板碰撞（秒，0.1~0.15手感最好）
@export var ladder_exit_cooldown: float = 0.12

var _links: Array = []
var _player: Node2D = null
var _player_shapes: Array = []
var _built := false
var _tries := 0
## 【新增】每个链接的冷却计时器
var _link_cooldowns: Dictionary = {}

const MAX_BUILD_TRIES := 120

func _ready() -> void:
	set_physics_process(true)
	_build_links.call_deferred()

func _physics_process(delta: float) -> void:
	if not _built:
		_build_links()
		return
	var p := _resolve_player()
	if p == null:
		return
	var prect := _player_rect()

	for l in _links:
		var inside_area := false
		for r in l["rects"]:
			if (r as Rect2).intersects(prect, true):
				inside_area = true
				break
		
		var should_disable := false
		if inside_area:
			# 在梯子区域内：直接关闭碰撞
			should_disable = true
			_link_cooldowns[l["name"]] = 0.0
		else:
			# 不在梯子里：走冷却 + 内嵌兜底
			if keep_disabled_while_embedded:
				var embedded := (l["rect"] as Rect2).intersection(prect).get_area() > 1.0
				if embedded:
					should_disable = true
					_link_cooldowns[l["name"]] = 0.0
				else:
					# 开始倒计时
					_link_cooldowns[l["name"]] += delta
					should_disable = _link_cooldowns[l["name"]] < ladder_exit_cooldown
			else:
				_link_cooldowns[l["name"]] += delta
				should_disable = _link_cooldowns[l["name"]] < ladder_exit_cooldown

		# 同步碰撞形状开关
		for s in l["shapes"]:
			if is_instance_valid(s) and s.disabled != should_disable:
				s.disabled = should_disable

func _build_links() -> void:
	_tries += 1
	_links.clear()
	_link_cooldowns.clear()
	if get_parent() == null:
		_built = _tries >= MAX_BUILD_TRIES
		return
	var markers := get_parent().get_node_or_null("LadderMarkers")
	if markers == null:
		if _tries >= MAX_BUILD_TRIES:
			_built = true
			_log("未找到同级节点 LadderMarkers，桥接未启用")
		return
	var floor_rects := _collect_floor_rects()
	var floor_shapes := _collect_floor_shapes()
	for group in markers.get_children():
		var areas: Array = []
		var rects: Array = []
		for cell in group.get_children():
			if not (cell is Area2D):
				continue
			var r := _area_rect(cell)
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				continue
			areas.append(cell)
			rects.append(r)
		if areas.is_empty():
			continue
		var lane: Rect2 = rects[0]
		for i in range(1, rects.size()):
			lane = lane.merge(rects[i])
		var top_name := _find_top_floor(lane, floor_rects)
		if top_name == &"":
			continue
		var shapes: Array = floor_shapes.get(top_name, [])
		if shapes.is_empty():
			continue
		_links.append({
			"name": top_name,
			"rect": floor_rects[top_name],
			"shapes": shapes,
			"areas": areas,
			"rects": rects,
		})
		_link_cooldowns[top_name] = 0.0
		_log("梯子 %s -> 顶部相连地板 %s" % [group.name, top_name])
	_built = true

func _collect_floor_rects() -> Dictionary:
	var out := {}
	for c in get_children():
		if c is ColorRect:
			out[c.name] = Rect2(c.global_position, c.size)
	return out

func _collect_floor_shapes() -> Dictionary:
	var out := {}
	for c in get_children():
		if not (c is ColorRect):
			continue
		var list: Array = []
		for body in c.get_children():
			if body is StaticBody2D:
				for s in body.get_children():
					if s is CollisionShape2D:
						list.append(s)
		out[c.name] = list
	return out

## 【已修复】寻找盖在梯子顶端上方的地板
func _find_top_floor(lane: Rect2, floor_rects: Dictionary) -> StringName:
	var best := &""
	var best_dist := INF
	for floor_name in floor_rects.keys():
		var r: Rect2 = floor_rects[floor_name]
		var horiz := minf(r.position.x + r.size.x, lane.position.x + lane.size.x) \
				- maxf(r.position.x, lane.position.x)
		if horiz <= link_margin:
			continue
		var floor_bottom := r.position.y + r.size.y
		# 地板底边不能在梯子顶端下面（地板在梯子内部）
		if floor_bottom < lane.position.y - link_margin:
			continue
		var d: float = absf(lane.position.y - floor_bottom)
		if d > max_link_distance:
			continue
		if d < best_dist:
			best_dist = d
			best = floor_name
	return best

func _area_rect(area: Area2D) -> Rect2:
	for s in area.get_children():
		if s is CollisionShape2D:
			var r := _shape_rect(s)
			if r.size.x > 0.0:
				return r
	return Rect2()

func _shape_rect(s: CollisionShape2D) -> Rect2:
	var sz := Vector2.ZERO
	if s.shape is RectangleShape2D:
		sz = (s.shape as RectangleShape2D).size
	elif s.shape is CapsuleShape2D:
		var cs := s.shape as CapsuleShape2D
		sz = Vector2(cs.radius * 2.0, cs.height)
	elif s.shape is CircleShape2D:
		var ci := s.shape as CircleShape2D
		sz = Vector2.ONE * ci.radius * 2.0
	if sz == Vector2.ZERO:
		return Rect2(s.global_position, player_body_size)
	sz *= s.global_scale
	return Rect2(s.global_position - sz * 0.5, sz)

func _resolve_player() -> Node2D:
	if is_instance_valid(_player):
		return _player
	var p := _find_player()
	if p == null:
		return null
	_player = p
	_player_shapes = []
	_find_descendant_shapes(p, _player_shapes, 0)
	_sync_area_masks(p)
	_log("已锁定玩家节点: %s" % p.get_path())
	return p


func _find_player() -> Node2D:
	if player_group != &"":
		var list := get_tree().get_nodes_in_group(player_group)
		for n in list:
			if n is Node2D:
				return n as Node2D
	var root := get_tree().current_scene
	if root == null:
		return null
	for n in root.find_children("*", "CharacterBody2D", true, false):
		return n as Node2D
	for n in root.find_children("*", "RigidBody2D", true, false):
		return n as Node2D
	return null

func _sync_area_masks(p: Node2D) -> void:
	if not (p is CollisionObject2D):
		return
	var layer: int = (p as CollisionObject2D).collision_layer
	if layer == 0:
		return
	for l in _links:
		for a in l["areas"]:
			if is_instance_valid(a):
				(a as Area2D).collision_mask = layer
				(a as Area2D).monitoring = true

func _find_descendant_shapes(root: Node, out: Array, depth: int):
	if depth > 4:
		return
	for c in root.get_children():
		if c is CollisionShape2D:
			out.append(c)
		else:
			_find_descendant_shapes(c, out, depth + 1)

func _player_rect() -> Rect2:
	var combined := Rect2()
	var found := false
	for s in _player_shapes:
		if not is_instance_valid(s):
			continue
		var r := _shape_rect(s)
		combined = r if not found else combined.merge(r)
		found = true
	if found:
		return combined.grow(1.0)
	if _player == null:
		return Rect2()
	return Rect2(_player.global_position - player_body_size * 0.5, player_body_size)

func is_player_in_ladder_zone() -> bool:
	if _player == null:
		return false
	var prect := _player_rect()
	for l in _links:
		for r in l["rects"]:
			if (r as Rect2).intersects(prect, true):
				return true
	return false

func get_top_linked_floors() -> PackedStringArray:
	var out := PackedStringArray()
	for l in _links:
		out.append(String(l["name"]))
	return out

func set_top_floors_disabled(value: bool) -> void:
	for l in _links:
		for s in l["shapes"]:
			if is_instance_valid(s):
				s.disabled = value
		# 手动设置时重置冷却
		_link_cooldowns[l["name"]] = 0.0 if value else ladder_exit_cooldown

func _log(msg: String) -> void:
	if debug:
		print("[ladder_floor_bridge] ", msg)
