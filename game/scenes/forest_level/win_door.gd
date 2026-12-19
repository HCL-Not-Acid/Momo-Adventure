extends Area2D
## Boss 洞窟 通关传送门（WinDoor）
## 挂载位置：boss_cave.tscn 中 WinDoor 下的 Area2D
##
## 使用前提：
## 1. 本节点使用碰撞层 layer5（_ready 中强制设置为位掩码 16）；
##    检测掩码会在运行时自动对准玩家所在层，保证只检测玩家；
##    注意：玩家分组为 "players"（player.gd 第 52 行 add_to_group("players")），
##    本脚本按该分组识别玩家；
## 2. Boss 死亡后只启用 WinDoor 检测；玩家完整进入门内并等待 result_delay 秒后，
##    才显示 Results_Screen.tscn 内容；不切场景、不黑屏、不做通关提示停留；
## 3. 找不到 Boss 的兜底场景直接启用传送门，仍然要玩家进门才显示结算内容。

## 以下参数为兼容旧场景配置保留，当前不再使用（不会黑屏，也不显示通关提示）
@export var transition_time: float = 0.8
@export var win_text: String = "恭喜通关！"
@export var win_text_color: Color = Color.WHITE
@export var win_text_size: int = 48
## 通关后在当前场景叠加显示的结算内容场景（Results_Screen.tscn）
@export_file("*.tscn") var results_scene_path: String = "res://scenes/forest_level/Results_Screen.tscn"
@export var win_display_time: float = 1.5
## 玩家完整进入 WinDoor 后，延迟多久显示结算内容（秒）
@export var result_delay: float = 2.5
## 玩家本体碰撞尺寸（player.tscn 为 18x40），用于判断是否完整进门
@export var player_body_size: Vector2 = Vector2(18.0, 40.0)

## 通关时发出，供其他系统（存档、结算界面等）监听
signal game_won

## Boss 死亡后才会启用传送检测
var _enabled := false
## 转场/通关锁：防止重复触发
var _triggered := false
## 玩家已进入门内、正在等待完整进入/延迟显示
var _pending_result := false
## 用于取消旧的等待协程（玩家中途离开门时递增）
var _pending_token: int = 0


func _ready() -> void:
	# 初始化时关闭检测，默认不响应任何碰撞（Boss 未死前传送门无效）
	monitoring = false
	# 使用碰撞层 layer5（位掩码：1 << 4 = 16）
	collision_layer = 16
	# 检测掩码对准玩家所在层，确保 body_entered 能触发：
	# 1) 优先按 "players" 分组找玩家（player.gd 实际所在分组）；
	# 2) 分组没配置时，兜底查找场景里的 CharacterBody2D（玩家本体）；
	# 3) 都找不到时退回 layer1（玩家常规所在层）
	var p := _find_player_node()
	if p != null:
		collision_mask = p.collision_layer
	else:
		collision_mask = 1
	print("[WinDoor] 就绪：mask=%d monitoring=false" % collision_mask)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	# 找到场景中的 Boss 并监听其击败信号（用 call_deferred 确保Boss节点已就绪）
	_connect_boss_defeated.call_deferred()
	# 玩家由 FadeRunner 延迟投放，可能晚于本节点 _ready，0.3s 后再校准一次掩码
	get_tree().create_timer(0.3).timeout.connect(_recalibrate_mask)
	# 常驻轮询兜底：门启用后每 0.4s 主动扫一次门内玩家，
	# 不依赖 body_entered 事件（事件可能因激活时序漏发）
	var poll := Timer.new()
	poll.name = "InsidePoller"
	poll.wait_time = 0.4
	add_child(poll)
	poll.timeout.connect(_poll_player_inside)
	poll.start()


