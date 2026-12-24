extends Area2D
## 幽林古树灵·风息吐息（替换原孢子云吐息）：朝玩家所在方向「单向」喷射风爆气浪。
## 视觉用 wind/air-burst 17 帧动画（发射点在图片左侧、气浪向右扩散；朝左时 flip_h）。
## 命中玩家：每 tick_interval 扣血一次（伤害+击退），并沿风向把玩家推开一段距离、
## 带地形阻挡检查（不推入墙）。判定为身前单向矩形风带（非原扇形），持续 duration 秒。
## 每个目标每次命中只推一次；玩家受击无敌帧由玩家侧统一处理。

const FRAMES := preload("res://scenes/combat/wind_breath_frames.tres")

var damage: int = 10
var duration: float = 0.5
var tick_interval: float = 0.25
var reach: float = 190.0
var push_per_hit: float = 42.0        # 每次命中沿风向推开玩家的像素
var band_half_height: float = 30.0    # 风带半高（由 setup 的扇形半角换算）
var damage_source: Node2D

var _facing_right := true
var _t := 0.0
var _next_tick := 0.05   # 首帧延后：等物理服务器登记新加碰撞形状的重叠，避免第一次结算落空
var _pushed_this_tick: Dictionary = {}
var _cs: CollisionShape2D = null

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D

## 兼容原孢子云吐息的 setup 签名；p_half_angle 用于换算风带半高（二阶段更宽）。
func setup(at: Vector2, p_damage: int, facing_right: bool, p_duration: float,
		p_reach: float, p_half_angle: float) -> void:
	global_position = at
	damage = p_damage
	duration = p_duration
	reach = p_reach
	band_half_height = clampf(tan(p_half_angle) * p_reach * 0.45, 20.0, 72.0)
	_facing_right = facing_right
	# setup 可能早于/晚于 _ready，两处都调用 _configure，内部按当前参数重建形状
	if is_node_ready():
		_configure()

func _ready() -> void:
	add_to_group("boss_attacks")
	add_to_group("enemy_bullets")   # Boss 死亡清弹幕会清掉它
	collision_layer = 0
	collision_mask = 1              # 只检测玩家
	monitoring = true
	z_index = 6
	_configure()

## 按当前参数（朝向/射程/带宽）重建判定形状与动画，可重复调用。
func _configure() -> void:
	var dir := 1.0 if _facing_right else -1.0
	# 单向矩形风带：从 Boss 身前延伸 reach，中心在 dir*reach/2
	if _cs == null:
		_cs = CollisionShape2D.new()
		add_child(_cs)
	var rect := RectangleShape2D.new()
	rect.size = Vector2(reach, band_half_height * 2.0)
	_cs.shape = rect
	_cs.position = Vector2(dir * reach * 0.5, 0.0)
	# 动画：图片发射点在左、气浪向右扩散 → 朝右直接播，朝左 flip_h
	anim.sprite_frames = FRAMES
	anim.flip_h = not _facing_right
	# 缩放使图宽≈射程，图片中心放在身前 reach/2
	var scl := reach / 112.0
	anim.scale = Vector2(scl, scl)
	anim.position = Vector2(dir * reach * 0.5, 0.0)
	if not anim.is_playing():
		anim.play("breath")

func _physics_process(delta: float) -> void:
	_t += delta
	# 分段结算：每 tick 对风带内玩家扣血一次并推开
	while _t >= _next_tick and _next_tick < duration:
		_hit_once()
		_pushed_this_tick.clear()
		_next_tick += tick_interval
	if _t >= duration:
		queue_free()

func _hit_once() -> void:
	var dir := 1.0 if _facing_right else -1.0
	for body in get_overlapping_bodies():
		if not body.is_in_group("players") or body in _pushed_this_tick:
			continue
		_pushed_this_tick[body] = true
		var source := damage_source if is_instance_valid(damage_source) else null
		var landed := false
		if body.has_method("receive_enemy_hit"):
			landed = bool(body.call("receive_enemy_hit", damage, source))
		elif body.has_method("take_damage"):
			body.call("take_damage", damage)
			landed = true
		# 命中才推退（无敌/免伤帧不推）；纯位移 + 地形检查，不写 velocity
		if landed:
			_push_back(body, dir)

func _push_back(body: Node2D, dir: float) -> void:
	var target := body.global_position
	target.x += dir * push_per_hit
	# 落点撞墙则保持原位（排除玩家自身， terrain mask=2）
	var probe := _push_probe(body)
	var space := get_world_2d().direct_space_state
	var q := PhysicsShapeQueryParameters2D.new()
	var rect := RectangleShape2D.new()
	# 探测框按目标自身碰撞盒推算（底边离脚底留 10px）：玩家1原点在身体中心、火狐原点在脚底，
	# 固定 18×40 居中框对火狐会伸进地面，导致每次都被误判为撞墙而推不开。
	rect.size = probe[1]
	q.shape = rect
	q.transform = Transform2D(0.0, target + probe[0])
	q.collision_mask = 2
	q.collide_with_areas = false
	q.exclude = [body.get_rid()]
	if not space.intersect_shape(q, 1).is_empty():
		return
	body.global_position = target

## 返回 [探测框相对目标原点的中心偏移, 探测框尺寸]：取目标本体的矩形碰撞盒（排除攻击 Area），
## 底边离脚底留 10px 余量、顶部略高于头顶，避免把脚下地面误判成墙。
func _push_probe(body: Node2D) -> Array:
	for c in body.find_children("*", "CollisionShape2D", true, false):
		var bcs := c as CollisionShape2D
		if bcs == null or bcs.disabled or not bcs.shape is RectangleShape2D:
			continue
		if bcs.get_parent() is Area2D:
			continue
		var bs := (bcs.shape as RectangleShape2D).size
		if bs.x <= 0.0 or bs.y <= 0.0:
			continue
		var bottom_rel := bcs.position.y + bs.y * 0.5
		var top_rel := bcs.position.y - bs.y * 0.5
		var probe_bottom := bottom_rel - 10.0
		var probe_top := minf(top_rel - 2.0, probe_bottom - 6.0)
		var probe_size := Vector2(maxf(bs.x - 2.0, 8.0), probe_bottom - probe_top)
		return [Vector2(bcs.position.x, (probe_bottom + probe_top) * 0.5), probe_size]
	return [Vector2(0.0, -6.0), Vector2(18.0, 32.0)]
