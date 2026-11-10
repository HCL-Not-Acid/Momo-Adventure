class_name VineBall
extends Area2D
## 藤团：苔蔓投手的抛物线投射物（forest_vine_lobber 专属）。
## 数值（需求）：
##   弧线弹道：从投手手上抛向锁定落点，飞行中不造成伤害（玩家看弧线落点躲）；
##   落地展开成毒苔圈（毒苔圈由 poison_moss_zone.tscn 负责，停留 2s，圈内 5/0.5s）。
## 纯视觉弹道 + 定点落地：不做中途碰撞，弹道完全可预读，考验的是走位。

const ZONE_SCENE := preload("res://scenes/combat/poison_moss_zone.tscn")
# 藤团贴图：forest_vine_lobber_sheet.png 第 3 行右段的飞行藤团（AtlasTexture 取 region，不切图）
const BALL_SHEET := preload("res://assets/sprites/enemies/forest_vine_lobber_sheet.png")
const BALL_REGION := Rect2(1043, 502, 84, 80)
const BALL_SCALE := 0.2         # 84px -> 约 17px

# --- 弹道参数（由投手 setup 传入）---
var _start: Vector2 = Vector2.ZERO
var _target: Vector2 = Vector2.ZERO
var _flight_time: float = 0.8
var _arc_height: float = 90.0

var _t := 0.0
var _landed := false

@onready var sprite: Sprite2D = $Sprite

## 投手在出手帧调用：给定起点（手部）、锁定落点、飞行时长与弧高
func setup(from: Vector2, target: Vector2, flight_time: float, arc_height: float) -> void:
	_start = from
	_target = target
	_flight_time = maxf(flight_time, 0.1)
	_arc_height = arc_height
	# 立刻摆到出手位置：setup() 在 add_child 之后调用，_ready 时还不知道起点，
	# 这里不定位的话藤团会先闪一下世界原点再飞出来。
	global_position = from

func _ready() -> void:
	add_to_group("enemy_bullets")
	# 纯弹道：不开碰撞（毒苔圈才做伤害判定）
	monitoring = false
	var tex := AtlasTexture.new()
	tex.atlas = BALL_SHEET
	tex.region = BALL_REGION
	sprite.texture = tex
	sprite.scale = Vector2(BALL_SCALE, BALL_SCALE)
	global_position = _start

func _physics_process(delta: float) -> void:
	if _landed:
		return
	_t += delta
	var k := clampf(_t / _flight_time, 0.0, 1.0)
	# 抛物线：水平线性插值 + 竖直方向叠一个先升后降的弧（4k(1-k) 在 0 和 1 处为 0，中点为 1）
	global_position = _start.lerp(_target, k) - Vector2(0.0, _arc_height * 4.0 * k * (1.0 - k))
	sprite.rotation += 7.0 * delta   # 藤团在空中翻滚
	if k >= 1.0:
		_land()

## 落地：在落点生成毒苔圈，自己消失
func _land() -> void:
	_landed = true
	var zone: Area2D = ZONE_SCENE.instantiate()
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(zone)
	zone.global_position = _target
	print("[藤团] 落地 (%.0f, %.0f)，毒苔圈展开" % [_target.x, _target.y])
	queue_free()
