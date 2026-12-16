extends Node2D
class_name JumpFloorLadderBridge

## ============================================================================
## new_forest.tscn · LadderMarkers <-> JumpFloors 梯子桥接脚本
## ----------------------------------------------------------------------------
## 挂载节点：JumpFloors（脚本从这里读取同级的 LadderMarkers）
##
## 实现效果：
##   只有当玩家本体处于梯子 Area2D 区域内、正在向上攀爬、且身体仍在跳台
##   表面下方时，桥接脚本才临时让该跳台可穿过；越过后立即恢复碰撞，
##   并短暂隐藏梯子检测区，使玩家自动退出攀爬并稳稳站到跳台上。
##   其他任何时候（在梯子旁停留、向下移动等），跳台碰撞体始终保持原状；
##   只有站在梯子口上按“下”才恢复梯子检测区并打开局部 gate，让玩家贴着梯子下降。
##
## 对照 level_forest.tscn 的 ladder_floor_bridge.gd，保留其核心机制：
##   1) 显式 link_overrides 优先，几何自动匹配兜底；
##   2) 通行层（passage_layer）机制：攀爬/按下穿过时只把梯子口 32px 的 gate
##      移到专用层，跳台主体始终实心；玩家可穿过，敌人对梯口保持实心；
##   3) gate 平时为实心（可直接站立）：玩家脚部越过跳台表面后才恢复碰撞，
##      保证爬到顶端能稳稳站在跳台上；
##   4) 中心对齐 gate + 到达顶端 landed 后隐藏检测区，自动退出攀爬；
##   5) 攀爬期间抬高玩家 z_index，离开后恢复。
##
## 合作藤蔓通行（玩家2按住小键盘6伸藤，玩家1按W上爬）：
##   - 地形侧只接收玩家发来的 vine_passage_requested / vine_passage_ended；
##   - 按信号给出的平台和形状索引临时挖一个藤蔓口，并把该口切到
##     vine_passage_layer（默认 128，即物理层8），只让发起请求的玩家1穿过；
##   - 玩家1脚底越过台面，或中途松手且身体完全离开平台后，立即还原形状和碰撞；
##   - 固定梯子的 64 层机制保持原样，藤蔓使用独立层避免串扰。
##
## ★ 关键修复（避免之前的梯子判定 bug）：
##   玩家位置判定【只读取玩家本体 CollisionShape2D】——从 CharacterBody2D
##   根节点开始收集，遇到任何 Area2D（AttackArea 攻击框、ClimbDetector
##   攀爬检测器等）立即跳过其整棵子树，绝不让这些检测区域参与位置计算。
##   兜底查找玩家时也只接受本体 layer 含位 1 的 CharacterBody2D/RigidBody2D，
##   防止误锁定敌人/宠物驱动跳台开关。
##
## 本脚本为纯运行期脚本（非 @tool），不改动任何场景数据或其他脚本。
## ============================================================================

const MAX_BUILD_TRIES: int = 120

# ----------------------------------------------------------------------------
# 可导出参数
# ----------------------------------------------------------------------------

@export var player_group: StringName = &"players"
## 找不到玩家本体形状时的兜底身体尺寸（player.tscn 本体为 18×40）
@export var player_body_size: Vector2 = Vector2(18.0, 40.0)
## 梯子与跳台的最大判定间距（像素）
@export var max_link_distance: float = 64.0
## 水平重叠容差
@export var link_margin: float = 1.0
## 梯道左右两侧的判定外扩
@export var lane_edge_margin: float = 4.0
## 中心对齐容差：玩家本体中心与梯道中心水平距离不超过该值才有效
@export var center_align_tolerance: float = 6.0
## 判定“站在跳台表面”的脚部容差
@export var foot_tolerance: float = 6.0
## 判定“身体中心已越过跳台表面”的裕量
@export var top_recover_margin: float = 2.0
## 爬到顶端落地后自动退出攀爬（临时隐藏该梯子的检测区域）
@export var auto_exit_climb_at_top: bool = true
## 触发“向下进入梯子”的输入动作（按存在与否自动过滤）
@export var down_actions: Array[StringName] = [&"climb_down", &"move_down", &"ui_down", &"down"]
## 额外轮询方向下键 / S 键
@export var poll_arrow_and_s_keys: bool = true
## 短按保护阈值（秒）：轻按“下”不触发穿透，需持续按住
@export var down_hold_threshold: float = 0.25
## 攀爬时玩家 z_index
@export var climb_z_index: int = 10
## 【局部通行模式】梯子口通行段宽度（像素）：只有跳台与梯子相连的这一段可上下穿
@export var gate_width: float = 32.0
## 运行期把链接到的跳台形状强制设为单向碰撞（局部通行模式下自动忽略）
@export var force_one_way: bool = true
## 固定梯子通行专用碰撞层（需保证工程内无其他物体使用）
@export var passage_layer: int = 64
## 合作藤蔓通行专用碰撞层（默认物理层8；需保证工程内无其他物体使用）
@export var vine_passage_layer: int = 128

## 梯子分组名 -> 跳台名 的显式对应（按几何位置预先确定，优先于自动匹配）
@export var link_overrides: Dictionary = {
	"LM01": "JF03",
	"LM02": "JF04",
	"LM03": "JF05",
	"LM04": "JF07",
	"LM05": "JF09",
	"LM06": "JF12",
	"LM07": "JF15",
	"LM08": "JF16",
}

@export var debug: bool = false

# ----------------------------------------------------------------------------
# 内部类型（用内部类保证类型安全，避免 Variant 推断警告）
# ----------------------------------------------------------------------------
class Link:
	var name: StringName = &""
	var rect: Rect2 = Rect2()
	var shapes: Array[CollisionShape2D] = []
	var lanes: Array[Rect2] = []
	var zone_rects: Array[Rect2] = []
	var areas: Array[Area2D] = []
	var area_layers: Array[int] = []
	var bodies: Array[StaticBody2D] = []
	var orig_layers: Array[int] = []
	var areas_visible: bool = true
	var active: bool = false
	# 局部通行模式：梯子口宽度的独立碰撞体（与跳台主体同层，可单独切到通行层）
	var gate_bodies: Array[StaticBody2D] = []
	var gate_orig_layers: Array[int] = []
	# 每个梯子口的全局 X 范围（x=min, y=max）
	var gate_ranges: Array[Vector2] = []
	# 挖洞前的形状信息，退出时还原
	var restore_info: Array[Dictionary] = []

