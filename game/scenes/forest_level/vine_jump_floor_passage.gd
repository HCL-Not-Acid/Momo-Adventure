extends Node
## 合作藤蔓通行（TileMap 版）
##
## 跳台瓦片资源 JumpFloor.tres 使用独立物理层（默认第 8 层，值 128），
## 与地面（第 2 层）分开，这样临时关闭跳台层时玩家仍站在地面上不会掉落。
##
## 职责：
##   1) 找到玩家（players 组），把跳台层加入玩家 collision_mask，使其平时能站在跳台上；
##   2) 把跳台层补进苔藓宠物的 collision_mask，让藤蔓射线仍能探测并锁定跳台；
##   3) 监听玩家发出的 vine_passage_requested / vine_passage_ended：
##      - 请求通行时，按藤蔓实际锁到的平台所在物理层临时关闭玩家检测；
##      - 通行结束时恢复原掩码，玩家落到台面上被接住。
##
## 用法：把本脚本挂到关卡根节点（如 NewForest）即可，无需在编辑器里连线。
## 排查：debug_print 打开时，运行时按 F9 可打印一次当前玩家/宠物/掩码状态。

@export_range(1, 32) var jump_floor_layer: int = 8
@export var player_group: StringName = &"players"
@export var debug_print: bool = true

var _player: CharacterBody2D = null
var _connected_id: int = -1
var _passage_open: bool = false
var _saved_mask: int = 0
var _diagnosed: bool = false


func _ready() -> void:
	set_process(true)


func _exit_tree() -> void:
	_close_passage()


func _unhandled_input(event: InputEvent) -> void:
	if debug_print and event.is_action_pressed("ui_accept"):
		# 按 Enter 时强制补一次掩码，再打印，便于核对。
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
		" 宠物=", pet,
		" 宠物mask=", (pet.collision_mask if pet != null else -1),
		" 跳台层=", jump_floor_layer,
		" 通行中=", _passage_open)


func _find_player() -> CharacterBody2D:
	for n in get_tree().get_nodes_in_group(player_group):
		if n is CharacterBody2D:
			return n as CharacterBody2D
	return null


func _configure_pet_mask() -> void:
	var pet := _find_moss_pet()
	if pet != null:
		pet.set_collision_mask_value(jump_floor_layer, true)


func _find_moss_pet() -> CharacterBody2D:
	# 优先走 PetManager.active_pet。
	if _player != null:
		var pm := _player.get_node_or_null("PetManager")
		if pm != null:
			var active: Object = pm.get("active_pet")
			if active is CharacterBody2D and active.has_method("get_climb_vine"):
				return active as CharacterBody2D
	# 兜底：current_scene 递归。
	var root := get_tree().current_scene
	if root != null:
		var found := _find_vine_pet_recursive(root)
		if found != null:
			return found
	# 再兜底：从整棵场景树根找，兼容宠物挂在非 current_scene 分支的情况。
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


func _on_passage_requested(_player_node: Node2D, platform: Node, _shape_index: int, _vine_x: float, _top_y: float) -> void:
	if debug_print:
		var plat_layer := -1
		if platform is CollisionObject2D:
			plat_layer = (platform as CollisionObject2D).collision_layer
		print("[藤蔓通行] 收到请求 platform=", platform, " platform_layer=", plat_layer)
	_open_passage(platform)


func _on_passage_ended(_player_node: Node2D, _platform: Node) -> void:
	if debug_print:
		print("[藤蔓通行] 收到结束")
	_close_passage()


func _open_passage(platform: Node) -> void:
	if _passage_open or not is_instance_valid(_player):
		return
	_passage_open = true
	_saved_mask = _player.collision_mask
	# 优先用藤蔓实际锁到的平台所在层；拿不到则退回配置的跳台层。
	var layer := jump_floor_layer
	if platform is CollisionObject2D:
		var plat_layer: int = (platform as CollisionObject2D).collision_layer
		if plat_layer > 0:
			layer = _single_layer_number(plat_layer)
	_set_layer(_player, layer, false)
	if debug_print:
		print("[藤蔓通行] 关闭玩家层 ", layer, " mask ", _saved_mask, " -> ", _player.collision_mask)


func _close_passage() -> void:
	if not _passage_open:
		return
	_passage_open = false
	if is_instance_valid(_player):
		_player.collision_mask = _saved_mask
		if debug_print:
			print("[藤蔓通行] 恢复 mask -> ", _player.collision_mask)


## 把一个只有单一位的层掩码（如 128）转成层号（8）。多位的取最低位。
func _single_layer_number(layer_bits: int) -> int:
	var n := 1
	while n <= 32 and (layer_bits & (1 << (n - 1))) == 0:
		n += 1
	return n if n <= 32 else jump_floor_layer


func _set_layer(body: CollisionObject2D, layer_number: int, enabled: bool) -> void:
	body.set_collision_mask_value(layer_number, enabled)
