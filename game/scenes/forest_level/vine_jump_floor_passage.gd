extends Node
## 合作藤蔓通行（TileMap 版）
##
## JumpFloor.tres 有两个物理层：
##   物理层 0 -> 第 2 层：普通跳台，场景里原本的瓦片，所有人都能踩；
##   物理层 1 -> 第 8 层：备选图块 1，只作为藤蔓临时通行格。
##
## 职责：
##   1) 找到发出藤蔓信号的玩家1，把第 8 层加入玩家和苔藓宠物的 mask；
##   2) 收到 vine_passage_requested 时，按藤蔓落点把附近瓦片临时切成备选图块 1，
##      并临时移除玩家1的第 8 层 mask，形成只针对玩家1的局部洞口；
##   3) 通行结束且玩家已离开洞口后，把瓦片和 mask 一起还原。
##
## 运行时会把普通跳台的物理形状同时登记到第 8 层：
## 藤蔓的“台面确认”射线只查第 8 层，而场景里的普通瓦片原本只在第 2 层；
## 不补这一下，藤蔓只能锁到平台下沿，玩家1不会发出 vine_passage_requested。
## 场景里的 JumpFloor 不用预先改成备选图块，全部保持原样即可。

@export_range(1, 32) var jump_floor_layer: int = 8
@export var player_group: StringName = &"players"
## 局部洞口宽度；JumpFloor 瓦片为 16px，32px 约覆盖 2 格。
@export var gate_width: float = 32.0
## JumpFloor.tres 中给通行格准备的备选图块 ID。
@export var gate_alternative_id: int = 1
## 玩家本体尺寸，仅用于判断何时还原洞口。
@export var player_body_size: Vector2 = Vector2(18.0, 40.0)
## 是否等玩家完全越过跳台后再还原洞口（支持向下穿越）。
@export var hold_until_clear: bool = true
@export var debug_print: bool = true

var _player: CharacterBody2D = null
var _connected_id: int = -1
var _passage_open: bool = false
var _passage_ending: bool = false
var _saved_mask: int = 0
var _diagnosed: bool = false

# -1=向上穿越，1=向下穿越，0=未知
var _passage_direction: int = 0
var _passage_top_y: float = INF
var _passage_bottom_y: float = INF

var _gate_platform: TileMapLayer = null
var _saved_cells: Array[Dictionary] = []

var _jump_floor_tile_set: TileSet = null
var _saved_jump_floor_layer_bits: int = 0
var _jump_floor_tile_set_patched: bool = false


func _ready() -> void:
	set_process(true)
	_prepare_jump_floor_tileset()
	var p := _find_player()
	if p != null:
		_player = p
		_connected_id = p.get_instance_id()
		if not _passage_open:
			_set_layer(_player, jump_floor_layer, true)
		_connect_signals(p)
	_configure_pet_mask()


func _exit_tree() -> void:
	_close_passage()
	_restore_jump_floor_tileset()


func _unhandled_input(event: InputEvent) -> void:
	if debug_print and event.is_action_pressed("ui_accept"):
		_set_layer(_player, jump_floor_layer, true)
		_configure_pet_mask()
		_dump_state()


func _process(_delta: float) -> void:
	var p := _find_player()
	if p == null:
		if _connected_id != -1:
			_close_passage()
			_player = null
			_connected_id = -1
		return
	var id := p.get_instance_id()
	if id != _connected_id or not is_instance_valid(_player):
		_close_passage()
		_player = p
		_connected_id = id
		if not _passage_open:
			_set_layer(_player, jump_floor_layer, true)
		_connect_signals(p)
		_diagnosed = false

	# 宠物后期动态生成，每帧幂等补配，否则藤蔓探测不到第 8 层跳台。
	_configure_pet_mask()

	# 玩家已发结束信号但身体还在洞口里时，继续保留洞口。
	if _passage_open and _passage_ending and _should_close_passage():
		_close_passage()

	if debug_print and not _diagnosed:
		_diagnosed = true
		_dump_state()