## 单次合作藤蔓通行的运行期状态。平台本体不动，只临时改它的形状并新增 gate。
class VineGate:
	var player: Node2D = null
	var platform: Node = null
	var shape: CollisionShape2D = null
	var body: Node2D = null
	var gate: StaticBody2D = null
	var gate_shape: CollisionShape2D = null
	var base_layer: int = 2
	var gate_rect: Rect2 = Rect2()
	var top_y: float = 0.0
	var vine_x: float = 0.0
	var ending: bool = false
	var restore_info: Dictionary = {}
	# 通行期间临时改过的碰撞掩码，结束时逐项还原
	var saved_masks: Array[Dictionary] = []
	# 与藤蔓口重叠的固定梯子 gate：临时并入藤蔓层，结束时恢复原层
	var overlapped_fixed_gates: Array[Dictionary] = []

var _links: Array[Link] = []
var _player: Node2D = null
var _player_shapes: Array[CollisionShape2D] = []
var _built: bool = false
var _tries: int = 0
var _player_base_z: int = 0
var _player_z_boosted: bool = false
var _down_hold_time: float = 0.0
var _node_added_connected: bool = false
# 藤蔓信号监听：instance_id -> 位标志（1=requested，2=ended）
var _vine_listener_ids: Dictionary = {}
var _vine_gate: VineGate = null

# ----------------------------------------------------------------------------
# 生命周期
# ----------------------------------------------------------------------------

func _ready() -> void:
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	if not _built:
		_build_links()
		return

	# 藤蔓信号由玩家侧补发；玩家可能晚于本节点入树，所以每帧补连一次。
	_connect_vine_signals()
	_update_vine_passage()

	var p: Node2D = _resolve_player()
	if p == null:
		_set_all_areas_detectable(true)
		_update_player_z(false)
		_down_hold_time = 0.0
		return

	var prect: Rect2 = _player_rect()
	var velocity: Vector2 = _player_velocity()
	var climbing_up: bool = _is_player_climbing_up(velocity)
	var down: bool = _down_pressed()
	if down:
		_down_hold_time += delta
	else:
		_down_hold_time = 0.0
	var down_held: bool = _down_hold_time >= down_hold_threshold
	var in_any_zone: bool = false

	for link in _links:
		var floor_top: float = link.rect.position.y
		var floor_bottom: float = floor_top + link.rect.size.y
		var head: float = prect.position.y
		var feet: float = prect.position.y + prect.size.y

		# 玩家本体必须真实处于该梯子的 Area2D 区域内
		var in_ladder_zone: bool = _in_zone(link.zone_rects, prect)
		if in_ladder_zone:
			in_any_zone = true

		# 本体中心必须落在梯子口 32px 段内（水平门控）
		var over_gate: bool = _over_gate_x(link, prect)
		# ★ 上/下攀爬统一使用同一水平范围：玩家中心与梯道中心对齐。
		# 这与 _body_in_lane() 的攀爬触发门控一致：该位置不能向上爬，就不能向下爬。
		var climb_aligned: bool = _center_aligned_x(link, prect)

		# ★ 修正后的地面判定：脚部贴在跳台顶面附近，且身体头部在顶面之上
		#   （排除身体仍嵌在跳台里的情况，站立时 gate 必须是实心的）
		var on_top: bool = over_gate and absf(feet - floor_top) <= foot_tolerance \
				and head < floor_top

		# 上穿：正在向上爬 + 对准梯子口 + 脚部还在表面下方（尚未站到表面上）。
		# ★ 用脚部(feet)判定并排除 on_top：脚一越过表面就立即停止上穿，gate 恢复
		#   实心，玩家可直接站立；即使仍按着上键也不会把 gate 再次关掉导致掉落。
		var pass_up: bool = climbing_up and over_gate and climb_aligned and not on_top \
				and feet > floor_top - top_recover_margin

		# 下穿：必须是【真正站在跳台上】+ 持续按住“下”+ 与上穿相同的水平对齐范围。
		# ★ 短按 down_held=false，不会误触发；站在 gate 边缘但不对齐梯道时不会掉落。
		var pass_down: bool = down_held and on_top and climb_aligned

		# 穿越中延续（gate 已关闭时锁存，直到本次穿越结束）：
		#   - 上穿：脚部还在表面下方、尚未站到表面上时延续；脚一越过表面就恢复，
		#     让玩家稳稳站在 gate 上（不会一路穿过去掉落）。
		#   - 下穿：脚已落到表面下方且身体还没完全穿过跳台带区时延续，
		#     避免半路恢复把玩家夹在跳台里；身体完全越过底边后立即恢复。
		var keep_open: bool = false
		if link.active and over_gate:
			var going_up: bool = climbing_up and feet > floor_top and not on_top
			var going_down: bool = feet > floor_top + foot_tolerance and head < floor_bottom
			keep_open = going_up or going_down

		# ★ 局部通行模式：只切换梯子口 gate 的碰撞，跳台其余部分始终实心
		var disable: bool = pass_up or pass_down or keep_open

		if disable != link.active:
			link.active = disable
			_log("跳台 %s 碰撞 -> %s" % [String(link.name), "关闭" if disable else "恢复"])
		_apply_passage_layer(link, disable)

		# 站在跳台梯子口按“下”：先恢复梯子检测区，让玩家能重新进入攀爬状态。
		# 只有玩家中心对齐梯道时才恢复，避免边缘位置直接掉落。
		var wants_down_ladder: bool = down and on_top and climb_aligned

		# 爬到顶端：gate 已恢复实心且玩家真正站稳在跳台上 -> 隐藏该梯子检测区，
		# 让玩家的 ClimbDetector 失去重叠，自动退出攀爬并稳稳站上跳台。
		# 玩家想按“下”回梯子时不隐藏，否则无法再次进入攀爬。
		var landed: bool = auto_exit_climb_at_top and not disable and on_top \
				and climb_aligned and not wants_down_ladder
		# 攀爬触发门控：本体与梯道接触，或正站在梯子口准备向下进入。
		var gate: bool = _body_in_lane(link, prect) or wants_down_ladder
		_set_link_areas_detectable(link, not landed and gate)

	_update_player_z(in_any_zone)


