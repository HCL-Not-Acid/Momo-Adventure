@tool
extends Node2D
## ============================================================================
## 冰湖冰川关卡（第二关）灰盒生成脚本 —— SmartShape2D (SS2D)
##
## 用法（三步）：
##   1. 在 Godot 编辑器中打开 ice_lake.tscn，本脚本在场景载入时自动生成
##      GlacierTerrain 节点树（闭合主地面 + 开放冰崖边缘 + 祈福柱 + 碰撞）。
##   2. 生成完成后 Ctrl+S 保存场景（所有生成节点的 owner 已指向场景根，
##      SS2D 材质 / 点集 / 碰撞多边形会随场景持久化）。
##   3. 删除方式：在场景树中删除 "LevelGenerator" 节点，然后删除本脚本文件。
##      已生成的 GlacierTerrain 不受任何影响（它不依赖本脚本）。
##
## 重新生成：先删除场景中的 GlacierTerrain 节点，再重新打开场景即可。
##
## 依赖：SmartShape2D 插件（res://addons/rmsmartshape，已在 project.godot 启用）。
## 灰盒配色由 GradientTexture2D 程序化生成，无外部贴图依赖。
## ============================================================================

const LEVEL_WIDTH: float = 9600.0          # 关卡总长（x 轴）
const BASE_Y: float = 620.0                # 闭合地形底边 y（视觉基座深度）

const ROOT_NAME := "GlacierTerrain"

# ---------------------------------------------------------------------------
# 碰撞参数建议（可按手感微调）
# ---------------------------------------------------------------------------
# 碰撞实现：StaticBody2D + 多个 CollisionShape2D（竖条梯形 ConvexPolygonShape2D）。
#   轮廓直接取 SS2D 点位（保留编辑器手工调整），每条边沿自身外法线抬升
#   collision_offset 后按竖条分块 —— 窄底冰缝不会被整体膨胀时的自交清理填平
#   （那正是 CollisionPolygon2D “Convex decomposing failed” 的根源之一）。
#   SS2D 的 collision_polygon_node_path 保持为空（bake_collision 自动跳过）。
#
# 主地面 GroundShape（闭合）：
#   collision_size   = 32.0
#   collision_offset = 24.0   雪盖边缘带(48px 高)以地表线为中心、上下各延伸 24px；
#                             正值沿法线向外膨胀，碰撞顶面上移 24px = 雪盖带上沿，
#                             玩家踩在可见对象的最上层表面，不再陷入白带。
#                             （负值则向内收缩，会让碰撞低于可见顶部）
# 冰崖边缘 CliffEdge（开放）：
#   collision_size   = 8.0    开放形状碰撞为沿曲线的薄条
#   collision_offset = 0.0    若只作贴图装饰可关闭其碰撞（本脚本默认不生成）
#   （独立浮空冰桥等需要自身碰撞时再启用上述参数；若同样铺雪盖带，
#     offset 建议取雪盖带半厚度 = 贴图高度/2）
# 祈福柱 Pole（开放）：
#   collision_size   = 4.0    纯视觉建议关闭碰撞；后续交互请改用 Area2D
#                             （Collision Layer 勾 5:Trigger，Mask 只勾 Layer 2:Player）
#
# 平台跳跃手感参考：
#   - 冰缝（V1~V3）深 145~150px、宽 140~180px，需助跑跳越，禁止落入后直接跳出
#   - 冰崖台阶落差 100~120px（上台阶需跳跃），大冰崖坠落 228px 只下不上
#   - 冰面摩擦低（参考 winter_level 的 is_ice 地面），相邻落脚点间距 >= 240px
#   - 陡壁（>=55度）一律作为“墙”处理：只允许单向上/下行，不做攀爬判定
# ---------------------------------------------------------------------------

# 冰体灰盒配色（底部 alpha=0：深层冰体渐隐透明，增强垂直纵深）
const COLOR_ICE_TOP := Color(0.82, 0.92, 1.0, 1.0)     # 冰面高光（不透明）
const COLOR_ICE_DEEP := Color(0.52, 0.72, 0.94, 0.0)   # 冰层深处（完全透明）
const COLOR_SNOW := Color(0.96, 0.98, 1.0)             # 冰崖边缘（雪盖）
const COLOR_FLAG := Color(0.86, 0.38, 0.30)            # 祈福柱（暖色经幡）