func _dump_state() -> void:
	if not debug_print:
		return
	var pet := _find_moss_pet()
	var raw_pet: Object = null
	if _player != null:
		var pm := _player.get_node_or_null("PetManager")
		if pm != null:
			raw_pet = pm.get("active_pet")
	print("[藤蔓通行] 玩家=", _player,
		" 玩家mask=", (_player.collision_mask if _player != null else -1),
		" active_pet=", raw_pet,
		" 宠物mask=", (pet.collision_mask if pet != null else -1),
		" 跳台层=", jump_floor_layer,
		" 洞口格数=", _saved_cells.size(),
		" 通行中=", _passage_open)


## 玩家1和玩家2都在 players 组，优先取带藤蔓信号的那个，并排除玩家2。
func _find_player() -> CharacterBody2D:
	var fallback: CharacterBody2D = null
	for n in get_tree().get_nodes_in_group(player_group):
		if not (n is CharacterBody2D):
			continue
		var body := n as CharacterBody2D
		if body.is_in_group(&"player_two"):
			continue
		if body.has_signal(&"vine_passage_requested"):
			return body
		if fallback == null:
			fallback = body
	return fallback


## 把普通跳台瓦片的物理形状同时挂到第 8 层，使藤蔓的台面确认射线能命中同一 shape。
## 只改运行时 TileSet 资源，不写回任何场景或资源文件。
func _prepare_jump_floor_tileset() -> void:
	var tiles := _find_jump_floor_tile_map()
	if tiles == null or tiles.tile_set == null:
		if debug_print:
			print("[藤蔓通行] 未找到 JumpFloor TileMapLayer，跳过物理层预处理")
		return

	var tile_set := tiles.tile_set
	if tile_set.get_physics_layers_count() < 2:
		if debug_print:
			print("[藤蔓通行] JumpFloor TileSet 物理层不足 2 层，跳过预处理")
		return

	var bit := 1 << clampi(jump_floor_layer - 1, 0, 31)
	var layer0 := tile_set.get_physics_layer_collision_layer(0)
	_jump_floor_tile_set = tile_set
	if (layer0 & bit) != 0:
		return

	if debug_print:
		print("[藤蔓通行] 普通跳台物理层 ", layer0, " -> ", layer0 | bit)
	_saved_jump_floor_layer_bits = layer0
	tile_set.set_physics_layer_collision_layer(0, layer0 | bit)
	if tiles.has_method("update_internals"):
		tiles.call("update_internals")
	_jump_floor_tile_set_patched = true


func _restore_jump_floor_tileset() -> void:
	if not _jump_floor_tile_set_patched or not is_instance_valid(_jump_floor_tile_set):
		return
	_jump_floor_tile_set.set_physics_layer_collision_layer(0, _saved_jump_floor_layer_bits)
	_jump_floor_tile_set_patched = false
	if debug_print:
		print("[藤蔓通行] 已恢复普通跳台物理层 -> ", _saved_jump_floor_layer_bits)


func _find_jump_floor_tile_map() -> TileMapLayer:
	var root := get_tree().current_scene
	if root == null:
		root = get_tree().root
	if root == null:
		return null
	var found := _find_jump_floor_tile_map_recursive(root, true)
	if found != null:
		return found
	return _find_jump_floor_tile_map_recursive(root, false)


func _find_jump_floor_tile_map_recursive(n: Node, by_name: bool) -> TileMapLayer:
	if n is TileMapLayer:
		var tiles := n as TileMapLayer
		var name_match := str(tiles.name).to_lower().find("jumpfloor") >= 0
		if (by_name and name_match) or (not by_name and _tile_set_supports_vine_gate(tiles.tile_set)):
			return tiles
	for c in n.get_children():
		var found := _find_jump_floor_tile_map_recursive(c, by_name)
		if found != null:
			return found
	return null


