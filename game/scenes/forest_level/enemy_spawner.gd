extends Node2D
## 完全复刻 forest_player_enemy_test.gd 的 _spawn_random_enemies 规则：
##   地面段随机撒怪，四种小怪按 i%4 轮换，射线探地面 + 落地验证 + 去重。
## 挂载：new_forest.tscn 的 Enemy 节点（本脚本不修改任何现有文件）。
## 与测试脚本唯一差异：new_forest 没有 Floors 分组，地面段改为从 Sprite 节点下的
##   TileMapLayer 收集（按行合并连续格子）；其余规则逐行照抄。

const SPORE_SCENE := preload("res://scenes/enemies/spore_enemy.tscn")
const SLIME_SCENE := preload("res://scenes/enemies/slime_enemy.tscn")
const BOAR_SCENE := preload("res://scenes/enemies/boar_enemy.tscn")
const VINE_SCENE := preload("res://scenes/enemies/vine_lobber_enemy.tscn")
const BOSS_SCENE := preload("res://scenes/enemies/boss_moss_guardian.tscn")

## 轮换顺序与测试脚本一致：0 孢子菇 / 1 史莱姆 / 2 野猪 / 3 投手
const ENEMY_SCENES := [SPORE_SCENE, SLIME_SCENE, BOAR_SCENE, VINE_SCENE]

const RANDOM_ENEMIES_PER_SEGMENT := 1
const RANDOM_ENEMY_MAX_COUNT := 24
const RANDOM_ENEMY_MIN_GAP := 220.0

## 参与地面段收集的 Sprite 节点路径（其下有 Ground/Floor/JumpFloor/bridge 等 TileMapLayer）
@export var sprite_path: NodePath = ^"Sprite"
@export var enable_debug_print: bool = true

var _random_enemy_serial := 0


func _ready() -> void:
	# 等一帧，让玩家与关卡碰撞进入物理空间后再撒怪（与测试脚本一致）
	await get_tree().physics_frame
	_spawn_random_enemies()


## 在整张地图的地面段上随机撒怪，四种小怪按 i%4 轮换均匀分布。
func _spawn_random_enemies() -> void:
	var spans := _collect_ground_spans()
	if spans.is_empty():
		push_warning("[EnemySpawner] 未收集到任何地面段，跳过撒怪")
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# 随机打乱地面段顺序，避免每次测试的敌人分布完全相同。
	var order: Array[int] = []
	for i in spans.size():
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap

	var placed: Array[Vector2] = []
	var player := get_tree().get_first_node_in_group("players") as Node2D
	var spawn_x := player.global_position.x if is_instance_valid(player) else 0.0
	# 遍历所有可站立地面段，优先让每段至少有一只；长地面段可再补一只，最多 24 只。
	var type_cursor := 0
	var placed_count := 0
	for si in order:
		if placed_count >= RANDOM_ENEMY_MAX_COUNT:
			break
		var span: Rect2 = spans[si]
		# 出生点所在地面留作安全区，其余地图区域都参与刷怪。
		if span.position.x <= spawn_x and spawn_x <= span.end.x:
			continue
		var segment_count := RANDOM_ENEMIES_PER_SEGMENT
		if span.size.x >= 560.0:
			segment_count += 1
		for _slot in segment_count:
			if placed_count >= RANDOM_ENEMY_MAX_COUNT:
				break
			var spawned := false
			for _attempt in 40:
				var x := rng.randf_range(span.position.x + 40.0, span.end.x - 40.0)
				var ground_y := _probe_ground_y(x, span.position.y)
				if is_nan(ground_y) or _has_enemy_near(placed, x, ground_y):
					continue
				_random_enemy_serial += 1
				var node := _spawn_random_enemy(x, ground_y, type_cursor)
				var landed := false
				for _i in 12:
					await get_tree().physics_frame
					if not is_instance_valid(node):
						break
					if (node as CharacterBody2D).is_on_floor():
						landed = true
						break
				if not landed:
					if is_instance_valid(node):
						node.queue_free()
					continue
				placed.append(Vector2(x, ground_y))
				type_cursor += 1
				placed_count += 1
				spawned = true
				break
			if not spawned:
				break
	if enable_debug_print:
		print("[EnemySpawner] 撒怪完成：%d 只，地面段 %d 个" % [placed_count, spans.size()])


func _has_enemy_near(placed: Array[Vector2], x: float, y: float) -> bool:
	for other in placed:
		if absf(other.x - x) < RANDOM_ENEMY_MIN_GAP and absf(other.y - y) < 80.0:
			return true
	return false