# 主地面碰撞参数
const COLL_SIZE_GROUND: float = 32.0
const COLL_OFFSET_GROUND: float = 24.0  # = 雪盖带半厚度(48/2)，碰撞顶面对齐可见最上沿

## 布局版本：变更时 +1；场景中 GlacierTerrain 的 metadata/layout_version
## 落后时自动执行对应修复。之后在编辑器里的手工调整不会被覆盖。
## 版本记录：v1 初版 / v2 垂直纵深+底部透明 / v3 冰缝平底（防miter过冲）/
## v4 修复 V1 左底点被意外拖到 (7650,420) 导致的轮廓自交
const GENERATION_VERSION := 4

## V1 左底设计位置（v3 布局，与 CliffEdgeMain 对应点一致）
const V1_LEFT_BOTTOM := Vector2(1660, 435)

## 碰撞方案版本：v3 = 逐边法线偏移 + 竖条梯形 CollisionShape2D
## （v2 = offset_polygon 竖条，v1 = 凸分解 / 旧 CollisionPolygon2D）
const COLLISION_VERSION := 3

## 主地形上表面轮廓（从左到右），最后由脚本补全右侧/底部/左侧形成闭合
## v2：增强垂直纵深 —— 高低落差 100~230px 的陡峭冰崖、窄而深的 V 形冰缝；
## 冰柱凸起保持低矮（70px，与 CliffEdgeMain 手动调整后的风格一致）
const SURFACE_POINTS: Array[Vector2] = [
	Vector2(0, 300),        # 出生平台
	Vector2(400, 300),
	Vector2(640, 260),      # 缓冰坡
	Vector2(900, 256),
	Vector2(1000, 256),
	Vector2(1060, 156),     # 冰崖上台阶1（100px，需跳跃）
	Vector2(1300, 152),     # 高台1
	Vector2(1420, 152),
	Vector2(1480, 300),     # 冰崖下行（148px 落差）
	Vector2(1600, 300),
	Vector2(1660, 435),     # 冰缝V1（深150 / 宽180，平底防miter过冲）
	Vector2(1690, 450),
	Vector2(1720, 435),
	Vector2(1780, 300),
	Vector2(2050, 280),
	Vector2(2300, 280),     # 平台
	Vector2(2450, 320),     # 浅凹陷
	Vector2(2600, 320),
	Vector2(2740, 284),
	Vector2(2950, 284),
	Vector2(3010, 184),     # 冰崖上台阶2（100px）
	Vector2(3160, 180),
	Vector2(3220, 110),     # 冰原高地（陡峭上崖）
	Vector2(3700, 110),     # 高地长台
	Vector2(3760, 230),     # 冰崖下台阶（120px）
	Vector2(3900, 234),
	Vector2(3960, 346),     # 冰崖下台阶（112px）
	Vector2(4250, 350),
	Vector2(4700, 350),     # 谷底平台
	Vector2(4900, 350),
	Vector2(4990, 450),     # 冰缝V2（W形分级平底，深140）
	Vector2(5060, 490),
	Vector2(5100, 490),
	Vector2(5170, 450),
	Vector2(5260, 350),
	Vector2(5560, 300),     # 上坡
	Vector2(5800, 296),
	Vector2(6050, 296),     # 平台
	Vector2(6150, 296),
	Vector2(6210, 226),     # 冰柱凸起（70px 低矮风格）
	Vector2(6270, 296),
	Vector2(6500, 296),
	Vector2(6560, 196),     # 冰崖上台阶3（100px）
	Vector2(6900, 192),
	Vector2(7100, 192),     # 高台2
	Vector2(7280, 192),
	Vector2(7340, 420),     # 大冰崖坠落（228px 近垂直悬崖）
	Vector2(7650, 420),
	Vector2(7950, 420),     # 峡谷谷底
	Vector2(8040, 420),
	Vector2(8090, 555),     # 冰缝V3（深150 / 宽160，最陡约73度）
	Vector2(8120, 570),
	Vector2(8150, 555),
	Vector2(8200, 420),
	Vector2(8450, 420),
	Vector2(8510, 320),     # 冰崖上台阶4（100px）
	Vector2(8650, 316),
	Vector2(8710, 216),     # 冰崖上台阶5（100px）
	Vector2(9000, 212),
	Vector2(9600, 212),     # 终点高台
]

