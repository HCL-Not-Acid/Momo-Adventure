extends Node2D
## 第一关稳定刷怪器：启动时扫描全图地形，把"两个斜坡之间的平地平台"作为固定刷怪点。
## 每段平台刷固定数量敌人，全图均匀分布、数量稳定（不再时多时少）；玩家靠近才激活，
## 敌人从该段平台内朝玩家走来。藤蔓投手只在平地/高台、每段最多一个、放平台右侧
## （左侧留作玩家跳上平台的落点），不出现在斜坡。

const SPORE_SCENE := preload("res://scenes/enemies/spore_enemy.tscn")
const SLIME_SCENE := preload("res://scenes/enemies/slime_enemy.tscn")
const BOAR_SCENE := preload("res://scenes/enemies/boar_enemy.tscn")
const VINE_SCENE := preload("res://scenes/enemies/vine_lobber_enemy.tscn")
const MOSS_PET_SCENE := preload("res://scenes/enemies/pet_moss_enemy.tscn")
const FOX_SCENE := preload("res://scenes/enemies/fox_spirit_enemy.tscn")

## 出生点相对地面的上抬量（落地后靠重力自然落稳）。
const FOOT_LIFT := {
	"spore": 34.0, "slime": 18.0, "boar": 24.0, "vine": 24.0,
	"moss_pet": 18.0, "fox": 18.0,
}

const GROUND_MASK := 2           # 只打地形层（layer2），避开玩家(layer1)与左右墙
const ACTIVATION_DIST := 380.0   # 玩家距平台段多远开始激活
const SPAWN_GAP := 0.7           # 同段敌人逐个生成的间隔

## 敌人种类轮换：全程不自动刷苔藓团子，苔藓团子只在开头第一段固定生成 1 只（见 _build_spawn_list）。
## 第一关不出现火狐(fox)：轮换里不含 fox，_scene_for 仍保留 fox 供其它关卡调用。
const ENEMY_CYCLE := ["slime", "slime", "spore", "boar", "slime", "spore", "slime", "boar", "slime", "spore"]

## 主地面/桥面平台段 [x0, x1, 地面顶面y]：玩家可走层，刷普通敌人（能朝玩家走来）。
## 坐标来自关卡 TileMap 碰撞多边形解码，已避开斜坡过渡段。
const GROUND_SEGMENTS := [
	[64, 760, 328], [1184, 1440, 328], [1540, 1660, 268],
	[2260, 2804, 267], [2928, 3066, 264], [3300, 3386, 264],
	[3748, 3836, 264], [3940, 4060, 204], [4828, 5018, 264],
	[5348, 5436, 264], [5540, 5692, 204], [6052, 6202, 328],
	[6498, 6650, 392], [6704, 7188, 363], [7238, 7388, 392],
	[7492, 7548, 328], [7652, 7786, 264], [8380, 8604, 264],
	[8708, 8796, 200],
]

## 高台平台段 [x0, x1, 顶面y]：JumpFloor/Ground 高块，只放藤蔓投手（固定炮台），放平台右侧。
const HIGH_SEGMENTS := [
	[772, 890, 256], [996, 1178, 96], [1732, 1914, 224],
	[1988, 2122, 160], [3076, 3290, 128], [3396, 3562, 32],
	[3588, 3738, 160], [4100, 4218, 128], [4228, 4394, 0],
	[5028, 5146, 144], [5156, 5338, 48], [5748, 5914, 0],
	[5924, 6042, 96], [6212, 6426, 160], [7796, 7930, 96],
	[7972, 8130, 150], [8146, 8370, 54],
]

@export var enable_debug_print := true
@export var enemy_speed_scale := 1.5   # 实例上提高移速，让"从远处走来"不至于太慢

var player: Node2D
var drop_target: Node = null
var _segments: Array[Dictionary] = []
var _serial := 0
var _any_active := false


func _ready() -> void:
	await get_tree().physics_frame
	player = get_tree().get_first_node_in_group("players") as Node2D
	if drop_target == null:
		drop_target = _find_drop_target()
	_scan_platforms()


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("players") as Node2D
		return
	if drop_target == null:
		drop_target = _find_drop_target()
	_update_segments(delta)


## 当前是否有"已激活但未清空"的平台段敌人——闸门据此挡住玩家。
func is_wave_active() -> bool:
	return _any_active