## 进梯道抬高 z_index，离开恢复
func _update_player_z(in_zone: bool) -> void:
	if _player == null or not is_instance_valid(_player):
		_player_z_boosted = false
		return
	if in_zone and not _player_z_boosted:
		_player_base_z = _player.z_index
		_player.z_index = maxi(_player_base_z, climb_z_index)
		_player_z_boosted = true
	elif not in_zone and _player_z_boosted:
		_player.z_index = _player_base_z
		_player_z_boosted = false


# ----------------------------------------------------------------------------
# 链接构建
# ----------------------------------------------------------------------------

func _build_links() -> void:
	_tries += 1
	_links.clear()
	var markers: Node = _resolve_markers()
	if markers == null:
		if _tries >= MAX_BUILD_TRIES:
			_built = true
			_log("未找到同级节点 LadderMarkers，桥接未启用")
		return

	var floor_rects: Dictionary = _collect_floor_rects()
	var floor_shapes: Dictionary = _collect_floor_shapes()
	# 按顶板聚合：多个梯子共用同一跳台时合并，避免开关互相覆盖
	var per_floor: Dictionary = {}

	for group in markers.get_children():
		var zone_rects: Array[Rect2] = []
		var areas: Array[Area2D] = []
		for cell in group.get_children():
			if not (cell is Area2D):
				continue
			var r: Rect2 = _area_rect(cell as Area2D)
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				continue
			zone_rects.append(r)
			areas.append(cell as Area2D)
		if zone_rects.is_empty():
			continue

		var lane: Rect2 = zone_rects[0]
		for i in range(1, zone_rects.size()):
			lane = lane.merge(zone_rects[i])

		# 显式映射优先（如 LM03 -> JF05），未命中则几何自动匹配
		var top_name: StringName = &""
		var override: String = str(link_overrides.get(String(group.name), ""))
		if override != "" and floor_rects.has(StringName(override)):
			top_name = StringName(override)
		else:
			top_name = _find_top_floor(lane, floor_rects)
		if top_name == &"":
			_log("梯子 %s 未找到对应跳台（覆盖项：%s）" % [String(group.name), override])
			continue

		var shapes_variant: Variant = floor_shapes.get(StringName(top_name), null)
		if shapes_variant == null:
			continue
		var shapes: Array[CollisionShape2D] = shapes_variant as Array[CollisionShape2D]
		if shapes == null or shapes.is_empty():
			continue

		var entry: Link
		if per_floor.has(top_name):
			entry = per_floor[top_name] as Link
		else:
			entry = Link.new()
			entry.name = top_name
			entry.rect = floor_rects[StringName(top_name)] as Rect2
			entry.shapes = shapes
			per_floor[top_name] = entry
		entry.lanes.append(lane)
		entry.zone_rects.append_array(zone_rects)
		entry.areas.append_array(areas)
		for a in areas:
			entry.area_layers.append((a as Area2D).collision_layer)
		_log("梯子 %s -> 顶部跳台 %s" % [String(group.name), String(top_name)])

	for key in per_floor.keys():
		var e: Link = per_floor[key] as Link
		var bodies: Array[StaticBody2D] = []
		var orig_layers: Array[int] = []
		for s in e.shapes:
			if not is_instance_valid(s):
				continue
			var body: Node = s.get_parent()
			if body is StaticBody2D and not bodies.has(body):
				bodies.append(body as StaticBody2D)
				orig_layers.append((body as StaticBody2D).collision_layer)
		e.bodies = bodies
		e.orig_layers = orig_layers
		e.areas_visible = true
		e.active = false
		_links.append(e)

	# 局部通行模式：把每个跳台挖出梯子口宽度的独立 gate，其余部分保持实心
	_build_local_gates()
	_grant_enemies_passage_layer()
	_built = true
	_log("桥接构建完成：%d 个链接（局部通行段 %.0fpx）" % [_links.size(), gate_width])


## 局部通行：为每个梯子口创建一个宽度 gate_width 的独立碰撞体，
## 并把原跳台碰撞在该处挖洞；跳台其余部分保持实心不变。
func _build_local_gates() -> void:
	for link in _links:
		if link.lanes.is_empty() or link.rect.size.x <= 0.0:
			continue
		var floor_x0: float = link.rect.position.x
		var floor_x1: float = floor_x0 + link.rect.size.x
		var floor_y0: float = link.rect.position.y
		var floor_y1: float = floor_y0 + link.rect.size.y
		var half_w: float = maxf(gate_width, 2.0) * 0.5
		for lane in link.lanes:
			var cx: float = lane.position.x + lane.size.x * 0.5
			var gx0: float = maxf(cx - half_w, floor_x0)
			var gx1: float = minf(cx + half_w, floor_x1)
			if gx1 - gx0 < 2.0:
				continue
			link.gate_ranges.append(Vector2(gx0, gx1))
			var base_layer: int = link.orig_layers[0] if not link.orig_layers.is_empty() else 2
			_create_gate_body(link, gx0, gx1, floor_y0, floor_y1, base_layer)
		_carve_floor_shapes(link)


func _create_gate_body(link: Link, gx0: float, gx1: float, y0: float, y1: float, base_layer: int) -> void:
	var gb: StaticBody2D = StaticBody2D.new()
	gb.name = "Gate_%s_%d" % [String(link.name), link.gate_bodies.size()]
	gb.collision_layer = base_layer
	gb.collision_mask = 0
	add_child(gb)
	gb.global_position = Vector2.ZERO
	var gs: CollisionShape2D = CollisionShape2D.new()
	var rs: RectangleShape2D = RectangleShape2D.new()
	rs.size = Vector2(gx1 - gx0, y1 - y0)
	gs.shape = rs
	# 实心 gate：从下方穿越时靠 layer 切换放行，恢复后就是普通实心平台，
	# 玩家爬到顶端可直接站立（不设 one_way，避免到顶后无法接住玩家）
	gs.one_way_collision = false
	gs.position = Vector2((gx0 + gx1) * 0.5, (y0 + y1) * 0.5)
	gb.add_child(gs)
	link.gate_bodies.append(gb)
	link.gate_orig_layers.append(base_layer)


