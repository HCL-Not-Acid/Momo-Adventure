@tool
## 第二关「冰川遗迹」地形轮廓与碰撞一键生成器。
##
## 挂载在根节点 WinterLevel（Node2D）上，不依赖 TileMapLayer。
## 在检查器中点击「一键生成全部碰撞」即可按下方地形数据批量生成
## Floors / Walls / Ices 三组 StaticBody2D + CollisionShape2D 碰撞体。
## 生成不会删除场景内已有的手动节点；重复点击只刷新本脚本生成的节点。
##
## 手动添加接口：add_floor() / add_wall() / add_ice()。
## 冰面节点会加入 "ice" 分组并带有 terrain_type = "ice" 元数据，
## 供玩家控制器实现溜冰手感。
extends Node2D

const GRID := 16                 ## 碰撞体对齐网格（px）
const MAP_WIDTH := 6400          ## 地图总长度上限（px）
const FLOOR_HEIGHT := 16         ## 地面 / 冰面碰撞厚度（px）
const WALL_WIDTH := 16           ## 墙体碰撞厚度（px）
const COLLISION_LAYER := 2       ## 所有 StaticBody2D 的碰撞层
const GENERATED_META := "winter_level_generated"

## ------------------------------------------------------------------
## 地形轮廓数据（只生成碰撞，不产出装饰瓦片）
## ------------------------------------------------------------------

## 地面定义：[x起点, 表面y, 宽度]，碰撞矩形 size.y 恒为 16
const FLOORS: Array = [
	# —— S1 入口区（x 0 - 768）——
	[0, 288, 768],        # 入口平地（出生点）
	[192, 192, 224],      # 入口凹室顶板（其下方为隐蔽死角，可放道具/陷阱）
	# —— S2 遗迹前段（x 832 - 2464）——
	[832, 288, 512],      # 主路（与入口间为 64px 缺口，可跳）
	[1408, 288, 512],     # 主路
	[1632, 192, 256],     # 遗迹高台（下方为凹室死角，右侧被封柱封死）
	# —— S3 冰面溜冰区（x 1984 - 2560，见 ICES）——
	# —— S4 遗迹中段（x 2624 - 4224）——
	[2624, 288, 448],     # 主路
	[3136, 288, 576],     # 主路
	[3600, 224, 160],     # 悬空踏板
	[3776, 288, 448],     # 主路
	[3808, 192, 256],     # 遗迹高台（下方为凹室死角）
	# —— S5 踏板区（x 4288 - 5248）——
	[4288, 288, 576],     # 主路
	[4768, 160, 128],     # 高空踏板（与冰桥衔接）
	[4928, 288, 320],     # 主路（通往湖岸）
	# —— S6 冰湖岸（x 5312 - 6400）——
	[5312, 320, 288],     # 湖岸下坡台阶
	# —— 各缺口上方的悬空踏板 ——
	[704, 224, 96],
	[1344, 208, 128],
	[1904, 176, 128],
	[2464, 208, 160],
	[3056, 176, 128],
	[4208, 192, 128],
]

## 墙体定义：[x起点, 顶部y, 高度]，碰撞矩形 size.x 恒为 16
const WALLS: Array = [
	[-16, 0, 304],        # 左边界墙
	[6384, 0, 464],       # 右边界墙（含湖面一侧）
	[416, 192, 96],       # 入口凹室右封柱（凹室仅从左侧进入）
	[1024, 160, 128],     # 遗迹残墙（需跳跃翻越）
	[1888, 192, 96],      # 遗迹高台右封柱
	[2496, 176, 112],     # 冰面残墙（溜冰时需提前起跳）
	[3520, 160, 128],     # 遗迹残墙
	[4064, 192, 96],      # 遗迹高台右封柱
	[5104, 176, 112],     # 遗迹残墙
]

## 冰面定义：[x起点, 表面y, 宽度]（冰面主路段 + 高空冰桥 + 冰湖湖面）
const ICES: Array = [
	[1984, 288, 576],     # 主路冰面段（溜冰区，两端 64px 缺口）
	[4352, 160, 160],     # 高空冰桥（踏板区捷径）
	[4560, 160, 176],     # 高空冰桥
	[5664, 384, 224],     # 湖岸冰坡
	[5920, 448, 480],     # 冰湖湖面（右端接边界墙，可绕回岸上）
]

## 检查器一键生成按钮
@export_tool_button("一键生成全部碰撞", "CollisionShape2D")
var generate_collision: Callable = generate_all


## 一键生成全部地面、墙体、冰面碰撞（不删除手动节点）
func generate_all() -> void:
	var floors := _ensure_container("Floors")
	var walls := _ensure_container("Walls")
	var ices := _ensure_container("Ices")
	_clear_generated(floors)
	_clear_generated(walls)
	_clear_generated(ices)

	var count := 0
	for data: Array in FLOORS:
		_create_ground(floors, data[0], data[1], data[2], false)
		count += 1
	for data: Array in WALLS:
		_create_wall(walls, data[0], data[1], data[2])
		count += 1
	for data: Array in ICES:
		_create_ground(ices, data[0], data[1], data[2], true)
		count += 1
	print("[WinterLevel] 已生成 %d 个碰撞体（地面 %d / 墙体 %d / 冰面 %d）" % [
		count, FLOORS.size(), WALLS.size(), ICES.size()])


