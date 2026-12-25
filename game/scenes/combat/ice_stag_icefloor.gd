extends Area2D
## 霜角鹿冲锋沿途留下的荆棘地刺（thorn-wall）：27 帧动画，从地面长出、短暂停留后缩回消失。
## 视觉用 pvfx thorn-wall 的 sprite-sheet（褐枝+绿叶，刺尖朝上，底部贴地）；
## 锚点 = 图片内 (64,60) 落在节点原点（地面脚踩线），刺向上长。
## 命中玩家造成 5 伤害（走 receive_enemy_hit 以保留刺猬时间免伤/反伤），每块对同一玩家只结算一次；
## 目标处于受击无敌帧时暂不消耗本块地刺：只要目标仍站在刺上，后续物理帧会继续尝试直到伤害真正落地
## （修掉冲锋撞到火狐后，紧跟着在它脚下长出的地刺被无敌帧吞掉、火狐完全不吃地刺伤害的问题）；
## 不再减速、不再修改玩家 move_speed。动画播完自动 queue_free。

const FRAMES := preload("res://scenes/combat/thorn_wall_frames.tres")
const DAMAGE := 5

# 刺底锚点对齐地面：AnimatedSprite2D 默认 centered=true（图片中心在 offset）。
# 帧 128×70 的 pivot=(64,60)，相对图片中心 (64,35) 为 (0,25)；要让 pivot 落在节点原点，
# offset=(0,-25)。与 scale 无关，缩放后 pivot 仍在原点 = 地面顶边，不悬空。
const SPRITE_OFFSET := Vector2(0.0, -25.0)
const IMG_W := 128.0
const IMG_H := 70.0

var _hit_bodies: Array[Node] = []

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D
@onready var hit_shape: CollisionShape2D = $CollisionShape2D

## 由霜角鹿按跑过的距离调用：width = 这一小段地刺的显示宽度（不重叠、不超出跑过距离）。
## 缩放后刺底锚点仍落在节点原点（offset 随 scale 一起缩放），节点原点由调用方贴到该处地面。
func setup(width: float) -> void:
	var scl := width / IMG_W
	anim.scale = Vector2(scl, scl)
	var display_h := IMG_H * scl
	var rect := RectangleShape2D.new()
	rect.size = Vector2(width * 0.9, display_h * 0.85)
	hit_shape.shape = rect
	hit_shape.position = Vector2(0.0, -display_h * 0.42)

func _ready() -> void:
	z_index = 1
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	anim.sprite_frames = FRAMES
	anim.offset = SPRITE_OFFSET
	anim.play("thorn")
	# 动画结束即释放（末帧本身已缩回消失）；兜底定时器防止动画信号丢失
	anim.animation_finished.connect(queue_free)
	var guard := get_tree().create_timer(2.4)
	guard.timeout.connect(queue_free)

func _physics_process(_delta: float) -> void:
	# 轮询仍在刺上的玩家：命中时正处受击无敌帧则未被记入 _hit_bodies，无敌结束后若还站在刺上要补结算。
	for b in get_overlapping_bodies():
		_try_hit(b)


func _on_body_entered(body: Node) -> void:
	_try_hit(body)


## 尝试对 body 结算一次地刺伤害；只有伤害真正生效（或被目标的护盾/反伤处理）才记入 _hit_bodies，
## 目标处于受击无敌帧时返回 false 并由后续物理帧继续重试。每块地刺对同一玩家最多结算一次。
func _try_hit(body: Node) -> void:
	if body == null or body in _hit_bodies or not body.is_in_group("players"):
		return
	var landed := false
	if body.has_method("receive_enemy_hit"):
		var handled: Variant = body.call("receive_enemy_hit", DAMAGE, self)
		landed = not (handled is bool and not bool(handled))
	elif body.has_method("take_damage"):
		var result: Variant = body.call("take_damage", DAMAGE)
		landed = not (result is bool and not bool(result))
	if not landed:
		return
	_hit_bodies.append(body)
	print("[霜角鹿地刺] 命中玩家（%d 伤，无减速）" % DAMAGE)

## 供测试 HUD/验证显示当前是否有玩家踩在地刺范围里
func has_player() -> bool:
	for b in get_overlapping_bodies():
		if b.is_in_group("players"):
			return true
	return false