## 祈福柱：[x, 地面y, 顶端y]
const PRAYER_POLES: Array[Vector2] = [
	Vector2(1180, 256),
	Vector2(1180, 116),
	Vector2(4700, 272),
	Vector2(4700, 132),
	Vector2(8900, 272),
	Vector2(8900, 132),
]


func _ready() -> void:
	var terrain := get_node_or_null(NodePath(ROOT_NAME)) as Node2D
	if terrain == null:
		_generate()
		return
	var ground := terrain.get_node_or_null(NodePath("GroundBody/GroundShape")) as SS2D_Shape
	if ground == null:
		_generate()
		return
	var updated := _apply_layout_update(terrain, ground)
	_patch_ground_collision(ground)
	_ensure_convex_collision(ground, updated)


## 确保主地面碰撞为 StaticBody2D + 多个 CollisionShape2D（竖条凸块）方案：
## 迁移旧的 CollisionPolygon2D / 旧凸块，并在 SS2D 点位变化时自动重建
func _ensure_convex_collision(ground: SS2D_Shape, layout_updated: bool) -> void:
	var body := ground.get_parent() as StaticBody2D
	if body == null:
		return
	var need_rebuild := layout_updated \
			or int(body.get_meta("collision_version", 0)) < COLLISION_VERSION
	var legacy := body.get_node_or_null(NodePath("GroundCollision")) as CollisionPolygon2D
	if legacy != null:
		# 迁移：删除 CollisionPolygon2D，断开 SS2D 的烘焙路径（bake_collision 自动跳过）
		body.remove_child(legacy)
		legacy.free()
		ground.collision_polygon_node_path = NodePath("")
		need_rebuild = true
	if not need_rebuild:
		need_rebuild = true
		for child in body.get_children():
			if child is CollisionShape2D:
				need_rebuild = false
				break
	if need_rebuild:
		_rebuild_ground_collision(body, ground)
	body.set_meta("collision_version", COLLISION_VERSION)
	# SS2D 点位变化时自动重建凸块（编辑器改点位 / 运行时布局更新后均生效）
	if not ground.on_dirty_update.is_connected(_on_ground_shape_dirty):
		ground.on_dirty_update.connect(_on_ground_shape_dirty)


func _on_ground_shape_dirty() -> void:
	var ground := get_node_or_null(NodePath(ROOT_NAME + "/GroundBody/GroundShape")) as SS2D_Shape
	if ground != null:
		_rebuild_ground_collision(ground.get_parent() as StaticBody2D, ground)


## 碰撞轮廓构建：直接以 SS2D 点位（用户编辑后的实际轮廓）为基础，
## 每条边沿自身外法线抬升 collision_offset，再按“竖条梯形”拆分为多个
## ConvexPolygonShape2D（每段地形一个碰撞块，天然凸、无缝覆盖）。
## 相比 offset_polygon 整体膨胀：窄底冰缝（如用户编辑后的 V1 底宽 30px）
## 在整体膨胀时会自交并被 Clipper 剔除（凹口被填平 → 隐形地面）；
## 逐边法线偏移则让窄底自然交叉成尖 V，凹口与壁面碰撞始终保留，
## 且顶面与雪盖带（以轮廓为中心 ±offset 渲染）的上沿一致。
## 不改动 GroundShape 的显示 / 材质 / 预览颜色。
func _rebuild_ground_collision(body: StaticBody2D, ground: SS2D_Shape) -> void:
	if body == null or ground == null:
		return
	for child in body.get_children():
		if child is CollisionShape2D or child is CollisionPolygon2D:
			body.remove_child(child)
			child.free()

	var outline := ground.get_point_array().get_tessellated_points().duplicate()
	if outline.size() > 2 and outline[0] == outline[-1]:
		outline.resize(outline.size() - 1)
	if outline.size() < 3:
		return

	# 竖切线 = 轮廓全部顶点 x（去重升序）
	var xs := PackedFloat32Array()
	for p in outline:
		if not xs.has(p.x):
			xs.append(p.x)
	xs.sort()
	if xs.size() < 2:
		return

	var off := ground.collision_offset
	var idx := 1
	for i in range(xs.size() - 1):
		var x0 := xs[i]
		var x1 := xs[i + 1]
		if x1 - x0 < 0.01:
			continue
		var y_top0 := _offset_top_y(outline, x0, off)
		var y_top1 := _offset_top_y(outline, x1, off)
		var y_bot0 := _outline_y_at(outline, x0) + off
		var y_bot1 := _outline_y_at(outline, x1) + off
		if y_top0 == INF or y_top1 == INF or y_bot0 == INF or y_bot1 == INF:
			continue
		var quad := PackedVector2Array([
			Vector2(x0, y_top0), Vector2(x1, y_top1),
			Vector2(x1, y_bot1), Vector2(x0, y_bot0),
		])
		if _poly_area(quad) < 2.0:
			continue  # 跳过退化碎片
		var cs := CollisionShape2D.new()
		cs.name = "GroundSeg%d" % idx
		var conv := ConvexPolygonShape2D.new()
		conv.points = quad
		cs.shape = conv
		body.add_child(cs)
		idx += 1
	if Engine.is_editor_hint():
		_own_tree(body)
		print("[IceLakeGenerator] 主地面碰撞已重建为 %d 个 CollisionShape2D（竖条凸块），请 Ctrl+S 保存。" % (idx - 1))