## 手动添加一块地面（表面y 为碰撞体上沿）
func add_floor(x: int, surface_y: int, width: int) -> StaticBody2D:
	return _create_ground(_ensure_container("Floors"), x, surface_y, width, false)


## 手动添加一面墙（top_y 为碰撞体上沿）
func add_wall(x: int, top_y: int, height: int) -> StaticBody2D:
	return _create_wall(_ensure_container("Walls"), x, top_y, height)


## 手动添加一块冰面（自动标记溜冰地形）
func add_ice(x: int, surface_y: int, width: int) -> StaticBody2D:
	return _create_ground(_ensure_container("Ices"), x, surface_y, width, true)


## ------------------------------------------------------------------
## 内部实现
## ------------------------------------------------------------------

## 生成地面 / 冰面碰撞体
func _create_ground(container: Node, x: int, surface_y: int, width: int, is_ice: bool) -> StaticBody2D:
	var sx := _snap(x)
	var sy := _snap(surface_y)
	var sw := _snap(width)
	if sw < GRID:
		push_warning("[WinterLevel] 地面宽度 < %dpx，已强制修正：%s" % [GRID, container.name])
		sw = GRID
	if sx + sw > MAP_WIDTH:
		push_warning("[WinterLevel] 地面超出地图 %dpx 上限：x=%d w=%d" % [MAP_WIDTH, sx, sw])

	var body := StaticBody2D.new()
	body.name = _next_name(container, "F")
	body.collision_layer = COLLISION_LAYER
	body.position = Vector2(sx + sw * 0.5, sy + FLOOR_HEIGHT * 0.5)
	body.set_meta(GENERATED_META, true)

	var shape := CollisionShape2D.new()
	shape.name = body.name
	var rect := RectangleShape2D.new()
	rect.size = Vector2(sw, FLOOR_HEIGHT)
	shape.shape = rect
	body.add_child(shape)

	if is_ice:
		body.add_to_group("ice")
		body.set_meta("terrain_type", "ice")

	_attach(container, body)
	return body


## 生成墙体碰撞体
func _create_wall(container: Node, x: int, top_y: int, height: int) -> StaticBody2D:
	var sx := _snap(x)
	var sy := _snap(top_y)
	var sh := _snap(height)
	if sh < GRID:
		push_warning("[WinterLevel] 墙体高度 < %dpx，已强制修正：%s" % [GRID, container.name])
		sh = GRID
	if sx + WALL_WIDTH > MAP_WIDTH:
		push_warning("[WinterLevel] 墙体超出地图 %dpx 上限：x=%d" % [MAP_WIDTH, sx])

	var body := StaticBody2D.new()
	body.name = _next_name(container, "W")
	body.collision_layer = COLLISION_LAYER
	body.position = Vector2(sx + WALL_WIDTH * 0.5, sy + sh * 0.5)
	body.set_meta(GENERATED_META, true)

	var shape := CollisionShape2D.new()
	shape.name = body.name
	var rect := RectangleShape2D.new()
	rect.size = Vector2(WALL_WIDTH, sh)
	shape.shape = rect
	body.add_child(shape)

	_attach(container, body)
	return body


## 挂载节点并在编辑器中登记 owner，保证随场景保存
func _attach(container: Node, body: StaticBody2D) -> void:
	container.add_child(body)
	if Engine.is_editor_hint() and get_tree().edited_scene_root:
		var root := get_tree().edited_scene_root
		body.owner = root
		for child in body.get_children():
			child.owner = root


## 移除本脚本此前生成的节点（保留手动节点）
func _clear_generated(container: Node) -> void:
	for child in container.get_children():
		if child.has_meta(GENERATED_META):
			container.remove_child(child)
			child.queue_free()


## 确保容器节点存在
func _ensure_container(container_name: String) -> Node2D:
	var node := get_node_or_null(NodePath(container_name)) as Node2D
	if node == null:
		node = Node2D.new()
		node.name = container_name
		add_child(node)
		if Engine.is_editor_hint() and get_tree().edited_scene_root:
			node.owner = get_tree().edited_scene_root
	return node


## 自动编号：F01、F02…… / W01、W02……（避开已有同名节点）
func _next_name(container: Node, prefix: String) -> String:
	var max_index := 0
	for child in container.get_children():
		var cname := String(child.name)
		if cname.begins_with(prefix):
			var suffix := cname.substr(prefix.length())
			if suffix.is_valid_int():
				max_index = maxi(max_index, suffix.to_int())
	return "%s%02d" % [prefix, max_index + 1]


## 16px 网格对齐
func _snap(value: int) -> int:
	return int(round(float(value) / GRID)) * GRID
