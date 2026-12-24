extends Area2D
## Boss 横扫：挥拳瞬间身前扇形范围的近战判定（一次性，碰到的玩家各吃一刀）。
## 剑光用独立素材 boss_stone_golem_slash_effect.png 的 3 帧弧光（原图集自带的剑光已去掉）：
## 弧光紧贴本体前方挥出，判定盒与弧光范围对应（前伸 143px）。

const FX_TEX := preload("res://assets/sprites/enemies/boss_stone_golem_slash_effect.png")
## 3 帧剑光逐帧 region（紧贴内容 + 2px 留边），居中绘制在弧光中心
const FX_REGIONS: Array[Rect2] = [
	Rect2(100, 228, 593, 352),
	Rect2(754, 194, 693, 418),
	Rect2(1726, 285, 372, 332),
]
const FX_SCALE := 0.275
const FX_OFFSET := Vector2(66.0, -12.0)   # 弧光中心在面朝方向前方 66px（贴近本体，外缘约 163px）
const FX_FPS := 15.0
const FX_TIME := 0.24                     # 3 帧剑光演出总时长（判定窗口结束后仍把弧光播完再销毁）

var damage: int = 20
var lifetime: float = 0.18
# 刺猬时间反伤来源：Boss 根节点，横扫生成时写入；Boss 已销毁时命中传 null
var damage_source: Node2D

var _t := 0.0
var _hit: Array = []
var _facing_right := true
var _fx: AnimatedSprite2D = null

@onready var cs: CollisionShape2D = $HitBox

func setup(at: Vector2, p_damage: int, facing_right: bool) -> void:
	global_position = at
	damage = p_damage
	# 记下朝向。setup() 在 add_child() 之后调用（_ready 已经跑过），
	# 所以朝向必须在这里再套用一次，否则判定盒永远落在 Boss 右侧。
	# 之前用 scale.x=-1 翻转：Godot 物理对负缩放碰撞体支持不可靠，
	# 朝左时判定盒实际仍停在右侧 → 扫到背后。改成正/负偏移，物理必然正确。
	_facing_right = facing_right
	_apply_facing()
	if _fx != null:
		_fx.play(&"slash")
	# 判定盒搬到位后补一次重叠检测（玩家可能已经站在判定带里）
	for body in get_overlapping_bodies():
		_try_hit(body)

func _ready() -> void:
	add_to_group("boss_attacks")
	collision_layer = 0
	collision_mask = 1          # 只打玩家
	monitoring = true
	z_index = 4
	var shape := RectangleShape2D.new()
	shape.size = Vector2(150, 100)   # 挥拳弧光判定：150×100（随剑光收近缩小，原 170×100）
	cs.shape = shape
	_apply_facing()
	body_entered.connect(_try_hit)
	_build_fx()

## 搭建独立剑光动画（3 帧，单次播放不循环）
func _build_fx() -> void:
	_fx = AnimatedSprite2D.new()
	_fx.name = "SlashFx"
	var frames := SpriteFrames.new()
	frames.add_animation(&"slash")
	frames.set_animation_speed(&"slash", FX_FPS)
	frames.set_animation_loop(&"slash", false)
	for r in FX_REGIONS:
		var tex := AtlasTexture.new()
		tex.atlas = FX_TEX
		tex.region = r
		frames.add_frame(&"slash", tex)
	_fx.sprite_frames = frames
	_fx.scale = Vector2(FX_SCALE, FX_SCALE)
	add_child(_fx)

## 判定盒与剑光只放在面朝的一侧：背后永远没有判定
func _apply_facing() -> void:
	# 宽 150、前缘伸到 143px（中心 = 143 - 150/2 = 68），覆盖停步距离 48 处玩家（原 170×100、前伸 175）
	cs.position = Vector2(68.0 if _facing_right else -68.0, -16)
	if _fx != null:
		_fx.position = Vector2(FX_OFFSET.x if _facing_right else -FX_OFFSET.x, FX_OFFSET.y)
		_fx.flip_h = not _facing_right

func _physics_process(delta: float) -> void:
	_t += delta
	# 判定窗口到点即关（不因剑光多播几帧而延长判定），剑光播完再销毁整个节点
	if _t >= lifetime and monitoring:
		monitoring = false
	if _t >= FX_TIME:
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