## 竖线 x=c 处的偏移顶面 y：对每条跨越 c 的轮廓边，取该边沿自身外法线
## 抬升 offset 后与竖线的交点，返回其中的最高（最小 y）面。
## 窄凹口底部两侧壁的偏移面交叉时自然形成尖 V，凹口不会被填平。
func _offset_top_y(outline: PackedVector2Array, c: float, off: float) -> float:
	var best := INF
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if b.x == a.x:
			continue  # 垂直边（侧壁）：顶面由相邻的上表面边决定
		if c < minf(a.x, b.x) - 0.001 or c > maxf(a.x, b.x) + 0.001:
			continue
		# 外法线（轮廓为屏幕顺时针：上表面 L→R / 右壁下 / 底边 R→L / 左壁上）
		var n := Vector2(b.y - a.y, a.x - b.x).normalized() * off
		var t := (c - a.x) / (b.x - a.x)
		best = minf(best, (a + n).lerp(b + n, t).y)
	return best


## 原始轮廓在竖线 x=c 处的最大交点 y（= 地形底边基准）
func _outline_y_at(outline: PackedVector2Array, c: float) -> float:
	var best := -INF
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if c < minf(a.x, b.x) - 0.001 or c > maxf(a.x, b.x) + 0.001:
			continue
		if is_equal_approx(a.x, b.x):
			if is_equal_approx(a.x, c):
				best = maxf(best, maxf(a.y, b.y))
			continue
		var t := (c - a.x) / (b.x - a.x)
		best = maxf(best, a.y + t * (b.y - a.y))
	return best


func _poly_area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in range(pts.size()):
		var q := pts[(i + 1) % pts.size()]
		a += pts[i].cross(q)
	return absf(a) * 0.5