## 把跳台碰撞体在梯子口 X 区间挖空，剩余左右段仍挂在原 body 上（实心）
func _carve_floor_shapes(link: Link) -> void:
	if link.gate_ranges.is_empty():
		return
	for s in link.shapes:
		if not is_instance_valid(s) or not (s.shape is RectangleShape2D):
			continue
		var body: Node = s.get_parent()
		if not (body is Node2D):
			continue
		var body_node: Node2D = body as Node2D
		var orig: RectangleShape2D = s.shape as RectangleShape2D
		var orig_pos: Vector2 = s.position
		var local_ranges: Array[Vector2] = []
		for rg in link.gate_ranges:
			local_ranges.append(Vector2(rg.x - body_node.global_position.x, \
					rg.y - body_node.global_position.x))
		var sx0: float = s.position.x - orig.size.x * 0.5
		var sx1: float = s.position.x + orig.size.x * 0.5
		var pieces: Array[Vector2] = []
		var cursor: float = sx0
		var changed: bool = false
		for rg in local_ranges:
			var a: float = maxf(rg.x, sx0)
			var b: float = minf(rg.y, sx1)
			if b <= a:
				continue
			if a > cursor + 0.5:
				pieces.append(Vector2(cursor, a))
			cursor = maxf(cursor, b)
			changed = true
		if not changed:
			continue
		if sx1 > cursor + 0.5:
			pieces.append(Vector2(cursor, sx1))
		link.restore_info.append({
			"shape": s,
			"shape_res": orig,
			"pos": orig_pos,
			"added": [],
		})
		var info: Dictionary = link.restore_info[link.restore_info.size() - 1]
		var added: Array = []
		if pieces.is_empty():
			s.disabled = true
		else:
			for i in pieces.size():
				var p: Vector2 = pieces[i]
				var ns: CollisionShape2D
				if i == 0:
					ns = s
					ns.shape = orig.duplicate()
				else:
					ns = CollisionShape2D.new()
					ns.shape = orig.duplicate()
					body_node.add_child(ns)
					added.append(ns)
				var rs: RectangleShape2D = ns.shape as RectangleShape2D
				rs.size = Vector2(p.y - p.x, orig.size.y)
				ns.position = Vector2((p.x + p.y) * 0.5, orig_pos.y)
		info["added"] = added
		_log("跳台 %s 碰撞已挖出梯子口：%d 段" % [String(link.name), pieces.size()])


func _restore_link_shapes(link: Link) -> void:
	for info in link.restore_info:
		var added: Array = info.get("added", []) as Array
		for n in added:
			if is_instance_valid(n):
				n.queue_free()
		var s: CollisionShape2D = info.get("shape") as CollisionShape2D
		if is_instance_valid(s):
			s.shape = info.get("shape_res") as Shape2D
			s.position = info.get("pos")
			s.disabled = false


func _exit_tree() -> void:
	_end_vine_passage(true)
	for link in _links:
		_apply_passage_layer(link, false)
		_restore_link_shapes(link)
		for gb in link.gate_bodies:
			if is_instance_valid(gb):
				gb.queue_free()


## 定位 LadderMarkers（与 JumpFloors 同级）
func _resolve_markers() -> Node:
	var parent: Node = get_parent()
	if parent != null:
		var sibling: Node = parent.get_node_or_null(^"LadderMarkers")
		if sibling != null:
			return sibling
	var root: Node = get_tree().current_scene
	if root != null:
		return root.get_node_or_null(^"LadderMarkers")
	return null


## 运行期把链接跳台设为单向碰撞
func _ensure_one_way_top_floors() -> void:
	for link in _links:
		for s in link.shapes:
			if is_instance_valid(s) and not s.one_way_collision:
				s.one_way_collision = true
				_log("跳台 %s 形状已设为单向（运行期）" % String(link.name))


func _collect_floor_rects() -> Dictionary:
	var out: Dictionary = {}
	for c in get_children():
		var rect: Rect2 = _node_floor_rect(c)
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			out[c.name] = rect
	return out


func _collect_floor_shapes() -> Dictionary:
	var out: Dictionary = {}
	for c in get_children():
		var list: Array[CollisionShape2D] = _node_floor_shapes(c)
		if not list.is_empty():
			out[c.name] = list
	return out


func _node_floor_rect(c: Node) -> Rect2:
	if c is ColorRect:
		var cr: ColorRect = c as ColorRect
		return Rect2(cr.global_position, cr.size)
	var rect: Rect2 = Rect2()
	var found: bool = false
	for s in _node_floor_shapes(c):
		var r: Rect2 = _shape_rect(s)
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		rect = r if not found else rect.merge(r)
		found = true
	return rect


func _node_floor_shapes(c: Node) -> Array[CollisionShape2D]:
	var list: Array[CollisionShape2D] = []
	if c is CollisionObject2D:
		for s in c.get_children():
			if s is CollisionShape2D:
				list.append(s as CollisionShape2D)
		return list
	for body in c.get_children():
		if body is CollisionObject2D:
			for s in body.get_children():
				if s is CollisionShape2D:
					list.append(s as CollisionShape2D)
	return list


## 找出梯道正上方（或嵌入梯道顶部带区）的跳台
func _find_top_floor(lane: Rect2, floor_rects: Dictionary) -> StringName:
	var best: StringName = &""
	var best_score: float = INF
	for key in floor_rects.keys():
		var r: Rect2 = floor_rects[key] as Rect2
		var horiz: float = minf(r.position.x + r.size.x, lane.position.x + lane.size.x) \
				- maxf(r.position.x, lane.position.x)
		if horiz <= link_margin:
			continue
		var floor_top: float = r.position.y
		var floor_bottom: float = r.position.y + r.size.y
		# 跳台必须在梯道范围内、或略高于梯道顶端（允许 ladder top 嵌入跳台带区）
		if floor_top > lane.position.y + lane.size.y:
			continue
		if floor_bottom < lane.position.y - max_link_distance:
			continue
		var score: float = absf(floor_top - lane.position.y)
		if score < best_score:
			best_score = score
			best = StringName(key)
	return best


func _area_rect(area: Area2D) -> Rect2:
	for s in area.get_children():
		if s is CollisionShape2D:
			var r: Rect2 = _shape_rect(s as CollisionShape2D)
			if r.size.x > 0.0:
				return r
	return Rect2()


func _shape_rect(s: CollisionShape2D) -> Rect2:
	var sz: Vector2 = Vector2.ZERO
	if s.shape is RectangleShape2D:
		sz = (s.shape as RectangleShape2D).size
	elif s.shape is CapsuleShape2D:
		var cs: CapsuleShape2D = s.shape as CapsuleShape2D
		sz = Vector2(cs.radius * 2.0, cs.height)
	elif s.shape is CircleShape2D:
		var ci: CircleShape2D = s.shape as CircleShape2D
		sz = Vector2.ONE * ci.radius * 2.0
	if sz == Vector2.ZERO:
		return Rect2(s.global_position, player_body_size)
	sz *= s.global_scale
	return Rect2(s.global_position - sz * 0.5, sz)


