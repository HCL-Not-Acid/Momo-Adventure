extends Node2D
## 梯子 <-> 地板 穿越桥接
## 挂载节点：level_forest.tscn 中的 Test_Collision/Floors
##
## 规则（与器件方案的对应关系）：
##   1) 底部相连地板（地板顶面 == 梯子最底端单元格底边）
##      F09 F10 J01 J04 J08 J14 J16 J20 J23
##      这些地板的 StaticBody2D 保持存在，但 CollisionShape2D 已在场景文件中开启
##      One Way Collision：从下方可以爬上来，落下来时又能稳稳站在上面。
##
##   2) 顶部相连地板（地板底边 == 梯子最顶端单元格顶边）
##      J02 J03 J07 J09 J10 J15 J19 J21
##      保持普通实心碰撞。当玩家进入该梯子任一 LadderMarker 的 Area2D
##      检测范围时临时关闭这块地板的碰撞，离开后立刻恢复，
##      这样站在上层平台也能下到梯子里。
##
##   3) 其余地板、墙体、所有标记节点一律不改动。
##
## 本脚本只在运行期生效，不做 @tool，因此在编辑器中不会改动任何资源。

@export var player_group: StringName = &"player"
## 找不到玩家形状时的兜底身体尺寸
@export var player_body_size := Vector2(24.0, 40.0)
## 地板与梯子的最大判定间距（像素）
@export var max_link_distance := 24.0
## 水平重叠容差
@export var link_margin := 1.0
## 离开区域后，若身体还嵌在地板里则延迟恢复，避免被顶出去
@export var keep_disabled_while_embedded := true
@export var debug := false

var _links: Array = []            # [{name, rect, shapes, areas, rects}]
var _player: Node2D = null
var _player_shapes: Array = []
var _built := false
var _tries := 0


# ---------------------------------------------------------------- 生命周期

## 尚未成功建立链接时的最大重试次数
const MAX_BUILD_TRIES := 120

func _ready() -> void:
	set_physics_process(true)
	# 延后一帧，等待 Test_Collision 下所有节点的 transform 就绪
	_build_links.call_deferred()


func _physics_process(_delta: float) -> void:
	if not _built:
		_build_links()
		return
	var p := _resolve_player()
	if p == null:
		return
	var prect := _player_rect()
	for l in _links:
		var inside := false
		for r in l["rects"]:
			if (r as Rect2).intersects(prect, true):
				inside = true
				break
		if not inside and keep_disabled_while_embedded:
			# 已走到检测区外，但身体仍与该地板相交时先保持关闭
			inside = (l["rect"] as Rect2).intersection(prect).get_area() > 1.0
		for s in l["shapes"]:
			if is_instance_valid(s) and s.disabled != inside:
				s.disabled = inside


# ---------------------------------------------------------------- 结构解析

func _build_links() -> void:
	_tries += 1
	_links.clear()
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


## 找出横跨梯顶上方、且与梯道水平重叠的那块地板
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
		# 地板必须整体位于梯子上方
		if floor_bottom > lane.position.y + link_margin:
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


# ---------------------------------------------------------------- 玩家解析

func _resolve_player() -> Node2D:
	if is_instance_valid(_player):
		return _player
	var p := _find_player()
	if p == null:
		return null
	_player = p
	_player_shapes = _find_descendant_shapes(p)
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


## 让 LadderMarker 的 Area2D 真正具备检测能力
## （ladder_marker.tscn 的 collision_mask 默认为 0，这里按玩家层动态补齐，
##  不会改动原场景文件）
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


func _find_descendant_shapes(root: Node) -> Array:
	var out: Array = []
	_collect_shapes(root, out, 0)
	return out


func _collect_shapes(n: Node, out: Array, depth: int) -> void:
	if depth > 4:
		return
	for c in n.get_children():
		if c is CollisionShape2D:
			out.append(c)
		else:
			_collect_shapes(c, out, depth + 1)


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


# ---------------------------------------------------------------- 对外接口

## 玩家当前是否处于任一已链接梯子的检测范围内
func is_player_in_ladder_zone() -> bool:
	if _player == null:
		return false
	var prect := _player_rect()
	for l in _links:
		for r in l["rects"]:
			if (r as Rect2).intersects(prect, true):
				return true
	return false


## 当前被桥接管理的顶部相连地板名
func get_top_linked_floors() -> PackedStringArray:
	var out := PackedStringArray()
	for l in _links:
		out.append(String(l["name"]))
	return out


## 手动强制开关顶部地板碰撞（预留给玩家脚本）
func set_top_floors_disabled(value: bool) -> void:
	for l in _links:
		for s in l["shapes"]:
			if is_instance_valid(s):
				s.disabled = value


func _log(msg: String) -> void:
	if debug:
		print("[ladder_floor_bridge] ", msg)