## 已进入相机视野的存活敌人数（只统计主地面段的阻塞型敌人，不含高台藤蔓投手）。
## 测试场景据此在"第一个敌人进入画面"时锁定右边界，清空后放行。
func live_enemies_in_view() -> int:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return 0
	var view_size := get_viewport_rect().size / cam.zoom
	var center := cam.global_position + cam.offset
	var rect := Rect2(center - view_size * 0.5, view_size)
	var n := 0
	for seg in _segments:
		if bool(seg["high"]):
			continue
		for e in (seg["live"] as Array):
			if is_instance_valid(e) and int(e.get("hp")) > 0 \
					and rect.has_point((e as Node2D).global_position):
				n += 1
	return n


## 按预置坐标建立全图平台刷怪点：主地面段刷普通敌人，高台段只放藤蔓投手。
## 用预置坐标而非运行时射线扫描，避免 TileMap 瓦片缝隙导致主地面被误切碎/漏检。
func _scan_platforms() -> void:
	_segments.clear()
	for gi in GROUND_SEGMENTS.size():
		var s = GROUND_SEGMENTS[gi]
		_segments.append({
			"x0": float(s[0]), "x1": float(s[1]), "y": float(s[2]), "high": false,
			"ground_idx": gi,
			"activated": false, "pending": [], "spawn_timer": 0.0, "live": [],
		})
	for s in HIGH_SEGMENTS:
		_segments.append({
			"x0": float(s[0]), "x1": float(s[1]), "y": float(s[2]), "high": true,
			"activated": false, "pending": [], "spawn_timer": 0.0, "live": [],
		})
	if enable_debug_print:
		print("[Spawner] 建立 %d 段平台刷怪点（主地面 %d / 高台 %d）" % [
			_segments.size(), GROUND_SEGMENTS.size(), HIGH_SEGMENTS.size()])


func _update_segments(delta: float) -> void:
	var px := player.global_position.x
	var any_active := false
	for idx in _segments.size():
		var seg: Dictionary = _segments[idx]
		var live: Array = seg["live"]
		# 清理已死亡/已释放的敌人
		for k in range(live.size() - 1, -1, -1):
			var e = live[k]
			if not is_instance_valid(e) or e.is_queued_for_deletion() or int(e.get("hp")) <= 0:
				live.remove_at(k)
		# 玩家靠近平台段时激活一次，生成固定配置的敌人
		if not bool(seg["activated"]) and px >= float(seg["x0"]) - ACTIVATION_DIST \
				and px <= float(seg["x1"]) + 120.0:
			seg["activated"] = true
			seg["pending"] = _build_spawn_list(seg, px)
			if enable_debug_print:
				print("[Spawner] 激活平台段 x=%.0f..%.0f，%d 只敌人" % [
					seg["x0"], seg["x1"], (seg["pending"] as Array).size()])
		# 逐个生成（间隔，不一次性出现）
		var pending: Array = seg["pending"]
		if not pending.is_empty():
			seg["spawn_timer"] = float(seg["spawn_timer"]) - delta
			if float(seg["spawn_timer"]) <= 0.0:
				var item: Dictionary = pending.pop_front()
				_spawn_at(str(item["kind"]), float(item["x"]), float(seg["y"]), live)
				seg["spawn_timer"] = SPAWN_GAP
		# 该段是否仍阻塞（已激活且还有存活或待生成敌人）
		if bool(seg["activated"]) and (not live.is_empty() or not (seg["pending"] as Array).is_empty()):
			any_active = true
	_any_active = any_active


