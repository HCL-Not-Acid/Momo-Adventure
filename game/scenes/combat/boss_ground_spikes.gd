extends Area2D
## Boss 地刺：施放后从地面窜出的影刺（一次性范围伤害）。
## 视觉用 shadow/shadow-spikes 22 帧动画（136×64，14.29fps，末两帧空）：
## 地面裂开一道暗影 → 影刺逐根升起 → 顶端爆闪 → 消散。
## 时序：0.25s 鼓包预兆（不判定）→ 破土起判定 → 一次性命中 → 动画放完消散。

const FRAMES := preload("res://scenes/combat/shadow_spikes_frames.tres")
const ANIM := &"spikes"
const FRAME_COUNT := 22
const FRAME_MS := 70.0
const SPIKE_SCALE := 0.75            # 显示缩放：帧 136px → 约 100px 宽（刺体本身约 27px 宽、36px 高）
# 接地：图集每格 136×64，影刺内容只占格内 y≈14~62，纹理底边（64）以下是空的，
# 按纹理底边对齐会整株悬空 → 改为按内容底边对齐，把根部压到地面线下 2px。
const CONTENT_BOTTOM_Y := 62.0      # 内容底边所在纹理 y（满开帧）
const TEXTURE_CENTER_Y := 32.0      # 纹理中线（64/2）
const SPIKE_OFFSET_X := 28.0        # 刺体在格内偏左（刺 x≈22~58），右移让刺体对准节点原点
const GROUND_SINK := 2.0            # 根部再压进地面一点，确保贴地不悬空

var damage: int = 10
var forecast_time: float = 0.25     # 地面鼓包预兆时长（预兆期不判定，读招用）
var grow_time: float = 0.1          # 保留字段（动画自带生长，不再单独切帧）
var life_time: float = 0.95         # 破土后的存活时长（整段动画放完）
var hit_window: float = 0.45        # 破土后的判定窗口（碰到一次即算命中）
var variant: int = -1               # 兼容旧调用（影刺只有一种外形，忽略）
var ground_sink: float = GROUND_SINK
# 刺猬时间反伤来源：Boss 根节点；死亡后命中传 null
var damage_source: Node2D

var _t := 0.0
var _forecasting := true
var _hit: Array = []
var _cs: CollisionShape2D = null

@onready var anim: AnimatedSprite2D = $AnimatedSprite2D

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
	# 判定盒只罩住刺体（不含右侧拖尾的地面暗影）：宽 32、高 34，中心在地面以上 17px
	shape.size = Vector2(32.0, 34.0)
	_cs.shape = shape
	_cs.position = Vector2(0, -17)
	add_child(_cs)
	# 视觉：影刺根部贴地 —— 用「内容底边」而不是纹理底边对齐，
	# 底边落在地面线下 ground_sink（=2px），既不悬空也不整株埋进地里
	anim.sprite_frames = FRAMES
	anim.scale = Vector2(SPIKE_SCALE, SPIKE_SCALE)
	anim.offset = Vector2(SPIKE_OFFSET_X, -(CONTENT_BOTTOM_Y - TEXTURE_CENTER_Y) + ground_sink / SPIKE_SCALE)
	# 帧表 22 帧 / 14.29fps（≈1.54s），压缩到 life_time 内播完
	var frames_dur := float(FRAMES.get_frame_count(ANIM)) / FRAMES.get_animation_speed(ANIM)
	anim.speed_scale = frames_dur / maxf(life_time, 0.01)
	# 预兆期：停在第 0 帧（地面刚裂开一道影子），压暗半透明，不判定、不伤人
	monitoring = false
	anim.play(ANIM)
	anim.pause()
	anim.frame = 0
	anim.modulate = Color(1.0, 0.85, 0.85, 0.7)
	body_entered.connect(_try_hit)

func _physics_process(delta: float) -> void:
	_t += delta
	# 鼓包预兆：0.25s 后破土，此刻起结算
	if _forecasting:
		if _t >= forecast_time:
			_forecasting = false
			monitoring = true
			anim.modulate = Color.WHITE
			anim.play(ANIM)   # 恢复播放：暗影裂开→影刺升起→爆闪→消散
			for body in get_overlapping_bodies():
				_try_hit(body)
		return
	# 判定窗口结束后关掉监听（剩余动画只作表现，伤害时机与原设计一致）
	if _t >= forecast_time + hit_window and monitoring:
		monitoring = false
	# 破土后整段动画放完再销毁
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
