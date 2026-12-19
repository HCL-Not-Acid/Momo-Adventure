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
## 5. 触发条件：玩家与检测区域接触（body_entered）且玩家碰撞体水平中心
##    对准区域形状中心（±center_align_tolerance，默认 ±16px）时才开始
##    转场；每物理帧轮询判定。

## 目标洞窟场景（编辑器中填入 boss_cave.tscn）
@export var cave_scene: PackedScene
## 单程黑屏淡入/淡出时长（秒）
@export var transition_time: float = 0.8
## 中心对齐容差（像素）：玩家碰撞体水平中心与检测区域形状中心的
## 水平距离不超过该值才算"对准"，对准且接触区域才触发转场
@export var center_align_tolerance := 16.0

## 转场锁：转场进行期间禁止连续重复触发
var _transitioning := false
## 候选玩家：已接触检测区域但尚未对准中心；
## 每物理帧检查其碰撞体水平中心是否对准区域中心（±容差），对准才转场
var _candidate: Node2D = null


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
	body_exited.connect(_on_body_exited)


func _physics_process(_delta: float) -> void:
	if _transitioning or _candidate == null:
		return
	# 候选玩家失效（离开场景/不再属于玩家组）：清空等待下一次进入
	if not is_instance_valid(_candidate) or not _candidate.is_in_group("players"):
		_candidate = null
		return
	# 玩家水平中心对准检测区域中心：开始转场
	if _player_aligned(_candidate):
		_transitioning = true
		_candidate = null
		# 物理回调中安全关闭检测，防止同帧重复触发
		set_deferred("monitoring", false)
		_start_transition()


## 按 "players" 分组查找玩家（player.gd 第 52 行 add_to_group("players")）；
## 分组异常时退回查找场景中的 CharacterBody2D
func _find_player_node() -> CollisionObject2D:
	var p := get_tree().get_first_node_in_group("players") as CollisionObject2D
	if p != null:
		return p
	var scene := get_tree().current_scene
	if scene == null:
		return null
	# 地形可能先于玩家进入场景树，这里必须判空，否则会报 Can't take value from empty array
	var bodies := scene.find_children("*", "CharacterBody2D", true, false)
	if bodies.is_empty():
		return null
	return bodies.front() as CollisionObject2D


func _on_body_entered(body: Node2D) -> void:
	# 转场锁：转场中忽略一切后续进入事件
	if _transitioning:
		return
	# 仅响应属于 "players" 分组的玩家（与 player.gd 第 52 行一致）
	if not body.is_in_group("players"):
		# 分组异常时给出明确提示（正常情况下玩家 _ready 已自动加入 "players" 组）
		push_warning("BossEnter：检测到物体进入，但其不在 \"players\" 分组，已忽略")
		return
	# 不立即转场：先记为候选玩家，等其碰撞体完全进入检测区域
	# （_physics_process 每帧判定）才开始转场
	_candidate = body


func _on_body_exited(body: Node2D) -> void:
	# 候选玩家中途退出区域：取消候选，等下次完全进入再触发
	if body == _candidate:
		_candidate = null


## 玩家碰撞体水平中心是否与检测区域某个形状的中心对准
## （水平距离 ≤ center_align_tolerance）
func _player_aligned(player: Node2D) -> bool:
	var prect := _body_rect(player)
	if prect.size == Vector2.ZERO:
		return false
	var center_x := prect.get_center().x
	for s in get_children():
		if s is CollisionShape2D and (s as CollisionShape2D).shape != null:
			if absf(center_x - _shape_global_rect(s as CollisionShape2D).get_center().x) \
					<= center_align_tolerance:
				return true
	return false


## 玩家身体碰撞矩形：合并本体所有 CollisionShape2D 的全局矩形
## （跳过 AttackArea、ClimbDetector 等 Area2D 子树，避免检测区域混入）
func _body_rect(player: Node2D) -> Rect2:
	var shapes: Array = []
	_collect_body_shapes(player, shapes, 0)
	var combined := Rect2()
	var found := false
	for s in shapes:
		var r := _shape_global_rect(s as CollisionShape2D)
		combined = r if not found else combined.merge(r)
		found = true
	if found:
		return combined
	# 兜底：按典型玩家尺寸估计
	return Rect2(player.global_position - Vector2(12.0, 20.0), Vector2(24.0, 40.0))


