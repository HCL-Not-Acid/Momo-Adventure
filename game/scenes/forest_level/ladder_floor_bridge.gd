extends Node2D
## 梯子 <-> 地板 穿越桥接（v2）
## 挂载节点：level_forest.tscn 中的 Test_Collision/Floors
##
## 机制：
##  1) 底部相连地板（F09 F10 J01 J04 J08 J14 J16 J20 J23）与顶部相连地板
##     （J02 J03 J07 J09 J10 J15 J19 J21）的 CollisionShape2D 都在场景文件中
##     开启了 One Way Collision：
##       - 从下方可以向上穿过平台（攀爬不再被顶板/底板挡住）
##       - 落到平台上可以稳稳站立
##     => “爬到顶端直接站定”与“下方地板跳得上去”由单向碰撞保证，
##        不再依赖运行期开关的时机。
##
##  2) 本脚本只负责“从上往下进入梯子”：
##     玩家站在顶部相连地板上、位于梯道正上方、且按下“下”方向时，
##     临时关闭该地板碰撞；下落穿过地板带区期间继续保持关闭；
##     完全离开区域并脱出地板带区后立刻恢复。
##
##  3) “爬到顶端直接站上平台”（无需跳跃）：
##     - 玩家在梯道内向上攀爬时，只要身体中心还明显低于平台表面，
##       顶部地板保持关闭，攀爬畅通；
##     - 一旦身体中心越过平台表面，立刻恢复碰撞，单向碰撞会把玩家
##       托到平台表面并正常触发 is_on_floor()（中心在表面之下时
##       单向碰撞自动放行，因此不会把角色卡进碰撞内部）；
##     - 落地瞬间临时把该梯子的检测区域 collision_layer 置 0，
##       玩家 ClimbDetector 失去重叠后自动退出攀爬状态；
##       玩家按下“下”离开平台时立即恢复检测区域，随时可以再进梯子。
##
##  4) 删除部分梯子/地板后无需改脚本：启动时重新扫描 LadderMarkers，
##     只为仍然存在的梯子建立链接；多个梯子共用同一块顶板时自动合并管理，
##     避免碰撞开关相互覆盖。
##
##  5) 运行期把"顶部相连地板"强制设为单向碰撞（可关 force_one_way），
##     保证"爬到顶端直接站上平台"不因地板增删/替换而失效。
##
##  6) 梯子与顶板的对应关系优先取 link_overrides 显式映射（如 F09<->M05、
##     F10<->M04 等 11 组），未命中映射的梯子仍走几何自动匹配。
##
##  7) 攀爬触发条件为中心对齐：玩家碰撞中心与梯道（marker 碰撞形状）
##     中心的水平距离 ≤ center_align_tolerance（且身体与梯道实际接触），
##     检测区域才保持可探测；偏左/偏右超出容差时区域被隐藏，
##     无法切换到攀爬状态。
##
##  8) 梯子只允许玩家和宠物通过（通行层机制）：
##     - 链接地板的 StaticBody2D 在下穿/攀爬期间临时移到通行专用层
##       （passage_layer，默认 64 = layer 7）；
##     - 玩家本体（layer=1、mask=2）与宠物本体（layer=0、mask=3）的
##       碰撞掩码不含该位 → 通行打开时它们可正常穿过梯道；
##     - 敌人（"enemies" 组，特征 layer=0、mask=2）的碰撞掩码在启动时
##       并入该位（运行期新生成的敌人经 node_added 兜底补齐）→
##       对敌人而言梯口永远实心，不会跟着掉进梯道；
##     - 地板形状全程保持启用，单向碰撞属性不受影响；
##     - 玩家兜底查找收紧为只接受玩家层（layer 位 1）本体，
##       防止误锁定敌人/宠物驱动地板开关。
##
##  9) 其余地板、墙体、标记节点一概不改动；本脚本只在运行期生效。

const MAX_BUILD_TRIES := 120

