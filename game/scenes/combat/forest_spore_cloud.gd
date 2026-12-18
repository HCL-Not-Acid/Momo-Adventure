extends Area2D
## 幽林古树灵·孢子云吐息：朝身前喷出一束扇形孢子雾（蓝紫高饱和危险色）。
## 雾气无专用美术素材 → 全部用 _draw 程序生成：多层扇形雾 + 团絮 + 漂浮孢子颗粒。
## 判定与粒子共用同一扇形角度/射程：每 0.25s 结算一次束内伤害（10/0.25s），
## 玩家在雾里待满 0.5s 共吃 2 次；无敌帧由玩家侧统一处理。

var damage: int = 10
var duration: float = 0.5
var tick_interval: float = 0.25
var reach: float = 190.0
var half_angle: float = 0.42      # 弧度，一阶段扇形半角；二阶段由 Boss 传更大的值
# 刺猬时间反伤来源：Boss 根节点
var damage_source: Node2D

var _facing_right := true
var _t := 0.0
var _next_tick := 0.0
var _cs_nodes: Array[CollisionShape2D] = []

func setup(at: Vector2, p_damage: int, facing_right: bool, p_duration: float,
		p_reach: float, p_half_angle: float) -> void:
	global_position = at
	damage = p_damage
	duration = p_duration
	reach = p_reach
	half_angle = p_half_angle
	_facing_right = facing_right

func _ready() -> void:
	add_to_group("boss_attacks")
	add_to_group("enemy_bullets")   # Boss 死亡时统一清弹幕会清掉它
	collision_layer = 0
	collision_mask = 1              # 只打玩家
	monitoring = true
	z_index = 6
	_build_fan_shapes()
	queue_redraw()

## 扇形判定：7 条射线 × 3 段圆，拼出对称扇形；只判面朝一侧
func _build_fan_shapes() -> void:
	var dir := 1.0 if _facing_right else -1.0
	var rays := 7
	for ri in rays:
		var a := lerpf(-half_angle, half_angle, float(ri) / float(rays - 1))
		for di in 3:
			var d := reach * (0.32 + 0.30 * di)
			var cs := CollisionShape2D.new()
			var shape := CircleShape2D.new()
			shape.radius = 22.0 + 6.0 * di
			cs.shape = shape
			cs.position = Vector2(dir * cos(a) * d, sin(a) * d - 8.0)
			add_child(cs)
			_cs_nodes.append(cs)

func _physics_process(delta: float) -> void:
	_t += delta
	queue_redraw()
	# 分段结算：进入/停留在雾里的玩家每 tick_interval 吃一次
	while _t >= _next_tick and _next_tick < duration:
		_tick_hit()
		_next_tick += tick_interval
	if _t >= duration:
		queue_free()

func _tick_hit() -> void:
	var done: Array = []
	for body in get_overlapping_bodies():
		if not body.is_in_group("players") or body in done:
			continue
		done.append(body)
		var source := damage_source if is_instance_valid(damage_source) else null
		if body.has_method("receive_enemy_hit"):
			body.call("receive_enemy_hit", damage, source)
		elif body.has_method("take_damage"):
			body.call("take_damage", damage)

## 程序化雾气：三层扇形铺底 + 团絮 + 孢子颗粒，全部随 t 呼吸/前推
func _draw() -> void:
	var dir := 1.0 if _facing_right else -1.0
	var k := clampf(_t / duration, 0.0, 1.0)
	var grow := clampf(_t / 0.12, 0.0, 1.0)      # 起手 0.12s 内扇形铺开
	var r := reach * grow
	var fade := 1.0 - pow(k, 2.2)                # 末段快速消散
	var origin := Vector2(0.0, -8.0)

	# 三层扇形：外深内浅，蓝紫高饱和（危险色）
	var layers := [
		{"s": 1.00, "c": Color(0.42, 0.20, 0.78, 0.30 * fade)},
		{"s": 0.82, "c": Color(0.52, 0.30, 0.88, 0.34 * fade)},
		{"s": 0.60, "c": Color(0.62, 0.42, 0.96, 0.38 * fade)},
	]
	for lay in layers:
		var pts := PackedVector2Array([origin])
		var segs := 10
		for i in segs + 1:
			var a := lerpf(-half_angle, half_angle, float(i) / float(segs))
			var rr: float = r * float(lay["s"])
			pts.append(origin + Vector2(dir * cos(a) * rr, sin(a) * rr * 0.72))
		draw_colored_polygon(pts, lay["c"])

	# 团絮：沿射线分布的大小圆，随时间向外/侧向漂移
	for i in 22:
		var a := lerpf(-half_angle, half_angle, float(i % 11) / 10.0)
		var band := (i / 11) % 2
		var d := r * (0.30 + 0.24 * band + 0.16 * sin(_t * 5.0 + i * 2.3))
		var off := sin(_t * 3.1 + i) * 6.0
		var p := origin + Vector2(dir * cos(a) * d, sin(a) * d * 0.72 + off)
		var puff_r := 13.0 + 7.0 * sin(i * 1.7 + _t * 4.0)
		var col := Color(0.58, 0.36, 0.92, 0.20 * fade)
		draw_circle(p, maxf(4.0, puff_r), col)

	# 孢子颗粒：细小亮点，向前飘并带轻微随机抖动
	for i in 30:
		var a := lerpf(-half_angle, half_angle, float((i * 7) % 30) / 29.0)
		var d := r * (0.18 + 0.78 * fposmod(float(i) / 30.0 + _t * 0.9, 1.0))
		var jitter := sin(_t * 9.0 + i * 3.7) * 5.0
		var p := origin + Vector2(dir * cos(a) * d, sin(a) * d * 0.72 + jitter)
		draw_circle(p, 2.0, Color(0.72, 0.52, 1.0, 0.75 * fade))
