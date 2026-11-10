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
var grow_time: float = 0.1     # 初生帧时长
var life_time: float = 0.5     # 整体存活
var variant: int = -1          # 石刺外形编号（-1 = 随机）

var _t := 0.0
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
	monitoring = true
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
	sprite.texture = _tex_small
	sprite.scale = Vector2(SPIKE_SCALE, SPIKE_SCALE)
	# 底边贴地：节点原点在地面线上
	_place_sprite(_tex_small.region)
	for body in get_overlapping_bodies():
		_try_hit(body)
	body_entered.connect(_try_hit)

func _place_sprite(region: Rect2) -> void:
	sprite.position = Vector2(0, -region.size.y * SPIKE_SCALE * 0.5)

func _physics_process(delta: float) -> void:
	_t += delta
	# 生长：初生 → 全开（同一种石刺的小/大两帧，宽度变化同步调整贴图位置）
	if _t >= grow_time and sprite.texture == _tex_small:
		sprite.texture = _tex_large
		_place_sprite(_tex_large.region)
	if _t >= life_time:
		queue_free()

func _try_hit(body: Node2D) -> void:
	if body in _hit:
		return
	if body.is_in_group("players") and body.has_method("take_damage"):
		_hit.append(body)
		body.take_damage(damage)