@export var player_group: StringName = &"players"
## 找不到玩家碰撞形状时的兜底身体尺寸
@export var player_body_size := Vector2(24.0, 40.0)
## 地板与梯道的最大判定间距（像素）
@export var max_link_distance := 24.0
## 水平重叠容差
@export var link_margin := 1.0
## 梯道左右两侧的判定外扩（像素）
@export var lane_edge_margin := 4.0
## 中心对齐容差（像素）：玩家碰撞体的水平中心与梯道
## （ladder_marker 碰撞形状）中心的水平距离不超过该值，
## 才允许向下进入/触发攀爬；稍微偏左/偏右超出容差即无效
@export var center_align_tolerance := 6.0
## 判定“站在地板表面”的脚部容差（像素）
@export var foot_tolerance := 6.0
## 判定“身体中心已越过平台表面”的裕量（像素）：
## 中心低于表面该值以上时保持关闭；越过后恢复碰撞，由单向碰撞接住玩家
@export var top_recover_margin := 2.0
## 爬到顶端落地后自动退出梯子攀爬状态（临时隐藏该梯子的检测区域）
@export var auto_exit_climb_at_top := true
## 触发“向下进入梯子”的输入动作（按存在与否自动过滤）
@export var down_actions: Array[StringName] = [&"move_down", &"ui_down", &"down"]
## 额外轮询 方向下键 / S 键（玩家脚本没有自定义动作时也能用）
@export var poll_arrow_and_s_keys := true
## 短按S保护阈值（秒）：站在梯口轻按S（按住时长小于该值）不会触发
## 向下掉落穿透平台；只有持续按住S达到该时长才执行原有穿透逻辑
@export var down_hold_threshold := 0.25
## 玩家攀爬梯子时的 z_index（保证画在梯子贴图前面，离开梯子后恢复原值）
@export var climb_z_index := 10
## 运行期强制把链接到的顶部地板设为单向碰撞（场景地板增删后功能仍可靠）
@export var force_one_way := true
## 梯道通行专用碰撞层（位掩码，需保证工程内无其他物体使用）。
## 下穿/攀爬期间链接地板的 StaticBody2D 临时移到该层：
##   - 玩家（mask=2）与宠物（mask=3）不含该位 → 可正常穿过梯道；
##   - 敌人（"enemies" 组）掩码在启动时并入该位 → 对敌人梯口始终实心，
##     不会跟着掉进梯道 —— 梯子只允许玩家和宠物通过。
@export var passage_layer := 64
## 显式指定 梯子分组名 -> 顶板地板名 的对应关系（优先于几何自动匹配）；
## 当前对应：F09/M05、F10/M04、F12/M06、F13/M08、F14/M10、
##           J03/M02、J06/M01、J07/M03、J15/M07、J41/M09、J43/M11
@export var link_overrides: Dictionary = {
	"M05": "F09",
	"M04": "F10",
	"M06": "F12",
	"M08": "F13",
	"M10": "F14",
	"M02": "J03",
	"M01": "J06",
	"M03": "J07",
	"M07": "J15",
	"M09": "J41",
	"M11": "J43",
}
@export var debug := false

var _links: Array = []            # [{name, rect, lane, shapes, zone_rects, active}]
var _player: Node2D = null
var _player_shapes: Array = []
var _built := false
var _tries := 0
var _player_base_z := 0           # 玩家原始 z_index（进梯子前记录）
var _player_z_boosted := false    # 玩家 z_index 是否处于提升状态
var _node_added_connected := false # node_added 信号是否已连接（敌人掩码兜底）
var _down_hold_time := 0.0        # S/下键当前连续按住的时长（秒）


# ---------------------------------------------------------------- 生命周期