## 版本化布局更新：仅当场景中的布局版本落后时执行对应修复。
## v<3：重写主地面与冰崖边缘点位（v3 垂直纵深布局 + 底部透明材质）
## v<4：定点修复 V1 左底点（其余点位一律不动，保留手工调整）
func _apply_layout_update(terrain: Node2D, ground: SS2D_Shape) -> bool:
	var ver := int(terrain.get_meta("layout_version", 0))
	var updated := false

	if ver < 3:
		# 1) 主地面：重建闭合轮廓（垂直纵深布局）
		var pa := SS2D_Point_Array.new()
		pa.begin_update()
		for p in _ground_points():
			pa.add_point_direct(p)
		pa.end_update()
		pa.close_shape()
		pa.end_update()
		ground.set_point_array(pa)

		# 2) 底部材质透明化：重建填充渐变（顶部不透明 → 底部 alpha 0）
		ground.shape_material = _ground_material()

		# 3) 冰崖边缘：与新上表面轮廓完全同步
		var cliff := terrain.get_node_or_null(NodePath("CliffEdges/CliffEdgeMain")) as SS2D_Shape
		if cliff != null:
			var cpa := SS2D_Point_Array.new()
			cpa.begin_update()
			for p in _surface_points():
				cpa.add_point_direct(p)
			cpa.end_update()
			cliff.set_point_array(cpa)
		updated = true

	if ver < 4:
		# 定点修复：V1 左底点被意外拖到 (7650,420)（与谷底点重合，
		# 导致轮廓自交 → 渲染横穿线 + 碰撞异常）。移回设计位置 (1660,435)。
		var pa := ground.get_point_array()
		var keys := pa.get_all_point_keys()
		var fixed := false
		for i in range(mini(keys.size(), 20)):
			var key := keys[i]
			if pa.get_point_position(key).distance_to(Vector2(7650, 420)) < 1.0:
				pa.set_point_position(key, V1_LEFT_BOTTOM)
				fixed = true
				break
		if fixed:
			print("[IceLakeGenerator] 已修复 V1 左底点 → %s（原被意外拖到谷底导致轮廓自交）。" % V1_LEFT_BOTTOM)
			updated = true

	if updated:
		terrain.set_meta("layout_version", GENERATION_VERSION)
		print("[IceLakeGenerator] 布局已更新到 v%d，请保存场景。" % GENERATION_VERSION)
	return updated


## 碰撞参数自愈：规范化 size/offset（凸块重建时读取这两个值）
func _patch_ground_collision(ground: SS2D_Shape) -> void:
	if not is_equal_approx(ground.collision_offset, COLL_OFFSET_GROUND) \
			or not is_equal_approx(ground.collision_size, COLL_SIZE_GROUND):
		ground.collision_size = COLL_SIZE_GROUND
		ground.collision_offset = COLL_OFFSET_GROUND
		print("[IceLakeGenerator] 主地面碰撞参数已规范化：size=%.0f offset=%.0f（碰撞顶面 = 雪盖上沿）。"
			% [COLL_SIZE_GROUND, COLL_OFFSET_GROUND])


func _generate() -> void:
	var root := Node2D.new()
	root.name = ROOT_NAME
	root.set_meta("layout_version", GENERATION_VERSION)
	add_child(root)

	# 1) 冰川主地面：Closed 闭合形状（含冰面平台、起伏冰坡、裂缝与凹陷、冰柱凸起）
	var ground := _build_closed_shape(
		root, "GroundBody", "GroundShape",
		_ground_points(),
		_ground_material(),
		true,   # 渲染填充
		false,  # 主地面不渲染边缘贴图（冰崖边缘由开放形状负责）
		COLL_SIZE_GROUND, COLL_OFFSET_GROUND
	)

	# 2) 冰崖边缘：Open 开放形状，沿上表面轮廓铺雪盖边缘贴图（无碰撞）
	var edges := Node2D.new()
	edges.name = "CliffEdges"
	root.add_child(edges)
	_build_open_shape(
		edges, "CliffEdgeMain", _edge_shape_material(COLOR_SNOW, 48),
		_surface_points(), 8.0, 0.0, false
	)

	# 3) 祈福元素：三根祈福柱（开放竖直形状，纯视觉）
	var poles := Node2D.new()
	poles.name = "PrayerPoles"
	root.add_child(poles)
	var flag_mat := _edge_shape_material(COLOR_FLAG, 24)
	var pole_idx := 1
	for i in range(0, PRAYER_POLES.size(), 2):
		var p := PRAYER_POLES[i]
		var q := PRAYER_POLES[i + 1]
		_build_open_shape(
			poles, "Pole%d" % pole_idx, flag_mat,
			PackedVector2Array([p, q]), 4.0, 0.0, false
		)
		pole_idx += 1

	_own_tree(root)
	print("[IceLakeGenerator] 生成完成：主地面闭合形状 + 冰崖边缘 + 3 根祈福柱。")
	print("[IceLakeGenerator] 请 Ctrl+S 保存场景，然后删除 LevelGenerator 节点与本脚本。")


## 主地面闭合轮廓：上表面 → 右侧壁 → 底边 → 左侧壁
func _ground_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in SURFACE_POINTS:
		pts.append(p)
	pts.append(Vector2(LEVEL_WIDTH, BASE_Y))
	pts.append(Vector2(0, BASE_Y))
	return pts


