extends Area2D
## 幽林古树灵·巨拳震地：双拳砸地那一瞬，以 Boss 脚下为中心向外炸开的一圈落叶碎土。
## 复用 boss_slam_blast 的判定范式（一次性范围伤害），但按森林主题重画演出：
##   不画火焰、不画冰霜，只用褐绿落叶 + 岩灰碎土色的贴地扩散环。
## 贴图不新增：落叶碎土完全用 _draw 程序绘制。

var damage: int = 12
var radius: float = 120.0
var blast_time: float = 0.22
# 刺猬时间反伤来源：Boss 根节点；Boss 已销毁时命中传 null
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _cs: CollisionShape2D = null

func setup(at: Vector2, p_damage: int, p_radius: float, p_blast_time: float) -> void:
	global_position = at
	damage = p_damage
	radius = p_radius
	blast_time = p_blast_time

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家（layer 1）
	monitoring = true
	z_index = 5
	_cs = CollisionShape2D.new()
	_cs.name = "BlastShape"
	var shape := CircleShape2D.new()
	shape.radius = radius
	_cs.shape = shape
	add_child(_cs)
	# 先结算一次范围内玩家，后续进入者由信号补（命中一次标记）
	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

func _physics_process(delta: float) -> void:
	_t += delta
	queue_redraw()
	if _t >= blast_time:
		queue_free()

func _try_hit(body: Node2D) -> void:
	if body in _hit or not body.is_in_group("players"):
		return
	_hit.append(body)
	var source := damage_source if is_instance_valid(damage_source) else null
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", damage, source)
	elif body.has_method("take_damage"):
		body.call("take_damage", damage)

## 落叶碎土：贴地扩散的双环 + 放射状碎屑（褐绿/岩灰，无火焰无冰）
func _draw() -> void:
	var k := clampf(_t / blast_time, 0.0, 1.0)
	var a := 1.0 - k
	var leafy := Color(0.42, 0.52, 0.24, a * 0.85)     # 落叶褐绿
	var mossy := Color(0.26, 0.42, 0.30, a * 0.60)     # 苔绿
	var dust := Color(0.38, 0.36, 0.31, a * 0.45)      # 岩灰碎土
	# 贴地冲击环：从脚底向外扩
	draw_arc(Vector2.ZERO, radius * (0.30 + 0.85 * k), 0.0, TAU, 40, leafy, 5.0, true)
	draw_arc(Vector2.ZERO, radius * (0.65 + 0.70 * k), 0.0, TAU, 40, mossy, 3.0, true)
	draw_circle(Vector2.ZERO, radius * (1.0 - 0.25 * k), dust)
	# 放射状落叶碎屑：12 片，随时间向外抛
	for i in 12:
		var ang := TAU * i / 12.0 + 0.15
		var r := radius * (0.35 + 0.75 * k)
		var p := Vector2(cos(ang), sin(ang)) * r
		var chip := Vector2(cos(ang + 1.2), sin(ang + 1.2)) * (5.0 - 2.0 * k)
		draw_line(p - chip, p + chip, leafy, 2.0, true)
