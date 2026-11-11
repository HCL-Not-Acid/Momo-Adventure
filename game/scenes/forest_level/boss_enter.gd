extends Area2D
## 森林关卡 → Boss 洞窟 场景转场触发器
## 挂载位置：level_forest.tscn 中的 BossEnter（Area2D）
##
## 使用前提：
## 1. 编辑器中把本节点的碰撞层设为 layer5（_ready 中也会强制设置为位掩码 16）；
##    检测掩码会在运行时自动对准玩家所在层，保证能收到玩家进入事件；
##    注意：玩家分组为 "players"（player.gd 第 52 行 add_to_group("players")），
##    本脚本按该分组识别玩家；
## 2. level_forest 场景根节点下存在全屏 ColorRect，名称固定为 BlackScreen（用于淡入）；
## 3. boss_cave 场景根节点下同样有 BlackScreen（用于淡出），
##    且根节点下有 PlayerSpawnFromForest（Marker2D），作为玩家落点；
## 4. 编辑器检查器中把 cave_scene 指定为 boss_cave.tscn。

## 目标洞窟场景（编辑器中填入 boss_cave.tscn）
@export var cave_scene: PackedScene
## 单程黑屏淡入/淡出时长（秒）
@export var transition_time: float = 0.6

## 转场锁：转场进行期间禁止连续重复触发
var _transitioning := false


func _ready() -> void:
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


func _on_body_entered(body: Node2D) -> void:
	# 转场锁：转场中忽略一切后续进入事件
	if _transitioning:
		return
	# 仅响应属于 "players" 分组的玩家（与 player.gd 第 52 行一致）
	if not body.is_in_group("players"):
		# 分组异常时给出明确提示（正常情况下玩家 _ready 已自动加入 "players" 组）
		push_warning("BossEnter：检测到物体进入，但其不在 \"players\" 分组，已忽略")
		return
	_transitioning = true
	# 物理回调中安全关闭检测，防止同帧重复触发
	set_deferred("monitoring", false)
	_start_transition()


func _start_transition() -> void:
	if cave_scene == null:
		push_warning("BossEnter：未在编辑器中指定 cave_scene，转场取消")
		_transitioning = false
		set_deferred("monitoring", true)
		return
	# change_scene_to_file 会释放当前场景（本节点随之销毁），
	# 因此把跨场景的转场流程交给一个挂在树根上的临时执行器节点完成
	var runner := FadeRunner.new()
	runner.fade_time = transition_time
	runner.scene_path = cave_scene.resource_path
	runner.spawn_marker_name = "PlayerSpawnFromForest"
	get_tree().root.add_child.call_deferred(runner)


## 跨场景转场执行器：直接挂到场景树根（root）下，
## change_scene_to_file 只替换 current_scene，挂在 root 的节点可以跨场景存活
class FadeRunner:
	extends Node

	var fade_time := 0.6
	var scene_path := ""
	var spawn_marker_name := ""


	func _ready() -> void:
		_run()


	func _run() -> void:
		var tree := get_tree()

		# 1) 旧场景：黑屏淡入（把 BlackScreen 显示出来并从透明渐变到不透明）
		var black := _find_black_screen(tree.current_scene)
		if black != null:
			black.visible = true
			black.modulate.a = 0.0
			var tw := create_tween()
			tw.tween_property(black, "modulate:a", 1.0, fade_time)
			await tw.finished

		# 2) 加载目标场景（boss_cave.tscn）
		var err := tree.change_scene_to_file(scene_path)
		if err != OK:
			push_warning("FadeRunner：场景切换失败，path=%s" % scene_path)
			queue_free()
			return
		# 等待新场景完成挂载（change_scene 延迟到帧末生效）
		await tree.process_frame
		await tree.process_frame
		var new_scene := tree.current_scene
		if new_scene == null:
			queue_free()
			return

		# 3) 把玩家移动到新场景根节点下的 PlayerSpawnFromForest 标记位置
		var player := tree.get_first_node_in_group("players") as Node2D
		var marker := new_scene.get_node_or_null(NodePath(spawn_marker_name)) as Marker2D
		if player != null and marker != null:
			player.global_position = marker.global_position

		# 4) 新场景：先保持全黑（避免切换瞬间闪一帧），再黑屏淡出
		var black2 := _find_black_screen(new_scene)
		if black2 != null:
			black2.visible = true
			black2.modulate.a = 1.0
			var tw2 := create_tween()
			tw2.tween_property(black2, "modulate:a", 0.0, fade_time)
			await tw2.finished
			# 淡出完成后隐藏，避免 ColorRect 挡住后续交互
			black2.visible = false

		# 转场结束，执行器自我销毁
		queue_free()


	## 在指定场景根节点下按名称查找 BlackScreen（ColorRect）
	func _find_black_screen(scene: Node) -> ColorRect:
		if scene == null:
			return null
		return scene.get_node_or_null("BlackScreen") as ColorRect