## 玩家就绪后校准检测掩码（防止 _ready 时玩家未生成导致掩码错配）
func _recalibrate_mask() -> void:
	if _triggered:
		return
	var p := _find_player_node()
	if p != null and collision_mask != p.collision_layer:
		collision_mask = p.collision_layer
		print("[WinDoor] 玩家就绪，检测掩码校准为 %d" % collision_mask)


## 轮询：门启用后周期扫描门内玩家
func _poll_player_inside() -> void:
	if _triggered or not _enabled:
		return
	for b in get_overlapping_bodies():
		if b is Node2D and (b as Node2D).is_in_group("players"):
			print("[WinDoor] 轮询发现玩家在门内，触发通关")
			_on_body_entered(b)
			return


## 自动对接 Boss 击败信号：
## Boss 死亡时只启用传送检测，玩家真正走进 WinDoor 后才显示结算内容。
func _connect_boss_defeated() -> void:
	var boss := _find_boss()
	if boss == null:
		# 场景里没有 Boss：保留传送门兜底，玩家进门后同样显示结算内容
		push_warning("WinDoor：场景中未找到带 boss_defeated 信号的 Boss，传送门兜底启用")
		enable_portal()
		return
	if not boss.is_connected("boss_defeated", enable_portal):
		boss.connect("boss_defeated", enable_portal)
	print("[WinDoor] 已连接 Boss 击败信号：%s" % boss.name)
	# 边缘情况：传送门就绪时 Boss 已经死亡（hp<=0），只启用传送门
	if "hp" in boss and (boss.get("hp") as int) <= 0:
		enable_portal()


## 在当前场景中查找 Boss：返回第一个带 boss_defeated 信号的节点
func _find_boss() -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	if scene.has_signal("boss_defeated"):
		return scene
	for n in scene.find_children("*", "", true, false):
		if n.has_signal("boss_defeated"):
			return n
	return null


## 供 Boss 死亡逻辑调用的公开函数：启用传送检测
## （set_deferred 确保在物理回调中调用也安全）
func enable_portal() -> void:
	if _enabled:
		return
	_enabled = true
	set_deferred("monitoring", true)
	print("[WinDoor] 传送门已启用（Boss 被击败），monitoring=true")
	# 关键补扫：玩家可能"已经站在门内"（打败Boss时人正好在门里）。
	# Area2D 的 body_entered 只对新进入的物体触发，已有的重叠不会补发事件，
	# 所以启用后再等物理帧刷新重叠列表，主动扫描门内玩家并直接触发通关。
	_check_overlapping_player.call_deferred()


## 传送门启用后补扫门内玩家（等待 deferred 的 monitoring 与物理帧生效后执行）
func _check_overlapping_player() -> void:
	if _triggered:
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	if _triggered or not _enabled:
		return
	var bodies := get_overlapping_bodies()
	print("[WinDoor] 启用补扫：门内物体 %d 个" % bodies.size())
	for b in bodies:
		if b is Node2D and (b as Node2D).is_in_group("players"):
			print("[WinDoor] 补扫发现玩家在门内，触发通关")
			_on_body_entered(b)
			return


func _on_body_entered(body: Node2D) -> void:
	print("[WinDoor] 有物体进门：%s（players分组=%s，已启用=%s，已触发=%s）" % [
		body.name, body.is_in_group("players"), _enabled, _triggered])
	# 未启用（Boss 未死）、已触发或已有等待中的玩家：直接忽略
	if not _enabled or _triggered or _pending_result:
		return
	# 只响应属于 "players" 分组的玩家（与 player.gd 第 52 行一致）
	if not body.is_in_group("players"):
		# 分组异常时给出明确提示（正常情况下玩家 _ready 已自动加入 "players" 组）
		push_warning("WinDoor：检测到物体进入，但其不在 \"players\" 分组，已忽略")
		return
	_pending_result = true
	_pending_token += 1
	var token := _pending_token
	_wait_then_show_results(body, token)


func _on_body_exited(body: Node2D) -> void:
	# 玩家中途离开门：取消本轮等待，重新进入时重新从完整进门开始计时
	if _pending_result and not _triggered and body.is_in_group("players"):
		_pending_result = false
		_pending_token += 1


