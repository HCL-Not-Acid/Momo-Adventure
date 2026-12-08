extends Area2D
## Boss 地刺：施放后从地面迸发的岩浆石刺（一次性范围伤害）
## 原图两条地刺条带里是多根石刺排在一起，已按"尖端连通域"逐根切开：
## 每根地刺取自己的 small（初生）/ large（全开）region，随机选一种外形，
## 底边贴地面，出现即结算范围内玩家，随后消散。判定盒按单根收窄，玩家可躲。

const SHEET := preload("res://assets/sprites/enemies/boss_stone_golem_attacks2.png")

# 单根石刺 region（尖端连通域分析切分；x 已向两侧外扩含基座，底边 = 条带底）
const SMALL_REGIONS: Array[Rect2] = [
	Rect2(939, 1546, 56, 131),
	Rect2(1030, 1546, 89, 131),
	Rect2(1157, 1546, 50, 131),
]
const LARGE_REGIONS: Array[Rect2] = [
	Rect2(851, 1729, 84, 142),
	Rect2(933, 1729, 64, 142),
	Rect2(993, 1729, 66, 142),
	Rect2(1057, 1729, 74, 142),
	Rect2(1128, 1729, 96, 142),
	Rect2(1218, 1729, 72, 142),
]
const SPIKE_SCALE := 0.5

var damage: int = 10
var forecast_time: float = 0.25  # 地面鼓包预兆时长（预兆期不判定，读招用）
var grow_time: float = 0.1     # 初生帧时长
var life_time: float = 0.5     # 整体存活
var variant: int = -1          # 石刺外形编号（-1 = 随机）
var ground_sink: float = 4.0   # 贴地下沉：把刺底往地面下压几像素，视觉上根扎进地面（0 = 底边正好贴地面线上缘）
# 刺猬时间反伤来源：Boss 根节点，逐根生成时写入；Boss 死亡销毁后命中传 null
var damage_source: Node2D

var _t := 0.0
var _forecasting := true
var _hit: Array = []
var _tex_small: AtlasTexture
var _tex_large: AtlasTexture
var _cs: CollisionShape2D = null

@onready var sprite: Sprite2D = $Sprite

func setup(at: Vector2, p_damage: int, p_variant: int = -1) -> void:
	global_position = at
	damage = p_damage
	variant = p_variant

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家
	z_index = 4
	_cs = CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	# 判定盒按"单根"收窄：宽 = 全开宽度 × 0.55，高 50，中心在地面以上 25px
	var lr := LARGE_REGIONS[0]
	shape.size = Vector2(lr.size.x * SPIKE_SCALE * 0.55, 50)
	_cs.shape = shape
	_cs.position = Vector2(0, -25)
	add_child(_cs)
	if variant < 0:
		variant = randi() % SMALL_REGIONS.size()
	_tex_small = AtlasTexture.new()
	_tex_small.atlas = SHEET
	_tex_small.region = SMALL_REGIONS[variant % SMALL_REGIONS.size()]
	_tex_large = AtlasTexture.new()
	_tex_large.atlas = SHEET
	_tex_large.region = LARGE_REGIONS[variant % LARGE_REGIONS.size()]
	# 预兆期：地面鼓包 —— 初生帧缩小+压暗+半透明贴在地面，不判定、不伤人
	monitoring = false
	sprite.texture = _tex_small
	sprite.scale = Vector2(SPIKE_SCALE * 0.35, SPIKE_SCALE * 0.35)
	sprite.modulate = Color(1.0, 0.85, 0.85, 0.7)
	_place_sprite(_tex_small.region, SPIKE_SCALE * 0.35)
	body_entered.connect(_try_hit)

func _place_sprite(region: Rect2, scl: float = SPIKE_SCALE) -> void:
	# 底边贴地：节点原点在地面线上，整体再往下压 ground_sink 使刺根扎进地面
	sprite.position = Vector2(0, -region.size.y * scl * 0.5 + ground_sink)

func _physics_process(delta: float) -> void:
	_t += delta
	# 鼓包预兆：顶出到 0.25s 才真正破土（此刻起结算）
	if _forecasting:
		if _t >= forecast_time:
			_forecasting = false
			monitoring = true
			sprite.scale = Vector2(SPIKE_SCALE, SPIKE_SCALE)
			sprite.modulate = Color.WHITE
			_place_sprite(_tex_small.region)
			for body in get_overlapping_bodies():
				_try_hit(body)
		return
	# 生长：初生 → 全开（同一种石刺的小/大两帧，宽度变化同步调整贴图位置）
	if _t >= forecast_time + grow_time and sprite.texture == _tex_small:
		sprite.texture = _tex_large
		_place_sprite(_tex_large.region)
	if _t >= forecast_time + life_time:
		queue_free()

func _try_hit(body: Node2D) -> void:
	if body in _hit:
		return
	if not body.is_in_group("players"):
		return
	# 一次命中一个标记（_hit）；刺猬时间免伤也不重试
	_hit.append(body)
	var source := damage_source if is_instance_valid(damage_source) else null
	if body.has_method("receive_enemy_hit"):
		body.call("receive_enemy_hit", damage, source)
	elif body.has_method("take_damage"):
		body.call("take_damage", damage)
