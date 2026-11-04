extends Node2D
## 测试脚本：随机在地板上生成一些宝箱
##
## 使用方法：
##   1) 在关卡里新建一个 Node2D（例如挂在 Test_Collision 下），把本脚本挂上去；
##   2) 在检查器里调整参数（生成数量、随机 x 范围等，均相对本节点位置）；
##   3) 运行游戏，脚本会向下发射射线找到地板顶面，把宝箱摆上去。
##
## 说明：
##   - 射线只检测 floor_mask 指定的物理层（地板 StaticBody2D 在 layer 2）；
##   - 只取朝上的表面（normal 向上），不会把宝箱插进墙里；
##   - 宝箱之间保持 min_spacing 间距，避免挤在一起。

@export var chest_scene: PackedScene = preload("res://scenes/forest_level/chest_normal.tscn")
## 生成数量
@export var chest_count: int = 5
## 随机 x 范围（相对本节点位置）
@export var spawn_x_range: Vector2 = Vector2(0.0, 960.0)
## 射线起点高度（相对本节点 y，往上取，保证高于所有地板）
@export var ray_start_y: float = -2000.0
## 地板所在的物理层（bitmask），Floors 的 StaticBody2D 在 layer 2
@export_flags_2d_physics var floor_mask: int = 2
## 两个宝箱之间的最小水平间距
@export var min_spacing: float = 80.0
## 宝箱节点原点相对"地板顶面"的偏移
## 默认值已按 chest_normal.tscn 中 Sprite2D 位置 (58, -2) 与贴图内容底边计算，
## 使宝箱视觉正好落在地板上且水平居中；若你之后把 Sprite2D 归零居中，改为 Vector2(0, -16)
@export var chest_offset: Vector2 = Vector2(-58.0, -15.0)

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	# 延迟一帧，确保物理空间已就绪
	call_deferred("_spawn_chests")


func _spawn_chests() -> void:
	var space := get_world_2d().direct_space_state
	var placed_x: Array[float] = []
	var attempts := 0
	var max_attempts := chest_count * 30

	while placed_x.size() < chest_count and attempts < max_attempts:
		attempts += 1
		var x := _rng.randf_range(spawn_x_range.x, spawn_x_range.y)

		# 与已放置宝箱保持间距
		var too_close := false
		for px in placed_x:
			if absf(px - x) < min_spacing:
				too_close = true
				break
		if too_close:
			continue

		var floor_top := _find_floor_top(space, x)
		if is_nan(floor_top):
			continue

		var chest := chest_scene.instantiate()
		add_child(chest)
		chest.global_position = global_position + Vector2(x, floor_top) + chest_offset
		placed_x.append(x)

	if placed_x.size() < chest_count:
		push_warning("ChestTest: 只生成了 %d/%d 个宝箱（范围内可用位置不足）" % [placed_x.size(), chest_count])


## 从高处向下发射射线，返回该 x 处地板顶面的相对 y；找不到返回 NAN
func _find_floor_top(space: PhysicsDirectSpaceState2D, x: float) -> float:
	var from := global_position + Vector2(x, ray_start_y)
	var to := global_position + Vector2(x, ray_start_y + 10000.0)
	var query := PhysicsRayQueryParameters2D.create(from, to, floor_mask)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	# 只要朝上的表面（法线向上），过滤掉墙侧面等
	var normal: Vector2 = hit["normal"]
	if normal.y > -0.5:
		return NAN
	return to_local(hit["position"]).y