func _ready() -> void:
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	if not _built:
		_build_links()
		return
	var p := _resolve_player()
	if p == null:
		_set_all_areas_detectable(true)
		_update_player_z(false)
		_down_hold_time = 0.0
		return
	var prect := _player_rect()
	var down := _down_pressed()
	# 短按S保护（新增分支，不影响其他逻辑）：
	# 每帧累计 S/下键 的连续按住时长；松开即清零。
	# 按住时长不足 down_hold_threshold 的"轻按"不满足 down_held，
	# 站在梯口轻按一下 S 不会触发向下掉落穿透平台；
	# 持续按住达到阈值后 down_held 恒为 true，原有穿透逻辑照常执行。
	if down:
		_down_hold_time += delta
	else:
		_down_hold_time = 0.0
	var down_held := _down_hold_time >= down_hold_threshold
	var velocity := _player_velocity()
	var in_any_zone := false
	for l in _links:
		var floor_rect: Rect2 = l["rect"]
		var floor_top := floor_rect.position.y
		var feet := prect.position.y + prect.size.y
		var center_y := prect.get_center().y
		# 身体中心已越过平台表面（单向碰撞此时才会从上方接住玩家）
		var above_surface := center_y <= floor_top + top_recover_margin
		var zone := _in_zone(l["zone_rects"], prect)
		if zone:
			in_any_zone = true
		# 攀爬触发条件：玩家碰撞中心与梯道（marker 碰撞形状）中心
		# 水平对齐（距离 ≤ center_align_tolerance）才允许向下进入；
		# 新增：还需持续按住S达到阈值（down_held），轻按不触发掉落
		var over: bool = down and down_held and _standing_over_lane(l, prect)
		# embedded 仅用于“延续已关闭状态”（下落穿过带区时不会中途恢复），
		# 不会主动触发关闭，避免正常跳上平台时被误关
		var embedded: bool = l["active"] and _embedded_in_band(floor_rect, prect)
		var disable: bool = over or \
				((zone or embedded) and (not above_surface or velocity.y > 1.0))
		if disable != l["active"]:
			l["active"] = disable
			_log("顶部地板 %s 碰撞 -> %s" % [l["name"], "关闭" if disable else "恢复"])
		# 下穿/攀爬期间把地板碰撞体移到通行专用层（玩家/宠物可穿过，
		# 敌人对梯口保持实心），不再直接 disabled 形状
		_apply_passage_layer(l, disable)
		# 爬到顶端：碰撞已恢复且脚部到达平台表面 —— 隐藏该梯子检测区域，
		# 让玩家 ClimbDetector 失去重叠，自动退出攀爬并站在平台上
		var landed := auto_exit_climb_at_top and not disable and \
				feet <= floor_top + foot_tolerance and _over_lane_x(l, prect)
		# 攀爬触发条件：只有玩家碰撞中心与梯道中心水平对齐、
		# 且身体与梯道有实际接触时，检测区域才保持可探测；
		# 偏左/偏右超出容差时隐藏检测区域，ClimbDetector 失去重叠，
		# 无法切换到攀爬状态
		var gate := _body_in_lane(l, prect)
		_set_link_areas_detectable(l, not landed and gate)
	# 玩家在梯道内时抬高 z_index，画在梯子贴图前面；离开后恢复
	_update_player_z(in_any_zone)


## 进入梯道时提升玩家 z_index，离开后恢复原值（只在运行期生效）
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


# ---------------------------------------------------------------- 链接构建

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
	# 按顶板聚合：多个梯子共用同一块顶板时合并为一个链接，
	# 避免各自开关碰撞互相覆盖（删除梯子后常见的情况）
	var per_floor := {}

	for group in markers.get_children():
		var zone_rects: Array = []
		var areas: Array = []
		for cell in group.get_children():
			if not (cell is Area2D):
				continue
			var r := _area_rect(cell)
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				continue
			zone_rects.append(r)
			areas.append(cell)
		if zone_rects.is_empty():
			continue

		var lane: Rect2 = zone_rects[0]
		for i in range(1, zone_rects.size()):
			lane = lane.merge(zone_rects[i])

		var top_name: StringName = &""
		# 显式对应优先：命中 link_overrides 时直接使用指定地板，
		# 保证新增的对应关系与既有梯子的行为完全一致
		var override: String = link_overrides.get(String(group.name), "")
		if override != "" and floor_rects.has(StringName(override)):
			top_name = StringName(override)
		else:
			top_name = _find_top_floor(lane, floor_rects)
		if top_name == &"":
			_log("梯子 %s 未找到顶板（覆盖项：%s）" % [group.name, override])
			continue
		var shapes: Array = floor_shapes.get(top_name, [])
		if shapes.is_empty():
			continue

		var entry: Dictionary
		if per_floor.has(top_name):
			entry = per_floor[top_name]
		else:
			entry = {
				"name": top_name,
				"rect": floor_rects[top_name],
				"shapes": shapes,
				"lanes": [],
				"zone_rects": [],
				"areas": [],
				"area_layers": [],
			}
			per_floor[top_name] = entry
		entry["lanes"].append(lane)
		entry["zone_rects"].append_array(zone_rects)
		entry["areas"].append_array(areas)
		for a in areas:
			entry["area_layers"].append((a as Area2D).collision_layer)
		_log("梯子 %s -> 顶部相连地板 %s" % [group.name, top_name])

	for top_name in per_floor:
		var e: Dictionary = per_floor[top_name]
		# 收集地板 StaticBody2D（多形状去重）并记录原始碰撞层，
		# 供通行层开关使用（关闭时移到 passage_layer，恢复时还原）
		var bodies: Array = []
		var orig_layers: Array = []
		for s in e["shapes"]:
			if not is_instance_valid(s):
				continue
			var b := (s as CollisionShape2D).get_parent()
			if b is StaticBody2D and not bodies.has(b):
				bodies.append(b)
				orig_layers.append((b as StaticBody2D).collision_layer)
		e["bodies"] = bodies
		e["orig_layers"] = orig_layers
		e["areas_visible"] = true
		e["active"] = false
		_links.append(e)
		_log("链接地板 %s（%d 个梯道）" % [top_name, (e["lanes"] as Array).size()])

	if force_one_way:
		_ensure_one_way_top_floors()
	# 敌人掩码并入通行层：保证"梯子只允许玩家和宠物通过"
	_grant_enemies_passage_layer()

	_built = true