## 为某段平台生成固定配置：
##  - 高台段：只放 1 个藤蔓投手，位于平台右侧（左侧留给玩家跳上来的落点），不在斜坡。
##  - 主地面段：固定 2~3 只普通敌人，从"画面左/右缘外"生成后走进来，不凭空出现。
##    左右两侧都会刷怪，左侧概率更高；第一段苔藓团子固定从右侧先头走来。
func _build_spawn_list(seg: Dictionary, px: float) -> Array:
	var out: Array = []
	var x0 := float(seg["x0"])
	var x1 := float(seg["x1"])
	if bool(seg["high"]):
		out.append({"kind": "vine", "x": x1 - 18.0})
		return out
	# 主地面段：用段的序号决定敌种轮换，保证全图分布均匀、数量稳定
	var ground_idx := int(seg.get("ground_idx", 0))
	var count := 2 + (ground_idx % 2)  # 固定 2 或 3 只，不再时多时少
	var cam := get_viewport().get_camera_2d()
	var half_w := 376.0
	if cam != null:
		half_w = get_viewport_rect().size.x / cam.zoom.x * 0.5
	# 入口侧：第一段苔藓团子固定右侧；其余按段序号确定性分配，左侧占多数（约 2/3）。
	# 用段序号而非随机数，保证全图刷怪次数稳定、不因重开变化。
	var from_left := ground_idx > 0 and (ground_idx % 3) != 0
	var edge := -1.0 if from_left else 1.0   # -1 左缘外，+1 右缘外
	var spawn_base := clampf(px + edge * (half_w + 30.0), x0 + 24.0, x1 - 24.0)
	for k in count:
		var sx := spawn_base + edge * float(k) * 30.0
		if (from_left and sx < x0 + 24.0) or (not from_left and sx > x1 - 24.0):
			sx = clampf(spawn_base - edge * float(k) * 8.0, x0 + 24.0, x1 - 24.0)
		var kind: String = ENEMY_CYCLE[ground_idx % ENEMY_CYCLE.size()]
		if ground_idx >= 2 and k % 2 == 1:  # 中后段穿插第二种敌人，形成混合
			kind = ENEMY_CYCLE[(ground_idx + 1) % ENEMY_CYCLE.size()]
		# 最前面（第一段）的第一只固定为苔藓团子，从右侧先头走来
		if ground_idx == 0 and k == 0:
			kind = "moss_pet"
		out.append({"kind": kind, "x": sx})
	return out


func _spawn_at(kind: String, x: float, hint_y: float, live: Array) -> void:
	var spot := _find_flat_ground(x, hint_y)
	if is_nan(spot.x):
		if enable_debug_print:
			push_warning("[Spawner] 附近无平地，跳过 kind=%s x=%.0f" % [kind, x])
		return
	var node := _scene_for(kind).instantiate() as Node2D
	if node == null:
		return
	_serial += 1
	node.name = "P%d_%s_%02d" % [_serial, kind, _serial]
	node.position = Vector2(spot.x, spot.y - float(FOOT_LIFT.get(kind, 24.0)))
	_boost_speed(node)
	if node.has_signal("drop_requested") and drop_target != null and is_instance_valid(drop_target):
		if not node.is_connected("drop_requested", Callable(drop_target, "spawn")):
			node.connect("drop_requested", Callable(drop_target, "spawn"))
	add_child(node)
	# 藤蔓投手在高台、玩家未必打得到，不计入闸门阻塞，避免卡关。
	if kind != "vine":
		live.append(node)
	if enable_debug_print:
		print("[Spawner] 生成 %s @ (%.0f, %.0f)" % [kind, spot.x, spot.y])


func _boost_speed(node: Node) -> void:
	for prop in ["move_speed", "chase_speed", "patrol_speed"]:
		var v: Variant = node.get(prop)
		if v is float or v is int:
			node.set(prop, float(v) * enemy_speed_scale)


## 找平地落点：中心及左右 12px 高差 <=12 才算平地，斜坡/台阶处跳过。
func _find_flat_ground(x: float, hint_y: float) -> Vector2:
	for off in [0.0, -16.0, 16.0, -32.0, 32.0]:
		var cx := x + float(off)
		var gy := _spawn_ground_y(cx, hint_y)
		if is_nan(gy):
			continue
		var gl := _spawn_ground_y(cx - 12.0, hint_y)
		var gr := _spawn_ground_y(cx + 12.0, hint_y)
		if is_nan(gl) or is_nan(gr):
			continue
		if absf(gr - gl) > 12.0:
			continue
		return Vector2(cx, gy)
	return Vector2(NAN, NAN)


func _spawn_ground_y(x: float, hint_y: float) -> float:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(
		Vector2(x, hint_y - 40.0), Vector2(x, hint_y + 500.0), GROUND_MASK)
	query.collide_with_areas = false
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return float((hit["position"] as Vector2).y)


func _scene_for(kind: String) -> PackedScene:
	match kind:
		"spore": return SPORE_SCENE
		"slime": return SLIME_SCENE
		"boar": return BOAR_SCENE
		"vine": return VINE_SCENE
		"moss_pet": return MOSS_PET_SCENE
		"fox": return FOX_SCENE
	return SPORE_SCENE


func _find_drop_target() -> Node:
	var group := get_tree().get_nodes_in_group("drop_spawner")
	if not group.is_empty():
		return group[0]
	var root := get_tree().current_scene
	if root != null:
		var n := root.find_child("DropSpawner", true, false)
		if n != null and n.has_method("spawn"):
			return n
	return null