# ----------------------------------------------------------------------------
# 玩家解析（严格排除 Area2D）
# ----------------------------------------------------------------------------

func _resolve_player() -> Node2D:
	if is_instance_valid(_player):
		return _player
	var p: Node2D = _find_player()
	if p == null:
		return null
	_player = p
	# ★ 只收集玩家本体碰撞形状，绝不混入攻击框/攀爬检测器等 Area2D
	_player_shapes = _collect_player_body_shapes(p)
	_sync_area_masks(p)
	_log("已锁定玩家节点：%s（本体形状 %d 个）" % [String(p.get_path()), _player_shapes.size()])
	return p


func _find_player() -> Node2D:
	if player_group != &"":
		var list: Array[Node] = get_tree().get_nodes_in_group(player_group)
		for n in list:
			if n is Node2D:
				return n as Node2D
	var root: Node = get_tree().current_scene
	if root == null:
		return null
	# 兜底只接受本体 layer 含位 1 的 CharacterBody2D/RigidBody2D
	for n in root.find_children("*", "CharacterBody2D", true, false):
		var cb: CharacterBody2D = n as CharacterBody2D
		if (cb.collision_layer & 1) != 0:
			return cb as Node2D
	for n in root.find_children("*", "RigidBody2D", true, false):
		var rb: RigidBody2D = n as RigidBody2D
		if (rb.collision_layer & 1) != 0:
			return rb as Node2D
	return null


## ★ 核心：只从玩家本体（CollisionObject2D 且非 Area2D）收集 CollisionShape2D。
## 遇到任何 Area2D（AttackArea 攻击框、ClimbDetector 攀爬检测器等）立即跳过整棵子树，
## 其内部的 CollisionShape2D 一律不参与位置判定 —— 避免之前的梯子判定 bug。
func _collect_player_body_shapes(root: Node2D) -> Array[CollisionShape2D]:
	var out: Array[CollisionShape2D] = []
	if root is Area2D:
		return out
	_collect_body_shapes_recursive(root, out, 0)
	return out


func _collect_body_shapes_recursive(n: Node, out: Array[CollisionShape2D], depth: int) -> void:
	if depth > 3:
		return
	for c in n.get_children():
		if c is Area2D:
			# 攻击框 / 攀爬检测器 / 其他检测区：整棵子树排除
			continue
		if c is CollisionShape2D:
			out.append(c as CollisionShape2D)
		elif c is CollisionObject2D:
			# 其他物理体（如宠物本体）不属于玩家本体，跳过
			continue
		else:
			_collect_body_shapes_recursive(c, out, depth + 1)


## 让 LadderMarker 的 Area2D 具备检测能力（不改动原场景文件）
func _sync_area_masks(p: Node2D) -> void:
	if not (p is CollisionObject2D):
		return
	var layer: int = (p as CollisionObject2D).collision_layer
	if layer == 0:
		return
	for link in _links:
		for a in link.areas:
			if is_instance_valid(a):
				a.collision_mask = layer
				a.monitoring = true


## 玩家本体矩形（仅由本体形状合并而成）
func _player_rect() -> Rect2:
	var combined: Rect2 = Rect2()
	var found: bool = false
	for s in _player_shapes:
		if not is_instance_valid(s):
			continue
		var r: Rect2 = _shape_rect(s)
		combined = r if not found else combined.merge(r)
		found = true
	if found:
		return combined.grow(1.0)
	if _player == null:
		return Rect2()
	return Rect2(_player.global_position - player_body_size * 0.5, player_body_size)


# ----------------------------------------------------------------------------
# 判定
# ----------------------------------------------------------------------------

func _in_zone(zone_rects: Array[Rect2], prect: Rect2) -> bool:
	for r in zone_rects:
		if r.intersection(prect).get_area() > 4.0:
			return true
	return false


## 站在跳台表面且与梯道中心水平对齐
func _standing_over_lane(link: Link, prect: Rect2) -> bool:
	var feet: float = prect.position.y + prect.size.y
	if absf(feet - link.rect.position.y) > foot_tolerance:
		return false
	return _center_aligned_x(link, prect)


func _center_aligned_x(link: Link, prect: Rect2) -> bool:
	var center_x: float = prect.position.x + prect.size.x * 0.5
	for lane in link.lanes:
		if absf(center_x - (lane.position.x + lane.size.x * 0.5)) <= center_align_tolerance:
			return true
	return false


func _over_lane_x(link: Link, prect: Rect2) -> bool:
	var center_x: float = prect.position.x + prect.size.x * 0.5
	for lane in link.lanes:
		var r: Rect2 = lane.grow(lane_edge_margin)
		if center_x >= r.position.x and center_x <= r.position.x + r.size.x:
			return true
	return false


## 攀爬门控：本体与梯道实际接触 + 中心对齐
func _body_in_lane(link: Link, prect: Rect2) -> bool:
	for lane in link.lanes:
		var inter: Rect2 = lane.intersection(prect)
		if inter.size.y > 1.0 and _center_aligned_x(link, prect):
			return true
	return false


## 玩家本体中心是否落在某个梯子口 gate 的 X 范围内
func _over_gate_x(link: Link, prect: Rect2) -> bool:
	var cx: float = prect.position.x + prect.size.x * 0.5
	for rg in link.gate_ranges:
		if cx >= rg.x - lane_edge_margin and cx <= rg.y + lane_edge_margin:
			return true
	return false


## 站在跳台表面且正对梯子口 gate（用于“按下向下穿”）
func _standing_over_gate(link: Link, prect: Rect2) -> bool:
	var feet: float = prect.position.y + prect.size.y
	if absf(feet - link.rect.position.y) > foot_tolerance:
		return false
	return _over_gate_x(link, prect)


func _embedded_in_band(floor_rect: Rect2, prect: Rect2) -> bool:
	return floor_rect.intersection(prect).get_area() > 1.0


func _player_velocity() -> Vector2:
	if _player is CharacterBody2D:
		return (_player as CharacterBody2D).velocity
	return Vector2.ZERO