func _collect_body_shapes(n: Node, out: Array, depth: int) -> void:
	if depth > 4:
		return
	for c in n.get_children():
		if c is Area2D:
			continue
		if c is CollisionShape2D:
			out.append(c)
		else:
			_collect_body_shapes(c, out, depth + 1)


## 碰撞形状的全局包围矩形（按形状类型与全局缩放计算）
func _shape_global_rect(s: CollisionShape2D) -> Rect2:
	var sz := Vector2.ZERO
	var shape := s.shape
	if shape is RectangleShape2D:
		sz = (shape as RectangleShape2D).size
	elif shape is CapsuleShape2D:
		var cs := shape as CapsuleShape2D
		sz = Vector2(cs.radius * 2.0, cs.height)
	elif shape is CircleShape2D:
		sz = Vector2.ONE * (shape as CircleShape2D).radius * 2.0
	if sz == Vector2.ZERO:
		return Rect2(s.global_position, Vector2(32.0, 32.0))
	sz *= s.global_scale
	return Rect2(s.global_position - sz * 0.5, sz)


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
	# 记录当前玩家的场景路径：change_scene_to_file 会连同玩家一起销毁旧场景，
	# 若目标场景里没有玩家实例（boss_cave 目前没有），执行器按此路径重新实例化
	var player := get_tree().get_first_node_in_group("players") as Node
	if player != null:
		runner.player_scene_path = player.scene_file_path
	get_tree().root.add_child.call_deferred(runner)


## 跨场景转场执行器：直接挂到场景树根（root）下，
## change_scene_to_file 只替换 current_scene，挂在 root 的节点可以跨场景存活
class FadeRunner:
	extends Node

	var fade_time := 0.8
	var scene_path := ""
	var spawn_marker_name := ""
	## 切场景前记录的玩家场景文件路径（用于在无玩家实例的目标场景中重建玩家）
	var player_scene_path := ""


	func _ready() -> void:
		_run()


	func _run() -> void:
		var tree := get_tree()

		# 1) 旧场景：黑屏淡入（把 BlackScreen 显示出来并从透明渐变到不透明）。
		# move_to_front 把黑幕提到最上层：场景里 BlackScreen 常排在第一个子节点，
		# 默认会被地形/玩家/背景全部盖住，淡入淡出会“看不见”
		var black := _find_black_screen(tree.current_scene)
		if black != null:
			black.move_to_front()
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

		# 3) 把玩家放到 PlayerSpawnFromForest 标记位置。
		# 旧场景的玩家已被 change_scene_to_file 销毁；目标场景自带玩家实例时
		# 直接使用，否则按切换前记录的路径重新实例化一个玩家
		var player := tree.get_first_node_in_group("players") as Node2D
		if player == null and player_scene_path != "":
			var ps: PackedScene = load(player_scene_path)
			if ps != null:
				var inst := ps.instantiate() as Node2D
				new_scene.add_child(inst)
				player = inst
			else:
				push_warning("FadeRunner：无法加载玩家场景 %s" % player_scene_path)
		var marker := new_scene.get_node_or_null(NodePath(spawn_marker_name)) as Marker2D
		if player != null:
			if marker != null:
				player.global_position = marker.global_position
			else:
				push_warning("FadeRunner：目标场景缺少 %s 标记" % spawn_marker_name)
			# 清掉残留速度，避免出现瞬间被旧速度带偏/滑出平台
			if player is CharacterBody2D:
				(player as CharacterBody2D).velocity = Vector2.ZERO
			# 3.5) 相机补齐：level_forest 的相机是加在玩家实例上的覆盖子节点
			# （Camera2D parent="Player/Player"），不在 player.tscn 预制体里，
			# 重新实例化的玩家不会自带相机；新场景里也没有相机时，
			# 给玩家挂一个跟随相机，避免进入新场景后没有镜头
			if new_scene.find_children("*", "Camera2D", true, false).is_empty():
				var cam := Camera2D.new()
				cam.name = "FollowCamera"
				player.add_child(cam)
				cam.make_current()
		else:
			push_warning("FadeRunner：新场景中未找到也无法重建玩家")

		# 4) 新场景：先保持全黑（避免切换瞬间闪一帧），再黑屏淡出
		var black2 := _find_black_screen(new_scene)
		if black2 != null:
			black2.move_to_front()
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