## 冰崖边缘轮廓（仅上表面，从左到右的开放折线）
func _surface_points() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in SURFACE_POINTS:
		pts.append(p)
	return pts


## ---------------------------------------------------------------------------
## 构建函数
## ---------------------------------------------------------------------------

## Closed 闭合形状：StaticBody2D + SS2D_Shape
## （碰撞 = 多个 CollisionShape2D 凸块，见 _rebuild_ground_collision）
func _build_closed_shape(
	parent: Node, body_name: String, shape_name: String,
	pts: PackedVector2Array, mat: SS2D_Material_Shape,
	render_fill: bool, render_edges: bool,
	coll_size: float, coll_offset: float
) -> Node:
	var body := StaticBody2D.new()
	body.name = body_name
	body.collision_layer = 2   # Layer 2: Player 可碰撞的地形层（与 winter_level 一致）
	body.collision_mask = 0
	parent.add_child(body)

	var shape := SS2D_Shape.new()
	shape.name = shape_name
	body.add_child(shape)
	shape.shape_material = mat
	shape.render_edges = render_edges
	shape.collision_size = coll_size
	shape.collision_offset = coll_offset

	var pa := shape.get_point_array()
	pa.begin_update()
	for p in pts:
		pa.add_point_direct(p)
	pa.end_update()
	pa.close_shape()  # 闭合：末点复制首点并加 CONSTRAINT.ALL 约束
	pa.end_update()

	# 碰撞：凸分解为多个 CollisionShape2D（不再使用 CollisionPolygon2D）
	_rebuild_ground_collision(body, shape)
	return body


## Open 开放形状：SS2D_Shape_Open（可选拼薄条碰撞）
func _build_open_shape(
	parent: Node, shape_name: String, mat: SS2D_Material_Shape,
	pts: PackedVector2Array,
	coll_size: float, coll_offset: float, with_collision: bool
) -> SS2D_Shape:
	var shape := SS2D_Shape_Open.new()
	shape.name = shape_name
	parent.add_child(shape)
	shape.shape_material = mat
	shape.render_edges = true
	shape.collision_size = coll_size
	shape.collision_offset = coll_offset

	var pa := shape.get_point_array()
	pa.begin_update()
	for p in pts:
		pa.add_point_direct(p)
	pa.end_update()

	if with_collision:
		var poly := CollisionPolygon2D.new()
		poly.name = shape_name + "Collision"
		parent.add_child(poly)
		shape.collision_update_mode = SS2D_Shape.CollisionUpdateMode.Editor
		shape.collision_polygon_node_path = shape.get_path_to(poly)
	return shape


## 冰川填充材质（垂直渐变灰盒）
func _ground_material() -> SS2D_Material_Shape:
	var m := SS2D_Material_Shape.new()
	m.fill_textures = [_solid_tex(COLOR_ICE_TOP, COLOR_ICE_DEEP, 64, 128)]
	m.fill_texture_scale = 1.0
	return m


## 边缘材质：单一 SS2D_Material_Edge，全法线范围（0~360）
func _edge_shape_material(color: Color, thickness: float) -> SS2D_Material_Shape:
	var em := SS2D_Material_Edge.new()
	em.textures = [_solid_tex(color.lightened(0.12), color, 64, int(thickness))]
	em.fit_mode = SS2D_Material_Edge.FITMODE.CROP
	var meta := SS2D_Material_Edge_Metadata.new()
	meta.edge_material = em
	meta.normal_range = SS2D_NormalRange.new(0.0, 360.0)
	var m := SS2D_Material_Shape.new()
	m.add_edge_material(meta)
	return m


## 程序化纯色/渐变贴图（灰盒用，无外部资源）
func _solid_tex(top: Color, bottom: Color, w: int, h: int) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 1.0])
	g.colors = PackedColorArray([top, bottom])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = w
	t.height = h
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	return t


## 把整棵生成树挂到场景根 owner 上，保证保存场景时持久化
func _own_tree(node: Node) -> void:
	var scene_root := owner
	if scene_root == null:
		return
	if node != self:
		node.owner = scene_root
	for c in node.get_children():
		_own_tree(c)