## 玩家是否正在梯子上【向上】攀爬。
## Godot 2D 中 y 轴向下为正，因此向上移动时 velocity.y 为负。
## 优先读取玩家脚本的 is_climbing_ladder 状态，避免把跳跃上升误判为攀爬。
func _is_player_climbing_up(velocity: Vector2) -> bool:
	if velocity.y >= -1.0:
		return false
	if _player == null or not is_instance_valid(_player):
		return false
	var climbing: Variant = _player.get(&"is_climbing_ladder")
	if climbing is bool:
		return climbing as bool
	# 玩家脚本未提供攀爬状态时，退化判定为“明显向上移动”
	return true


# ----------------------------------------------------------------------------
# 通行层 / 检测区开关
# ----------------------------------------------------------------------------

func _apply_passage_layer(link: Link, disable: bool) -> void:
	# 局部通行：只切换梯子口 gate 的碰撞层；跳台主体永远保持原层实心
	for i in link.gate_bodies.size():
		var gb: StaticBody2D = link.gate_bodies[i]
		if not is_instance_valid(gb):
			continue
		var want: int = passage_layer if disable else link.gate_orig_layers[i]
		if gb.collision_layer != want:
			gb.collision_layer = want
			_log("跳台 %s 梯子口 %d 碰撞层 -> %d" % [String(link.name), i, want])


func _grant_enemies_passage_layer() -> void:
	for n in get_tree().get_nodes_in_group("enemies"):
		_grant_passage_layer_if_enemy(n)
	if not _node_added_connected:
		get_tree().node_added.connect(_on_node_added_for_passage)
		_node_added_connected = true


func _on_node_added_for_passage(n: Node) -> void:
	_grant_passage_layer_if_enemy(n)


func _grant_passage_layer_if_enemy(n: Node) -> void:
	if not (n is CharacterBody2D):
		return
	var body: CharacterBody2D = n as CharacterBody2D
	var is_enemy: bool = body.is_in_group(&"enemies") or \
			(body.collision_layer == 0 and body.collision_mask == 2)
	if is_enemy and (body.collision_mask & passage_layer) == 0:
		body.collision_mask |= passage_layer


func _set_link_areas_detectable(link: Link, detectable: bool) -> void:
	if link.areas_visible == detectable:
		return
	link.areas_visible = detectable
	for i in link.areas.size():
		var a: Area2D = link.areas[i]
		if is_instance_valid(a):
			a.collision_layer = link.area_layers[i] if detectable else 0
	_log("梯子检测区 -> %s" % ("恢复" if detectable else "隐藏（已到顶端）"))


func _set_all_areas_detectable(detectable: bool) -> void:
	for link in _links:
		_set_link_areas_detectable(link, detectable)


func _down_pressed() -> bool:
	for a in down_actions:
		if InputMap.has_action(String(a)) and Input.is_action_pressed(String(a)):
			return true
	if poll_arrow_and_s_keys:
		if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
			return true
	return false


# ----------------------------------------------------------------------------
# 合作藤蔓：信号监听 / 临时通行
# ----------------------------------------------------------------------------

## 每帧补连玩家侧信号。玩家脚本声明这两个信号后即可接入，无需给平台加分组或标记。
func _connect_vine_signals() -> void:
	var candidates: Array[Node] = []
	var root: Node = get_tree().current_scene
	if root != null:
		_collect_vine_signal_candidates(root, candidates, 0)
	for n in get_tree().get_nodes_in_group(String(player_group)):
		if not candidates.has(n):
			candidates.append(n)
	for n in candidates:
		if not is_instance_valid(n) or n == self:
			continue
		var id: int = n.get_instance_id()
		var flags: int = int(_vine_listener_ids.get(id, 0))
		if n.has_signal(&"vine_passage_requested") and (flags & 1) == 0:
			n.connect(&"vine_passage_requested", Callable(self, "_on_vine_passage_requested"))
			flags |= 1
		if n.has_signal(&"vine_passage_ended") and (flags & 2) == 0:
			n.connect(&"vine_passage_ended", Callable(self, "_on_vine_passage_ended"))
			flags |= 2
		if flags != 0:
			_vine_listener_ids[id] = flags


func _collect_vine_signal_candidates(n: Node, out: Array[Node], depth: int) -> void:
	if depth > 8:
		return
	for c in n.get_children():
		if c.has_signal(&"vine_passage_requested") or c.has_signal(&"vine_passage_ended"):
			out.append(c)
		_collect_vine_signal_candidates(c, out, depth + 1)


## 玩家1沿藤上爬、本次移动前发出。重复请求沿用当前通行状态。
func _on_vine_passage_requested(player: Node2D, platform: Node, shape_index: int, \
		vine_x: float, platform_top_y: float) -> void:
	if not is_instance_valid(player) or platform == null:
		return
	if _vine_gate != null:
		var vg: VineGate = _vine_gate
		if is_instance_valid(vg.player) and vg.player == player \
				and _same_vine_platform(platform, vg.platform) \
				and _same_vine_shape(vg.shape, shape_index) \
				and absf(vine_x - vg.vine_x) <= 4.0 \
				and absf(platform_top_y - vg.top_y) <= 4.0:
			return
		_end_vine_passage(true)

	var gate: VineGate = _begin_vine_passage(player, platform, shape_index, vine_x, platform_top_y)
	if gate != null:
		_vine_gate = gate
	else:
		_log("藤蔓通行未建立：平台 %s 形状 %d 无法临时挖口" % [String(platform.name), shape_index])


## 玩家1登顶 / 离开藤蔓，或玩家2松开 6 时发出。
func _on_vine_passage_ended(player: Node2D, platform: Node) -> void:
	var vg: VineGate = _vine_gate
	if vg == null:
		return
	var matches_player: bool = is_instance_valid(player) and player == vg.player
	var matches_platform: bool = platform != null and _same_vine_platform(platform, vg.platform)
	# 松手信号可能由玩家2节点发出，此时以平台身份识别同一次通行。
	if matches_platform or (matches_player and platform == null):
		vg.ending = true


## 脚底越过台面即还原；中途结束时若身体仍在平台内，等自然下落完全离开再还原。
func _update_vine_passage() -> void:
	var vg: VineGate = _vine_gate
	if vg == null:
		return
	if not is_instance_valid(vg.player) or not is_instance_valid(vg.shape) \
			or not is_instance_valid(vg.gate):
		_end_vine_passage(true)
		return
	var prect: Rect2 = _vine_player_rect(vg.player)
	if prect.size.x <= 0.0:
		return
	var crossed_top: bool = prect.end.y <= vg.top_y + top_recover_margin
	var still_inside: bool = vg.gate_rect.intersection(prect).get_area() > 1.0
	if crossed_top and not still_inside:
		_end_vine_passage(true)
		return
	if vg.ending and not still_inside:
		_end_vine_passage(true)