func _exit_tree() -> void:
	# 节点移除时把地板碰撞层还原，避免场景残留"通行层状态"
	for l in _links:
		_apply_passage_layer(l, false)


## 运行期把链接到的顶部地板设为单向碰撞：
## 防止场景调整（删除/替换地板）后顶板挡住攀爬，或恢复碰撞时把玩家卡在地板里
func _ensure_one_way_top_floors() -> void:
	for l in _links:
		for s in l["shapes"]:
			if is_instance_valid(s) and not s.one_way_collision:
				s.one_way_collision = true
				_log("地板 %s 碰撞形状已设为单向（运行期）" % l["name"])


func _collect_floor_rects() -> Dictionary:
	var out := {}
	for c in get_children():
		var rect := _node_floor_rect(c)
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			out[c.name] = rect
	return out


func _collect_floor_shapes() -> Dictionary:
	var out := {}
	for c in get_children():
		var list := _node_floor_shapes(c)
		if not list.is_empty():
			out[c.name] = list
	return out


## 地板节点的碰撞矩形。
## 兼容两种地板写法：
##   a) 旧版 ColorRect 代理节点（用自身的矩形）；
##   b) 现在的 Node2D 容器 + StaticBody2D/CollisionShape2D（用碰撞形状围出的矩形）。
func _node_floor_rect(c: Node) -> Rect2:
	if c is ColorRect:
		return Rect2(c.global_position, c.size)
	var rect := Rect2()
	var found := false
	for s in _node_floor_shapes(c):
		var r := _shape_rect(s)
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		rect = r if not found else rect.merge(r)
		found = true
	return rect


func _node_floor_shapes(c: Node) -> Array:
	var list: Array = []
	if c is CollisionObject2D:
		for s in c.get_children():
			if s is CollisionShape2D:
				list.append(s)
		return list
	for body in c.get_children():
		if body is CollisionObject2D:
			for s in body.get_children():
				if s is CollisionShape2D:
					list.append(s)
	return list