func _tile_set_supports_vine_gate(tile_set: TileSet) -> bool:
	if tile_set == null or tile_set.get_physics_layers_count() < 2:
		return false
	var bit := 1 << clampi(jump_floor_layer - 1, 0, 31)
	if (tile_set.get_physics_layer_collision_layer(0) & 2) == 0:
		return false
	if (tile_set.get_physics_layer_collision_layer(1) & bit) == 0:
		return false
	for i in range(tile_set.get_source_count()):
		var source := tile_set.get_source(tile_set.get_source_id(i)) as TileSetAtlasSource
		if source == null:
			continue
		for j in range(source.get_tiles_count()):
			if source.has_alternative_tile(source.get_tile_id(j), gate_alternative_id):
				return true
	return false


func _configure_pet_mask() -> void:
	var pet := _find_moss_pet()
	if pet != null:
		pet.set_collision_mask_value(jump_floor_layer, true)


func _find_moss_pet() -> CharacterBody2D:
	if _player != null:
		var pm := _player.get_node_or_null("PetManager")
		if pm != null:
			var active: Object = pm.get("active_pet")
			if active is CharacterBody2D and active.has_method("get_climb_vine"):
				return active as CharacterBody2D
	var root := get_tree().current_scene
	if root != null:
		var found := _find_vine_pet_recursive(root)
		if found != null:
			return found
	var tree_root := get_tree().root
	if tree_root != null:
		return _find_vine_pet_recursive(tree_root)
	return null


func _find_vine_pet_recursive(n: Node) -> CharacterBody2D:
	if n is CharacterBody2D and n.has_method("get_climb_vine"):
		return n as CharacterBody2D
	for c in n.get_children():
		var found := _find_vine_pet_recursive(c)
		if found != null:
			return found
	return null


func _connect_signals(p: CharacterBody2D) -> void:
	if p.has_signal(&"vine_passage_requested") and not p.is_connected(&"vine_passage_requested", Callable(self, "_on_passage_requested")):
		p.connect(&"vine_passage_requested", Callable(self, "_on_passage_requested"))
	if p.has_signal(&"vine_passage_ended") and not p.is_connected(&"vine_passage_ended", Callable(self, "_on_passage_ended")):
		p.connect(&"vine_passage_ended", Callable(self, "_on_passage_ended"))


func _on_passage_requested(player_node: Node2D, platform: Node, _shape_index: int, vine_x: float, top_y: float) -> void:
	if player_node != null and player_node != _player:
		return
	if debug_print:
		var plat_layer := -1
		if platform is CollisionObject2D:
			plat_layer = (platform as CollisionObject2D).collision_layer
		print("[藤蔓通行] 收到请求 platform=", platform, " platform_layer=", plat_layer,
			" vine_x=", vine_x, " top_y=", top_y)
	_open_passage(platform, vine_x, top_y)


func _on_passage_ended(_player_node: Node2D, _platform: Node) -> void:
	if debug_print:
		print("[藤蔓通行] 收到结束")
	_passage_ending = true
	if not hold_until_clear or _should_close_passage():
		_close_passage()


func _open_passage(platform: Node, vine_x: float, top_y: float) -> void:
	if _passage_open or not is_instance_valid(_player):
		return
	_passage_open = true
	_passage_ending = false
	_saved_mask = _player.collision_mask

	_passage_direction = 0
	if _player.velocity.y < -1.0:
		_passage_direction = -1
	elif _player.velocity.y > 1.0:
		_passage_direction = 1
	_passage_top_y = top_y
	var tiles := platform as TileMapLayer
	if tiles != null and tiles.tile_set != null:
		_passage_bottom_y = top_y + float(tiles.tile_set.tile_size.y)
	else:
		_passage_bottom_y = top_y + 16.0

	# 运行时把藤蔓所在的一小段换成备选图块 1（第 8 层），不是整层开关。
	_open_vine_cells(tiles, vine_x, top_y)

	# 优先用藤蔓实际锁到的平台所在层；拿不到则退回配置的跳台层。
	var layer := jump_floor_layer
	if platform is CollisionObject2D:
		var plat_layer: int = (platform as CollisionObject2D).collision_layer
		if plat_layer > 0:
			layer = _single_layer_number(plat_layer)
	_set_layer(_player, layer, false)
	if debug_print:
		print("[藤蔓通行] 关闭玩家层 ", layer, " mask ", _saved_mask,
			" -> ", _player.collision_mask, " 洞口格数=", _saved_cells.size())