func _begin_vine_passage(player: Node2D, platform: Node, shape_index: int, \
		vine_x: float, platform_top_y: float) -> VineGate:
	var shape: CollisionShape2D = _resolve_vine_shape(platform, shape_index)
	if shape == null or not is_instance_valid(shape) or not (shape.shape is RectangleShape2D):
		return null
	var body_node: Node2D = shape.get_parent() as Node2D
	if body_node == null:
		return null
	var shape_rect: Rect2 = _shape_rect(shape)
	if shape_rect.size.x <= 0.0 or shape_rect.size.y <= 0.0:
		return null

	var half_w: float = maxf(gate_width, 2.0) * 0.5
	var world_a: float = clampf(vine_x - half_w, shape_rect.position.x, shape_rect.end.x)
	var world_b: float = clampf(vine_x + half_w, shape_rect.position.x, shape_rect.end.x)
	if world_b - world_a < 2.0:
		return null

	var base_layer: int = 2
	if body_node is CollisionObject2D:
		base_layer = (body_node as CollisionObject2D).collision_layer

	var vg: VineGate = VineGate.new()
	vg.player = player
	vg.platform = platform
	vg.shape = shape
	vg.body = body_node
	vg.base_layer = base_layer
	vg.vine_x = vine_x
	vg.top_y = platform_top_y
	vg.gate_rect = Rect2(world_a, shape_rect.position.y, world_b - world_a, shape_rect.size.y)

	# gate 先建好（此时与原平台同层），再把原形状在藤蔓 X 处挖空。
	var gate_body: StaticBody2D = StaticBody2D.new()
	gate_body.name = "VineGate_%s_%d" % [String(shape.name), player.get_instance_id()]
	gate_body.collision_layer = base_layer
	gate_body.collision_mask = 0
	add_child(gate_body)
	gate_body.global_position = Vector2.ZERO
	var gate_shape: CollisionShape2D = CollisionShape2D.new()
	var gate_resource: RectangleShape2D = RectangleShape2D.new()
	gate_resource.size = vg.gate_rect.size
	gate_shape.shape = gate_resource
	gate_shape.one_way_collision = shape.one_way_collision
	gate_shape.position = vg.gate_rect.position + vg.gate_rect.size * 0.5
	gate_body.add_child(gate_shape)
	vg.gate = gate_body
	vg.gate_shape = gate_shape

	if not _carve_vine_shape(vg, shape, body_node, world_a, world_b):
		gate_body.queue_free()
		return null

	# 通行层：只有发起请求的玩家1清掉该层掩码，其他玩家/敌人保留该层掩码，
	# 因此玩家1能穿过 gate，玩家2和敌人仍按原碰撞被挡住。
	gate_body.collision_layer = vine_passage_layer
	_switch_overlapped_fixed_gates(vg, true)
	_apply_vine_masks(vg, true)
	_log("藤蔓通行开启：%s 形状 %d -> 层 %d" % [String(platform.name), shape_index, vine_passage_layer])
	return vg


## 在当前形状上挖出藤蔓口；保留挖洞前的资源和位置，结束时原样还原。
func _carve_vine_shape(vg: VineGate, shape: CollisionShape2D, body_node: Node2D, \
		world_a: float, world_b: float) -> bool:
	var orig: RectangleShape2D = shape.shape as RectangleShape2D
	if orig == null:
		return false
	var local_a: float = body_node.to_local(Vector2(world_a, 0.0)).x
	var local_b: float = body_node.to_local(Vector2(world_b, 0.0)).x
	if local_b < local_a:
		var tmp: float = local_a
		local_a = local_b
		local_b = tmp
	var sx0: float = shape.position.x - orig.size.x * 0.5
	var sx1: float = shape.position.x + orig.size.x * 0.5
	local_a = maxf(local_a, sx0)
	local_b = minf(local_b, sx1)
	if local_b - local_a < 1.0:
		return false

	var pieces: Array[Vector2] = []
	var cursor: float = sx0
	if local_a > cursor + 0.5:
		pieces.append(Vector2(cursor, local_a))
	cursor = maxf(cursor, local_b)
	if sx1 > cursor + 0.5:
		pieces.append(Vector2(cursor, sx1))

	var added: Array[CollisionShape2D] = []
	vg.restore_info = {
		"shape": shape,
		"shape_res": shape.shape,
		"pos": shape.position,
		"disabled": shape.disabled,
		"one_way": shape.one_way_collision,
		"added": added,
	}
	if pieces.is_empty():
		shape.disabled = true
		return true
	for i in pieces.size():
		var p: Vector2 = pieces[i]
		var current: CollisionShape2D
		if i == 0:
			current = shape
		else:
			current = CollisionShape2D.new()
			current.shape = orig.duplicate()
			current.position = shape.position
			current.one_way_collision = shape.one_way_collision
			body_node.add_child(current)
			added.append(current)
		var current_rect: RectangleShape2D = current.shape as RectangleShape2D
		current_rect.size.x = p.y - p.x
		current.position.x = (p.x + p.y) * 0.5
	return true


## 藤蔓口可能与固定梯子的 gate 重叠；这些 gate 也要临时切到藤蔓层，
## 否则玩家1虽然穿过了新口，仍会被原来的固定 gate 挡住。
func _switch_overlapped_fixed_gates(vg: VineGate, open: bool) -> void:
	if not open:
		for entry in vg.overlapped_fixed_gates:
			var gate: StaticBody2D = entry.get("node") as StaticBody2D
			if is_instance_valid(gate):
				gate.collision_layer = int(entry.get("layer", gate.collision_layer))
		vg.overlapped_fixed_gates.clear()
		return

	vg.overlapped_fixed_gates.clear()
	for link in _links:
		for gb in link.gate_bodies:
			if not is_instance_valid(gb):
				continue
			var gate_rect: Rect2 = _node_floor_rect(gb)
			if gate_rect.size.x <= 0.0 or gate_rect.size.y <= 0.0:
				continue
			if not gate_rect.intersects(vg.gate_rect):
				continue
			vg.overlapped_fixed_gates.append({"node": gb, "layer": gb.collision_layer})
			gb.collision_layer = vine_passage_layer