## 找出梯道正上方那块地板。
## 支持两种几何关系：
##   a) 地板底边贴着梯道顶端（标准关系，如 J02 与 M01）
##   b) 地板带区与梯道最顶端单元格相交（如 F09 与 M05，梯道顶端嵌入平台内）
func _find_top_floor(lane: Rect2, floor_rects: Dictionary) -> StringName:
	var best := &""
	var best_gap := INF
	for floor_name in floor_rects.keys():
		var r: Rect2 = floor_rects[floor_name]
		var horiz := minf(r.position.x + r.size.x, lane.position.x + lane.size.x) \
				- maxf(r.position.x, lane.position.x)
		if horiz <= link_margin:
			continue
		var floor_top := r.position.y
		var floor_bottom := r.position.y + r.size.y
		var gap: float
		if floor_top <= lane.position.y and floor_bottom >= lane.position.y:
			gap = 0.0                                    # 地板带区覆盖梯顶
		elif floor_bottom <= lane.position.y:
			gap = lane.position.y - floor_bottom         # 地板整体在梯顶上方
		else:
			continue                                     # 地板在梯顶下方，不可能是顶板
		if gap > max_link_distance:
			continue
		if gap < best_gap:
			best_gap = gap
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
	# 兜底查找只接受玩家层（layer 位 1）的本体：
	# 敌人本体 layer=0、宠物 layer=0，绝不能被误锁定为玩家，
	# 否则玩家输入会驱动敌人的位置开关地板
	for n in root.find_children("*", "CharacterBody2D", true, false):
		if ((n as CharacterBody2D).collision_layer & 1) != 0:
			return n as Node2D
	for n in root.find_children("*", "RigidBody2D", true, false):
		if ((n as RigidBody2D).collision_layer & 1) != 0:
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
		if c is Area2D:
			# 跳过 Area2D 子树：攻击框、攀爬检测器等检测区域
			# 不属于身体碰撞，混入会偏移梯子的位置判定
			continue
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


# ---------------------------------------------------------------- 判定

## 玩家身体与任一梯子检测区域有实际重叠（严格重叠，贴边不算）
func _in_zone(zone_rects: Array, prect: Rect2) -> bool:
	for r in zone_rects:
		if (r as Rect2).intersection(prect).get_area() > 4.0:
			return true
	return false


## 玩家是否站在该地板表面上、且与梯道中心水平对齐。
## 触发条件：玩家碰撞体的水平中心与梯道（ladder_marker 碰撞形状）
## 中心的水平距离 ≤ center_align_tolerance
func _standing_over_lane(link: Dictionary, prect: Rect2) -> bool:
	var floor_rect: Rect2 = link["rect"]
	var feet := prect.position.y + prect.size.y
	if absf(feet - floor_rect.position.y) > foot_tolerance:
		return false
	return _center_aligned_x(link, prect)


## 玩家碰撞体的水平中心是否与该地板任一梯道
## （marker 碰撞形状）的水平中心对齐（距离 ≤ center_align_tolerance）
func _center_aligned_x(link: Dictionary, prect: Rect2) -> bool:
	var center_x := prect.position.x + prect.size.x * 0.5
	for lane in link["lanes"]:
		var r := lane as Rect2
		if absf(center_x - (r.position.x + r.size.x * 0.5)) <= center_align_tolerance:
			return true
	return false


## 玩家水平中心是否位于该地板任一梯道正上方（仅用于顶端落点判定 landed）
func _over_lane_x(link: Dictionary, prect: Rect2) -> bool:
	var center_x := prect.position.x + prect.size.x * 0.5
	for lane in link["lanes"]:
		var r: Rect2 = (lane as Rect2).grow(lane_edge_margin)
		if center_x >= r.position.x and center_x <= r.position.x + r.size.x:
			return true
	return false


## 攀爬触发判定（检测区可见性门控）：
## 1) 玩家碰撞体与梯道有实际接触（intersection 非空，即垂直方向也叠进去）；
## 2) 玩家碰撞中心与梯道中心水平对齐（≤ center_align_tolerance）。
## 两个条件同时满足时该梯子的检测区域才保持可探测；
## 偏左/偏右超出容差时区域被隐藏，玩家 ClimbDetector 失去重叠，
## 无法切换到攀爬状态
func _body_in_lane(link: Dictionary, prect: Rect2) -> bool:
	for lane in link["lanes"]:
		var inter := (lane as Rect2).intersection(prect)
		if inter.size.y > 1.0 and _center_aligned_x(link, prect):
			return true
	return false


func _player_velocity() -> Vector2:
	if _player is CharacterBody2D:
		return (_player as CharacterBody2D).velocity
	return Vector2.ZERO