func _open_vine_cells(tiles: TileMapLayer, vine_x: float, top_y: float) -> void:
	_restore_vine_cells()
	if tiles == null or tiles.tile_set == null:
		return

	var tile_w := float(maxi(tiles.tile_set.tile_size.x, 1))
	var tile_h := float(maxi(tiles.tile_set.tile_size.y, 1))
	# top_y 是瓦片上表面；探测点要落进该瓦片内部，不能取上表面之上。
	var probe_y := top_y + maxf(1.0, tile_h * 0.25)
	# 以藤蔓命中的格子为中心，左右各扩 side_cells 格，保证洞口不会只剩一格。
	var center_cell := tiles.local_to_map(tiles.to_local(Vector2(vine_x, probe_y)))
	var side_cells := maxi(1, int(round(gate_width / tile_w / 2.0)))
	var min_x := center_cell.x - side_cells
	var max_x := center_cell.x + side_cells
	var row := center_cell.y

	_gate_platform = tiles
	for x in range(min_x, max_x + 1):
		var cell := Vector2i(x, row)
		var source_id := tiles.get_cell_source_id(cell)
		if source_id < 0:
			continue
		var atlas := tiles.get_cell_atlas_coords(cell)
		var alt := tiles.get_cell_alternative_tile(cell)
		if alt == gate_alternative_id:
			continue
		var source := tiles.tile_set.get_source(source_id)
		if source == null or not source.has_alternative_tile(atlas, gate_alternative_id):
			continue
		_saved_cells.append({
			"cell": cell,
			"source": source_id,
			"atlas": atlas,
			"alt": alt,
		})
		tiles.set_cell(cell, source_id, atlas, gate_alternative_id)

	if debug_print:
		print("[藤蔓通行] 临时改成通行格 中心=", center_cell,
			" x=", min_x, "~", max_x, " y=", row,
			" 实际格数=", _saved_cells.size())


func _restore_vine_cells() -> void:
	if is_instance_valid(_gate_platform) and not _saved_cells.is_empty():
		for entry in _saved_cells:
			var cell: Vector2i = entry.get("cell")
			var source_id: int = int(entry.get("source", -1))
			var atlas: Vector2i = entry.get("atlas")
			var alt: int = int(entry.get("alt", 0))
			_gate_platform.set_cell(cell, source_id, atlas, alt)
		if debug_print and _passage_open:
			print("[藤蔓通行] 恢复 ", _saved_cells.size(), " 个普通瓦片")
	_saved_cells.clear()
	_gate_platform = null


func _should_close_passage() -> bool:
	if not hold_until_clear or not is_instance_valid(_player):
		return true
	var feet_y := _player.global_position.y + player_body_size.y * 0.5
	match _passage_direction:
		-1:
			if _player.velocity.y > 1.0 and feet_y > _passage_bottom_y + 2.0:
				return true
			return feet_y <= _passage_top_y + 2.0
		1:
			return feet_y >= _passage_bottom_y + 2.0
		_:
			return true


func _close_passage() -> void:
	if not _passage_open:
		return
	_passage_open = false
	_passage_ending = false
	_restore_vine_cells()
	if is_instance_valid(_player):
		_player.collision_mask = _saved_mask
		if debug_print:
			print("[藤蔓通行] 恢复 mask -> ", _player.collision_mask)
	_passage_direction = 0


## 把一个只有单一位的层掩码（如 128）转成层号（8）。多位的取最低位。
func _single_layer_number(layer_bits: int) -> int:
	var n := 1
	while n <= 32 and (layer_bits & (1 << (n - 1))) == 0:
		n += 1
	return n if n <= 32 else jump_floor_layer


func _set_layer(body: CollisionObject2D, layer_number: int, enabled: bool) -> void:
	body.set_collision_mask_value(layer_number, enabled)