## 地面段收集：从 Sprite 下的 TileMapLayer 读取（new_forest 没有 Floors 分组）。
## 每个 TileMapLayer 按 tile 行合并连续格子成水平段，段顶 y 取格子顶面。
## 无碰撞的装饰层（Prop/grass）直接按节点名跳过。
const SKIP_LAYERS := ["Prop", "grass"]

func _collect_ground_spans() -> Array[Rect2]:
	var spans: Array[Rect2] = []
	var sprite := get_node_or_null(sprite_path)
	if sprite == null:
		push_warning("[EnemySpawner] 找不到 Sprite 节点：%s" % sprite_path)
		return spans
	for layer in sprite.get_children():
		if layer.name in SKIP_LAYERS:
			continue
		var tiles := layer as TileMapLayer
		if tiles == null or tiles.tile_set == null:
			continue
		var tile_w := float(maxi(tiles.tile_set.tile_size.x, 1))
		var tile_h := float(maxi(tiles.tile_set.tile_size.y, 1))
		for cell in tiles.get_used_cells():
			var source_id := tiles.get_cell_source_id(cell)
			if source_id < 0:
				continue
			# 每个 tile 先按单格入段，随后按相邻合并；这里直接用格子顶面
			var left := tiles.to_global(tiles.map_to_local(cell) + Vector2.LEFT * tile_w * 0.5).x
			var right := tiles.to_global(tiles.map_to_local(cell) + Vector2.RIGHT * tile_w * 0.5).x
			var top := tiles.to_global(tiles.map_to_local(cell) + Vector2.UP * tile_h * 0.5).y
			spans.append(Rect2(left, top, right - left, 1.0))
	# 合并同高度、水平相邻的单格段，减少段数
	return _merge_spans(spans)


## 把同高度且水平相接的单格矩形合并成长段
func _merge_spans(cells: Array[Rect2]) -> Array[Rect2]:
	var sorted := cells.duplicate()
	sorted.sort_custom(func(a: Rect2, b: Rect2) -> bool:
		if not is_equal_approx(a.position.y, b.position.y):
			return a.position.y < b.position.y
		return a.position.x < b.position.x)
	var merged: Array[Rect2] = []
	for cell in sorted:
		if not merged.is_empty():
			var last := merged[merged.size() - 1] as Rect2
			if is_equal_approx(last.position.y, cell.position.y) \
					and absf(cell.position.x - last.end.x) <= 2.0:
				last.size.x = cell.end.x - last.position.x
				merged[merged.size() - 1] = last
				continue
		merged.append(cell)
	# 照抄测试脚本：跳过窄条（墙柱/短段），只保留宽度 >=120 的可站立段
	var spans: Array[Rect2] = []
	for rect in merged:
		if rect.size.x < 120.0:
			continue
		spans.append(rect)
	return spans


## 从地面段表面向下打一条射线，返回真实碰撞面高度；没有地形时返回 NAN（照抄测试脚本）。
func _probe_ground_y(x: float, surface_y: float) -> float:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(
		Vector2(x, surface_y - 16.0), Vector2(x, surface_y + 240.0), 3)
	query.collide_with_areas = false
	var player := get_tree().get_first_node_in_group("players") as Node2D
	if is_instance_valid(player):
		query.exclude = [player.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return float(hit["position"].y)


## 按类型撒怪：0 孢子菇 / 1 史莱姆 / 2 野猪 / 3 投手，脚底统一贴合真实地面（照抄测试脚本）。
func _spawn_random_enemy(x: float, ground_y: float, type_index: int) -> Node2D:
	var enemy_node: Node2D
	match type_index % 4:
		0:
			var spore := SPORE_SCENE.instantiate()
			spore.name = "RandomSpore_%02d" % _random_enemy_serial
			spore.position = Vector2(x, ground_y - 34.0)
			enemy_node = spore
		1:
			var slime := SLIME_SCENE.instantiate()
			slime.name = "RandomSlime_%02d" % _random_enemy_serial
			slime.position = Vector2(x, ground_y - 18.0)
			enemy_node = slime
		2:
			var boar := BOAR_SCENE.instantiate()
			boar.name = "RandomBoar_%02d" % _random_enemy_serial
			boar.position = Vector2(x, ground_y - 24.0)
			enemy_node = boar
		_:
			var vine := VINE_SCENE.instantiate()
			vine.name = "RandomVine_%02d" % _random_enemy_serial
			vine.position = Vector2(x, ground_y - 24.0)
			enemy_node = vine
	_connect_drop(enemy_node)
	add_child(enemy_node)
	return enemy_node


func _connect_drop(enemy: Node2D) -> void:
	if not enemy.has_signal("drop_requested"):
		return
	var spawner := find_child("DropSpawner", true, false)
	if spawner == null or not spawner.has_method("spawn"):
		return
	enemy.connect("drop_requested", Callable(spawner, "spawn"))
