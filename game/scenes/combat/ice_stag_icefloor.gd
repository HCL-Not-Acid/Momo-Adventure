extends Area2D
## 霜角鹿冲锋留下的冰面：纯 Godot 内置节点，无外部贴图、无硬描边、无投影。
## 锚点 = 底部中心：节点原点压在平台地面顶边上，视觉层只向上长 8px（横版侧视薄长条），
## 上下边与地面平行；填充 #BFE3EE alpha 50%，下缘顶点色淡出到雪地色，
## 仅上边缘一条 #EAF6FF 细高光；裂纹/碎冰片都收在长条内部。
## 渲染层级：地面 z=0，冰面 z=1，玩家 z=2（进入时只上调、不降低玩家层级）。
## 判定层：Area2D layer=2（地形）/ mask=1（只检测玩家身体），碰撞形状同样是贴地薄长条。
## 生存 2s，最后 0.5s 整体渐隐后 queue_free；玩家踩上只触发一次减速（0.6 / 1.5s），
## 不造成伤害；玩家脚本尚无 apply_slow 时退化为临时修改 move_speed，多块冰面不叠加。

const WIDTH := 180.0
const HEIGHT := 8.0                                        # 薄扁长条：8px
const LIFETIME := 2.0
const FADE_TIME := 0.5
const SLOW_FACTOR := 0.6
const SLOW_TIME := 1.5
const ICE_FILL := Color(0.749, 0.890, 0.933, 0.50)          # #BFE3EE alpha 50%
const SNOW_FADE := Color(0.957, 0.984, 1.0, 0.0)            # 下缘过渡到雪地色（透明）
const HIGHLIGHT := Color(0.918, 0.965, 1.0, 0.80)           # #EAF6FF 上缘细高光
const CRACK_COLOR := Color(1.0, 1.0, 1.0, 0.50)

var _triggered := false

func _ready() -> void:
	z_index = 1
	body_entered.connect(_on_body_entered)
	_build_visual()
	# 2s 寿命：最后 0.5s 整体渐隐（Area2D 继承 CanvasItem，modulate 会传到子节点）
	var tw := create_tween()
	tw.tween_interval(LIFETIME - FADE_TIME)
	tw.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	tw.tween_callback(queue_free)

## 视觉层：底边 y=0 对齐节点原点（地面顶边），整体向上 8px；无外描边/投影
func _build_visual() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var visual := Node2D.new()
	visual.name = "IceVisual"
	add_child(visual)

	# 上下边完全水平，与地面走向平行；只有左右端略微不规则
	var x0 := -WIDTH * 0.5 + rng.randf_range(0.0, 3.0)
	var x1 := WIDTH * 0.5 - rng.randf_range(0.0, 3.0)
	var pts := PackedVector2Array([
		Vector2(x0, -HEIGHT), Vector2(x1, -HEIGHT),
		Vector2(x1, 0.0), Vector2(x0, 0.0),
	])
	var surface := Polygon2D.new()
	surface.name = "IceSurface"
	surface.polygon = pts
	surface.color = Color.WHITE
	# 上缘浅蓝白半透，下缘顶点色淡出到雪色 → 没有硬边
	surface.vertex_colors = PackedColorArray([
		ICE_FILL, ICE_FILL, SNOW_FADE, SNOW_FADE,
	])
	visual.add_child(surface)

	# 仅上边缘一条细白高光（比冰面略短，不做闭合描边）
	var highlight := Line2D.new()
	highlight.name = "IceHighlight"
	highlight.points = PackedVector2Array([
		Vector2(x0 + 3.0, -HEIGHT + 0.5), Vector2(x1 - 3.0, -HEIGHT + 0.5),
	])
	highlight.width = 1.0
	highlight.default_color = HIGHLIGHT
	visual.add_child(highlight)

	# 2~3 条随机短裂纹，严格收在长条内部
	for _i in rng.randi_range(2, 3):
		var crack := Line2D.new()
		crack.name = "IceCrack"
		var cx := rng.randf_range(x0 + 10.0, x1 - 10.0)
		var cy := rng.randf_range(-HEIGHT + 2.5, -2.0)
		crack.points = PackedVector2Array([
			Vector2(cx - 6.0, cy - 0.5),
			Vector2(cx, cy + 0.8),
			Vector2(cx + 7.0, cy - 0.5),
		])
		crack.width = 0.8
		crack.default_color = CRACK_COLOR
		visual.add_child(crack)

	# 1~2 片碎冰，小三角同样收在长条内部
	for _i in rng.randi_range(1, 2):
		var shard := Polygon2D.new()
		shard.name = "IceShard"
		var sx := rng.randf_range(x0 + 14.0, x1 - 14.0)
		var sy := rng.randf_range(-HEIGHT + 3.0, -3.0)
		shard.polygon = PackedVector2Array([
			Vector2(sx - 3.0, sy + 1.5),
			Vector2(sx + 2.0, sy - 1.5),
			Vector2(sx + 4.0, sy + 1.5),
		])
		shard.color = Color(ICE_FILL.r, ICE_FILL.g, ICE_FILL.b, 0.6)
		visual.add_child(shard)

func _on_body_entered(body: Node) -> void:
	# 每块冰面对同一玩家只触发一次，离开不解除；冰面本身不造成伤害
	if _triggered or not body.is_in_group("players"):
		return
	_triggered = true
	# 层级保证：地面0 / 冰面1 / 玩家2，脚踩冰面不穿模、不悬浮
	if body is Node2D and (body as Node2D).z_index < 2:
		(body as Node2D).z_index = 2
	if body.has_method("apply_slow"):
		body.call("apply_slow", SLOW_FACTOR, SLOW_TIME)
	else:
		var base: Variant = body.get_meta("ice_slow_base", body.get("move_speed"))
		if base == null:
			return
		body.set_meta("ice_slow_base", base)
		body.set("move_speed", float(base) * SLOW_FACTOR)
	body.set_meta("ice_slow_until", Time.get_ticks_msec() + int(SLOW_TIME * 1000.0))
	var t := get_tree().create_timer(SLOW_TIME)
	t.timeout.connect(func(): _restore_speed(body))

func _restore_speed(body: Node) -> void:
	if not is_instance_valid(body) or not body.has_meta("ice_slow_base"):
		return
	# 中途又踩到别的冰面则本次不恢复，由最后一次的计时器恢复
	if Time.get_ticks_msec() < int(body.get_meta("ice_slow_until", 0)):
		return
	var base: Variant = body.get_meta("ice_slow_base")
	if body.get("move_speed") != null:
		body.set("move_speed", float(base))
	body.remove_meta("ice_slow_base")
	body.remove_meta("ice_slow_until")

## 供测试 HUD 显示当前是否有人踩在冰面上
func has_player() -> bool:
	for b in get_overlapping_bodies():
		if b.is_in_group("players"):
			return true
	return false