## 等玩家本体完整进入 WinDoor，再延迟 result_delay 秒显示结算内容。
func _wait_then_show_results(body: Node2D, token: int) -> void:
	var door: Rect2 = _door_rect()
	while token == _pending_token and not _triggered and is_instance_valid(body):
		if _is_fully_inside(body, door):
			break
		if not get_overlapping_bodies().has(body):
			_pending_result = false
			_pending_token += 1
			return
		await get_tree().physics_frame

	if token != _pending_token or _triggered or not is_instance_valid(body):
		return

	await get_tree().create_timer(maxf(result_delay, 0.0)).timeout

	if token != _pending_token or _triggered or not is_instance_valid(body):
		return
	if not _is_fully_inside(body, _door_rect()):
		return

	_triggered = true
	_pending_result = false
	set_deferred("monitoring", false)
	_go_to_results()


## 通关流程：在当前场景上方叠加 Results_Screen.tscn 的内容，
## 不切场景、不黑屏、不做通关提示停留。
func _go_to_results() -> void:
	game_won.emit()
	var packed := load(results_scene_path) as PackedScene
	if packed == null:
		push_warning("WinDoor：加载结算内容失败，path=%s" % results_scene_path)
		return

	var canvas := CanvasLayer.new()
	canvas.name = "ResultsOverlay"
	canvas.layer = 100
	# 结算期间世界被暂停，叠加层必须始终处理，否则按钮点不动
	canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	var host: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	host.add_child(canvas)

	var overlay: Node2D = packed.instantiate() as Node2D
	# Results_Screen 按 640x360 设计，偏移到当前视口中心
	var design_size := Vector2(640.0, 360.0)
	overlay.position = (get_viewport_rect().size - design_size) * 0.5
	canvas.add_child(overlay)
	if overlay.has_method("mark_cleared"):
		overlay.call("mark_cleared")


## WinDoor 的碰撞矩形（世界坐标）
func _door_rect() -> Rect2:
	var shape := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape == null or shape.shape == null or not (shape.shape is RectangleShape2D):
		return Rect2()
	var size: Vector2 = (shape.shape as RectangleShape2D).size
	return Rect2(shape.global_position - size * 0.5, size)


## 玩家本体矩形（按 CharacterBody2D 原点 + 导出尺寸计算）
func _player_rect(body: Node2D) -> Rect2:
	return Rect2(body.global_position - player_body_size * 0.5, player_body_size)


## 玩家本体是否完整落在门内
func _is_fully_inside(body: Node2D, door: Rect2) -> bool:
	if door.size.x <= 0.0 or door.size.y <= 0.0:
		return false
	var p: Rect2 = _player_rect(body)
	return p.position.x >= door.position.x \
			and p.position.y >= door.position.y \
			and p.position.x + p.size.x <= door.position.x + door.size.x \
			and p.position.y + p.size.y <= door.position.y + door.size.y


## 在当前场景根节点下按名称查找 BlackScreen（ColorRect）
func _find_black_screen(scene: Node) -> ColorRect:
	if scene == null:
		return null
	return scene.get_node_or_null("BlackScreen") as ColorRect


## 按 "players" 分组查找玩家（player.gd 第 52 行 add_to_group("players")）；
## 分组异常时退回查找场景中的 CharacterBody2D
func _find_player_node() -> CollisionObject2D:
	var p := get_tree().get_first_node_in_group("players") as CollisionObject2D
	if p != null:
		return p
	var scene := get_tree().current_scene
	if scene == null:
		return null
	# 地形先于玩家入树时列表为空，直接兜底返回 null（不要对空数组取 front）
	var bodies := scene.find_children("*", "CharacterBody2D", true, false)
	if bodies.is_empty():
		return null
	return bodies.front() as CollisionObject2D