## 梯道通行层开关：关闭 = 地板 StaticBody2D 临时移到通行专用层（passage_layer）。
## 玩家（mask=2）与宠物（mask=3）的碰撞掩码不含该位 → 可正常穿过梯道；
## 敌人（"enemies" 组）的掩码在启动/生成时已并入该位 → 对敌人梯口始终实心，
## 不会跟着掉进梯道 —— 梯子只允许玩家和宠物通过。
## 形状本身全程保持启用，单向碰撞属性不受影响。
func _apply_passage_layer(l: Dictionary, disable: bool) -> void:
	var bodies: Array = l["bodies"]
	var orig_layers: Array = l["orig_layers"]
	for i in bodies.size():
		var b: StaticBody2D = bodies[i]
		if not is_instance_valid(b):
			continue
		var want: int = (passage_layer as int) if disable else (orig_layers[i] as int)
		if b.collision_layer != want:
			b.collision_layer = want
			_log("地板 %s 碰撞层 -> %d" % [l["name"], want])


## 把通行专用层并入敌人本体的碰撞掩码（启动时全量 + 运行期新增兜底）。
## 玩家本体（layer 1）与宠物本体（layer 0、mask 3）都不动：
## 地板移到通行层时它们自然可以穿过。
func _grant_enemies_passage_layer() -> void:
	for n in get_tree().get_nodes_in_group("enemies"):
		_grant_passage_layer_if_enemy(n)
	# 运行期动态生成的敌人：监听 node_added，按特征识别并补掩码
	if not _node_added_connected:
		get_tree().node_added.connect(_on_node_added_for_passage)
		_node_added_connected = true


func _on_node_added_for_passage(n: Node) -> void:
	_grant_passage_layer_if_enemy(n)


func _grant_passage_layer_if_enemy(n: Node) -> void:
	if not (n is CharacterBody2D):
		return
	var body := n as CharacterBody2D
	# 敌人识别：优先用 "enemies" 分组；分组尚未就绪时（node_added 早于
	# _ready）按本体特征兜底 —— 敌人 tscn 均为 layer=0、mask=2，
	# 宠物 mask=3、玩家 layer=1，都不会被误判
	var is_enemy := body.is_in_group("enemies") or \
			(body.collision_layer == 0 and body.collision_mask == 2)
	if is_enemy and (body.collision_mask & passage_layer) == 0:
		body.collision_mask |= passage_layer


## 临时隐藏（collision_layer = 0）/恢复该梯子的检测区域，
## 使玩家 ClimbDetector 立刻失去/重新获得重叠 —— 只在运行期生效
func _set_link_areas_detectable(l: Dictionary, detectable: bool) -> void:
	if l["areas_visible"] == detectable:
		return
	l["areas_visible"] = detectable
	var layers: Array = l["area_layers"]
	var areas: Array = l["areas"]
	for i in areas.size():
		var a: Area2D = areas[i]
		if is_instance_valid(a):
			a.collision_layer = layers[i] if detectable else 0
	_log("梯子 %s 检测区域 -> %s" % [l["name"], "恢复" if detectable else "隐藏（已到顶端）"])


func _set_all_areas_detectable(detectable: bool) -> void:
	for l in _links:
		_set_link_areas_detectable(l, detectable)


## 玩家身体是否仍嵌在地板带区内部
func _embedded_in_band(floor_rect: Rect2, prect: Rect2) -> bool:
	return floor_rect.intersection(prect).get_area() > 1.0


## “向下进入梯子”的输入
func _down_pressed() -> bool:
	for a in down_actions:
		if InputMap.has_action(String(a)) and Input.is_action_pressed(String(a)):
			return true
	if poll_arrow_and_s_keys:
		if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
			return true
	return false


# ---------------------------------------------------------------- 对外接口

## 玩家当前是否处于任一已链接梯子的检测范围内
func is_player_in_ladder_zone() -> bool:
	if _player == null:
		return false
	var prect := _player_rect()
	for l in _links:
		if _in_zone(l["zone_rects"], prect):
			return true
	return false


## 当前被桥接管理的顶部相连地板名
func get_top_linked_floors() -> PackedStringArray:
	var out := PackedStringArray()
	for l in _links:
		out.append(String(l["name"]))
	return out


## 手动强制开关顶部地板碰撞（预留给玩家脚本）；走通行层机制
func set_top_floors_disabled(value: bool) -> void:
	for l in _links:
		l["active"] = value
		_apply_passage_layer(l, value)


func _log(msg: String) -> void:
	if debug:
		print("[ladder_floor_bridge] ", msg)
