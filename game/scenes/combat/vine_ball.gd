class_name VineBall
extends Area2D
## 藤团：苔蔓投手的抛物线投射物（forest_vine_lobber 专属）。
## 数值（需求）：
##   小藤团弧线弹道：从投手手上抛向锁定落点，飞行中不造成伤害（玩家看弧线落点躲）；
##   自然落地：每一帧只检查脚下有没有地面——弹道压到第一条地面就落地展开毒苔圈，
##     绝不会向下穿过好几层地面砸到下层玩家；
##     关卡的隐形边界墙（竖直方向）对向下射线不可见，藤团不会被半路挡停，
##     始终自然飞到落点附近的地面。
##   落地展开成毒苔圈（毒苔圈由 poison_moss_zone.tscn 负责，停留 2s，圈内 5/0.5s）。

const ZONE_SCENE := preload("res://scenes/combat/poison_moss_zone.tscn")
# 藤团贴图：forest_vine_lobber_sheet.png 第 3 行右段的飞行藤团（AtlasTexture 取 region，不切图）
const BALL_SHEET := preload("res://assets/sprites/enemies/forest_vine_lobber_sheet.png")
const BALL_REGION := Rect2(1043, 502, 84, 80)
const BALL_SCALE := 0.24        # 84px -> 约 20px：空中形态（比之前的 9px 大，仍小于落地毒圈的 50px 宽）
const TERRAIN_MASK := 2         # 只认地形 layer 2；玩家/敌人本体不在这一层，不会被藤团"撞停"

# --- 弹道参数（由投手 setup 传入）---
var _start: Vector2 = Vector2.ZERO
var _target: Vector2 = Vector2.ZERO
var _flight_time: float = 0.8
var _arc_height: float = 90.0
# 刺猬时间反伤来源：投手根节点，藤团落地时接力传给毒苔圈
var damage_source: Node2D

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
	var next := _start.lerp(_target, k) - Vector2(0.0, _arc_height * 4.0 * k * (1.0 - k))
	# 自然落地检测：只在"脚下"找地面——从上一帧高度往下打到新位置，
	# 弹道压到的第一条地面就是落点（不会穿层），竖直的隐形边界墙拦不住它
	var top_y := minf(global_position.y, next.y) - 2.0
	var bottom_y := maxf(global_position.y, next.y) + 2.0
	var hit := _ground_below(Vector2(next.x, top_y), Vector2(next.x, bottom_y))
	if not hit.is_empty():
		global_position = hit["position"]
		_land()
		return
	global_position = next
	sprite.rotation += 7.0 * delta   # 藤团在空中翻滚
	if k >= 1.0:
		_land()

## 从上往下打射线找脚下的第一条地形（layer 2 的 StaticBody2D），没打到返回空字典
func _ground_below(from: Vector2, to: Vector2) -> Dictionary:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(from, to, TERRAIN_MASK)
	var hit := space.intersect_ray(query)
	return hit

## 落地：在实际落点生成毒苔圈，自己消失。
## 兜底：从落点正上方向下打一条地形射线，把毒苔圈吸附到真实地面顶面——
## 这样即便弹道/落点计算有偏差（例如目标是跳跃中的苔藓团子），毒圈也绝不会停在半空。
func _land() -> void:
	_landed = true
	var land_pos := global_position
	# 只从落点略上方往下找，避免把毒圈吸附到头顶上方另一块平台
	var ground := _ground_below(Vector2(land_pos.x, land_pos.y - 8.0),
			Vector2(land_pos.x, land_pos.y + 400.0))
	if not ground.is_empty():
		land_pos = ground["position"]
	var zone: Area2D = ZONE_SCENE.instantiate()
	# 刺猬时间反伤来源接力：投手 → 藤团 → 毒苔圈；投手已销毁则传 null
	zone.damage_source = damage_source if is_instance_valid(damage_source) else null
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(zone)
	zone.global_position = land_pos
	print("[藤团] 落地 (%.0f, %.0f)，毒苔圈展开" % [land_pos.x, land_pos.y])
	queue_free()