func _end_vine_passage(restore_masks: bool) -> void:
	var vg: VineGate = _vine_gate
	if vg == null:
		return
	_vine_gate = null
	if is_instance_valid(vg.gate):
		vg.gate.collision_layer = vg.base_layer
	_switch_overlapped_fixed_gates(vg, false)
	_restore_vine_shape(vg)
	if restore_masks:
		_apply_vine_masks(vg, false)
	if is_instance_valid(vg.gate):
		vg.gate.queue_free()


func _restore_vine_shape(vg: VineGate) -> void:
	var info: Dictionary = vg.restore_info
	if info.is_empty():
		return
	var added_nodes: Array = info.get("added", []) as Array
	for n in added_nodes:
		if is_instance_valid(n):
			(n as Node).queue_free()
	var shape: CollisionShape2D = info.get("shape") as CollisionShape2D
	if is_instance_valid(shape):
		shape.shape = info.get("shape_res") as Shape2D
		shape.position = info.get("pos")
		shape.disabled = bool(info.get("disabled", false))
		shape.one_way_collision = bool(info.get("one_way", false))


## 开：玩家1去掉 vine 层掩码，其余可能碰撞该平台的物理体加上该层掩码。
## 关：逐项还原到请求前的掩码。
func _apply_vine_masks(vg: VineGate, open: bool) -> void:
	var bit: int = _layer_bit(vine_passage_layer)
	if bit == 0:
		return
	if open:
		vg.saved_masks.clear()
		for body in _collect_vine_mask_targets(vg.player):
			var original: int = body.collision_mask
			vg.saved_masks.append({"node": body, "mask": original})
			if body == vg.player:
				body.collision_mask = original & ~bit
			else:
				body.collision_mask = original | bit
	else:
		for entry in vg.saved_masks:
			var body: CollisionObject2D = entry.get("node") as CollisionObject2D
			if is_instance_valid(body):
				body.collision_mask = int(entry.get("mask", body.collision_mask))
		vg.saved_masks.clear()


func _collect_vine_mask_targets(player: Node2D) -> Array[CollisionObject2D]:
	var out: Array[CollisionObject2D] = []
	var seen: Dictionary = {}
	_add_vine_mask_target(player, player, out, seen)
	for n in get_tree().get_nodes_in_group(String(player_group)):
		_add_vine_mask_target(n, player, out, seen)
	for n in get_tree().get_nodes_in_group("enemies"):
		_add_vine_mask_target(n, player, out, seen)
	var root: Node = get_tree().current_scene
	if root != null:
		for n in root.find_children("*", "CharacterBody2D", true, false):
			_add_vine_mask_target(n, player, out, seen)
		for n in root.find_children("*", "RigidBody2D", true, false):
			_add_vine_mask_target(n, player, out, seen)
	return out


func _add_vine_mask_target(n: Node, player: Node2D, out: Array[CollisionObject2D], \
		seen: Dictionary) -> void:
	if not is_instance_valid(n) or n is Area2D or not (n is CollisionObject2D):
		return
	var body: CollisionObject2D = n as CollisionObject2D
	# 只处理会与地形层交互的物体，避免影响纯传感器。
	if body != player and (body.collision_mask & 2) == 0:
		return
	var id: int = body.get_instance_id()
	if seen.has(id):
		return
	seen[id] = true
	out.append(body)


func _layer_bit(layer: int) -> int:
	if layer <= 0 or layer > 31:
		return 0
	return 1 << (layer - 1)


func _resolve_vine_shape(platform: Node, shape_index: int) -> CollisionShape2D:
	if platform == null:
		return null
	if platform is CollisionShape2D:
		return platform as CollisionShape2D
	if platform is CollisionObject2D:
		var shapes: Array[CollisionShape2D] = []
		for c in platform.get_children():
			if c is CollisionShape2D:
				shapes.append(c as CollisionShape2D)
		if shape_index >= 0 and shape_index < shapes.size():
			return shapes[shape_index]
		if shape_index >= 0 and shape_index < platform.get_child_count():
			var direct: Node = platform.get_child(shape_index)
			if direct is CollisionShape2D:
				return direct as CollisionShape2D
		return null
	if platform is Node2D:
		for c in platform.get_children():
			if c is CollisionObject2D:
				var nested: CollisionShape2D = _resolve_vine_shape(c, shape_index)
				if nested != null:
					return nested
	return null


func _same_vine_platform(a: Node, b: Node) -> bool:
	if a == null or b == null:
		return false
	if a == b:
		return true
	if a is CollisionShape2D and (a as CollisionShape2D).get_parent() == b:
		return true
	if b is CollisionShape2D and (b as CollisionShape2D).get_parent() == a:
		return true
	return false


func _same_vine_shape(shape: CollisionShape2D, shape_index: int) -> bool:
	if not is_instance_valid(shape) or shape_index < 0:
		return false
	var parent: Node = shape.get_parent()
	if parent == null:
		return false
	var idx: int = 0
	for c in parent.get_children():
		if c is CollisionShape2D:
			if c == shape:
				return idx == shape_index
			idx += 1
	# 兼容直接用子节点下标作为 shape_index 的情况
	return parent.get_child_count() > shape_index and parent.get_child(shape_index) == shape


func _vine_player_rect(p: Node2D) -> Rect2:
	var combined: Rect2 = Rect2()
	var found: bool = false
	for s in _collect_player_body_shapes(p):
		if not is_instance_valid(s):
			continue
		var r: Rect2 = _shape_rect(s)
		combined = r if not found else combined.merge(r)
		found = true
	if found:
		return combined.grow(1.0)
	return Rect2(p.global_position - player_body_size * 0.5, player_body_size)


# ----------------------------------------------------------------------------
# 对外接口 / 日志
# ----------------------------------------------------------------------------

func is_player_in_ladder_zone() -> bool:
	if _player == null:
		return false
	var prect: Rect2 = _player_rect()
	for link in _links:
		if _in_zone(link.zone_rects, prect):
			return true
	return false


func get_top_linked_floors() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for link in _links:
		out.append(String(link.name))
	return out


func set_top_floors_disabled(value: bool) -> void:
	for link in _links:
		link.active = value
		_apply_passage_layer(link, value)


func _log(msg: String) -> void:
	if debug:
		print("[JumpFloorLadderBridge] ", msg)
