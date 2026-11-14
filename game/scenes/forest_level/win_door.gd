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
	body_entered.connect(_on_body_entered)


## 供 Boss 死亡逻辑调用的公开函数：启用传送检测
## （set_deferred 确保在物理回调中调用也安全）
func enable_portal() -> void:
	if _enabled:
		return
	_enabled = true
	set_deferred("monitoring", true)


func _on_body_entered(body: Node2D) -> void:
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
