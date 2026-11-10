extends Area2D
## Boss 洞窟 → 森林关卡 返回传送门
## 挂载位置：boss_cave.tscn 中 WinDoor 下的 Area2D
##
## 使用前提：
## 1. boss_cave 场景根节点下存在全屏 ColorRect，名称固定为 BlackScreen（用于淡入淡出）；
## 2. level_forest.tscn 场景根节点下有 PlayerSpawnFromCave（Marker2D），作为返回后的玩家落点；
## 3. Boss 死亡时由 Boss 逻辑调用 enable_portal() 启用传送检测（启用前默认不检测）。

## 返回的森林关卡场景路径
const FOREST_SCENE_PATH := "res://scenes/forest_level/level_forest.tscn"

## 单程黑屏淡入/淡出时长（秒）
@export var transition_time: float = 0.6

## Boss 死亡后才会启用传送检测
var _enabled := false
## 转场锁：转场进行期间禁止连续重复触发
var _transitioning := false


func _ready() -> void:
	# 初始化时关闭检测，默认不响应任何碰撞
	monitoring = false
	body_entered.connect(_on_body_entered)


## 供 Boss 死亡逻辑调用的公开函数：启用传送检测
## （set_deferred 确保在物理回调中调用也安全）
func enable_portal() -> void:
	if _enabled:
		return
	_enabled = true
	set_deferred("monitoring", true)


func _on_body_entered(body: Node2D) -> void:
	# 未启用（Boss 未死）或已在转场中：直接忽略
	if not _enabled or _transitioning:
		return
	# 仅响应属于 "player" 分组的玩家
	if not body.is_in_group("player"):
		return
	_transitioning = true
	set_deferred("monitoring", false)
	_start_transition()


func _start_transition() -> void:
	# change_scene_to_file 会释放当前场景（本节点随之销毁），
	# 因此把跨场景的转场流程交给一个挂在树根上的临时执行器节点完成
	var runner := FadeRunner.new()
	runner.fade_time = transition_time
	runner.scene_path = FOREST_SCENE_PATH
	runner.spawn_marker_name = "PlayerSpawnFromCave"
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

		# 1) 洞窟场景：黑屏淡入（把 BlackScreen 显示出来并从透明渐变到不透明）
		var black := _find_black_screen(tree.current_scene)
		if black != null:
			black.visible = true
			black.modulate.a = 0.0
			var tw := create_tween()
			tw.tween_property(black, "modulate:a", 1.0, fade_time)
			await tw.finished

		# 2) 切回森林关卡场景（level_forest.tscn）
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

		# 3) 把玩家移动到森林场景根节点下的 PlayerSpawnFromCave 标记位置
		var player := tree.get_first_node_in_group("player") as Node2D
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
