extends Area2D
## Boss 洞窟 通关传送门（WinDoor）
## 挂载位置：boss_cave.tscn 中 WinDoor 下的 Area2D
##
## 使用前提：
## 1. 本节点使用碰撞层 layer5（_ready 中强制设置为位掩码 16）；
##    检测掩码会在运行时自动对准玩家所在层，保证只检测玩家；
##    注意：玩家分组为 "players"（player.gd 第 52 行 add_to_group("players")），
##    本脚本按该分组识别玩家；
## 2. boss_cave 场景根节点下存在全屏 ColorRect，名称固定为 BlackScreen（用于黑屏过渡与通关展示）；
## 3. Boss 死亡时由 Boss 逻辑调用 enable_portal() 启用传送检测（启用前默认不检测）。

## 黑屏淡入时长（秒）
@export var transition_time: float = 0.8
## 通关提示文本
@export var win_text: String = "恭喜通关！"
## 提示文字颜色
@export var win_text_color: Color = Color.WHITE
## 提示文字大小
@export var win_text_size: int = 48
## 通关后跳转的结算界面场景（Results_Screen.tscn）
@export_file("*.tscn") var results_scene_path: String = "res://scenes/forest_level/Results_Screen.tscn"
## 通关提示停留时长（秒），停留结束后跳转结算界面
@export var win_display_time: float = 1.5

## 通关时发出，供其他系统（存档、结算界面等）监听
signal game_won

## Boss 死亡后才会启用传送检测
var _enabled := false
## 转场/通关锁：防止重复触发
var _triggered := false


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
## Boss 死亡时会发 boss_defeated（boss_moss_guardian.gd），此处接到 enable_portal()
## 启用传送检测，无需 Boss/关卡侧再手动调用。
func _connect_boss_defeated() -> void:
	var boss := _find_boss()
	if boss == null:
		# 场景里没有 Boss：直接启用传送门，避免关卡永远无法通关
		push_warning("WinDoor：场景中未找到带 boss_defeated 信号的 Boss，传送门直接启用")
		enable_portal()
		return
	if not boss.is_connected("boss_defeated", enable_portal):
		boss.connect("boss_defeated", enable_portal)
	print("[WinDoor] 已连接 Boss 击败信号：%s" % boss.name)
	# 边缘情况：传送门就绪时 Boss 已经死亡（hp<=0），直接启用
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
	# 未启用（Boss 未死）或已触发（通关锁）：直接忽略
	if not _enabled or _triggered:
		return
	# 只响应属于 "players" 分组的玩家（与 player.gd 第 52 行一致）
	if not body.is_in_group("players"):
		# 分组异常时给出明确提示（正常情况下玩家 _ready 已自动加入 "players" 组）
		push_warning("WinDoor：检测到物体进入，但其不在 \"players\" 分组，已忽略")
		return
	# 上锁，防止重复触发
	_triggered = true
	# 物理回调中安全关闭检测
	set_deferred("monitoring", false)
	_start_win_sequence()


## 通关流程：黑屏淡入 -> 黑屏上弹出通关提示 -> 发出 game_won 信号
## -> 停留 win_display_time 秒 -> 跳转结算界面 Results_Screen.tscn
func _start_win_sequence() -> void:
	var tree := get_tree()
	var black := _find_black_screen(tree.current_scene)

	# 1) 用本场景的 BlackScreen 做黑屏淡入。
	# move_to_front 把黑幕提到最上层：场景里 BlackScreen 常排在靠前的节点，
	# 默认会被地形/玩家盖住，淡入“看不见”
	if black != null:
		black.move_to_front()
		black.visible = true
		black.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(black, "modulate:a", 1.0, transition_time)
		await tw.finished

	# 2) 黑屏之上弹出通关提示（动态创建居中 Label，无需手摆 UI 节点）
	if black != null:
		var label := Label.new()
		label.name = "WinText"
		label.text = win_text
		# 铺满黑屏并居中显示
		label.set_anchors_preset(Control.PRESET_FULL_RECT)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", win_text_size)
		label.add_theme_color_override("font_color", win_text_color)
		# 不拦截鼠标，避免挡住后续交互
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		black.add_child(label)

	# 3) 通知其他系统游戏已通关
	game_won.emit()

	# 4) 停留片刻让玩家看清通关提示，然后跳转结算界面 Results_Screen.tscn
	# （此处已在 await 之后，不在物理回调内，可以直接切场景）
	await tree.create_timer(win_display_time).timeout
	var err := tree.change_scene_to_file(results_scene_path)
	if err != OK:
		push_warning("WinDoor：跳转结算界面失败，path=%s" % results_scene_path)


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
	return scene.find_children("*", "CharacterBody2D", true, false).front() as CollisionObject2D
