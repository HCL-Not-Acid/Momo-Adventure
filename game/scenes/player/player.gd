extends CharacterBody2D
## Reusable Momo controller. The preview room owns the scenery and contact damage.

signal health_changed(current: int, maximum: int)
signal stamina_changed(current: int, maximum: int)
signal stamina_insufficient(required: int, maximum: int)
signal notice_requested(message: String)
signal died
signal death_animation_finished
signal inventory_changed(coins: int, xp: int, potions_used: int)
signal level_changed(level: int, xp: int, xp_required: int)
signal rainbow_effect_acquired(effect: StringName)
## 地形侧监听这两个信号，负责放行和在玩家离开碰撞体后恢复碰撞。
signal vine_passage_requested(player: CharacterBody2D, platform: Node2D, shape_index: int, vine_x: float, platform_top_y: float)
signal vine_passage_ended(player: CharacterBody2D, platform: Node2D)

## 玩家等级与成长（见人物设定表“等级与成长”）
const CoopMotion := preload("res://scenes/player/coop_motion.gd")
const PickupInteraction := preload("res://scenes/player/pickup_interaction.gd")
const JumpPuff := preload("res://scenes/player/jump_puff.gd")
const LAND_DUST_TEXTURE := preload("res://assets/sprites/player/player_land_dust.png")
const LAND_DUST_MIN_SPEED := 100.0
const RUN_STEP_INTERVAL := 0.34       # 普通跑步脚步声间隔
const RUN_DASH_STEP_INTERVAL := 0.16  # 平地冲刺时的高频脚步声间隔
const PickupFeedback := preload("res://scenes/ui/pickup_feedback.gd")
const MAX_LEVEL := 5
const LEVEL_XP_REQUIRED: Array[int] = [60, 120, 200, 300]  # 1→2、2→3、3→4、4→5
const ATTACK_PER_LEVEL := 2
const MAX_HEALTH_PER_LEVEL := 15
const MAX_STAMINA := 100
const STAMINA_REGEN_AMOUNT := 10
const STAMINA_REGEN_INTERVAL := 5.0
const HEDGEHOG_DURATION := 20.0
const GIANT_DURATION := 20.0
const GUARD_DURATION := 20.0
const RAINBOW_SHIELD_DURATION := 20.0
const HURT_FLASH_DURATION := 0.10
const ATTACK_BUFFER_TIME := 0.10
const ATTACK_COMBO_WINDOW := 0.70
const THIRD_HIT_PAUSE := 0.05
const ATTACK_SPARK_SCALES := [0.48, 0.67, 0.92]
const ATTACK_HIT_PITCHES := [1.12, 1.0, 0.85]
const ATTACK_HIT_VOLUMES := [-9.0, -6.0, -3.0]
const RainbowShieldBarrier := preload("res://scenes/player/rainbow_shield_barrier.gd")
const GIANT_SCALE := 2.0
const GIANT_WAVE_SCENE := preload("res://scenes/player/giant_stomp_wave.tscn")
const MossClimbVine := preload("res://scenes/pets/moss_climb_vine.gd")
const VINE_ALIGN_SPEED := 72.0
const VINE_PASSAGE_ALIGN_TOLERANCE := 6.0
const VINE_PASSAGE_VERTICAL_MARGIN := 4.0
const BODY_FEET_OFFSET := 20.0
const SKILL_ONE_COST := 30
const COOP_CAMERA_FOLLOW_RATE := 2.5
const COOP_VERTICAL_VIEW_MARGIN := 120.0

@export var move_speed := 180.0
@export var jump_speed := -380.0
@export var second_jump_speed_multiplier := 300.0 / 380.0
@export var gravity := 980.0
@export var max_fall_speed := 600.0
@export var climb_speed := 120.0
@export var max_health := 120
@export var visual_scale_multiplier := 1.0
@export var attack_damage := 10
@export var attack_interval := 0.35
@export var dash_distance := 112.0
@export var dash_duration := 0.35
@export var air_dash_duration := 0.38
@export var air_dash_gravity_ratio := 0.4
@export var dash_snap_length := 8.0
@export var dash_cooldown := 1.0
@export var hurt_invulnerability := 0.8

## 空中冲刺速度曲线：短暂加速、匀速巡航、末尾减速；按面积归一化以保持总距离接近 dash_distance。
const AIR_DASH_ACCEL_END := 0.20
const AIR_DASH_DECEL_START := 0.65
const AIR_DASH_START_FACTOR := 0.35
const AIR_DASH_END_FACTOR := 0.20
const AIR_DASH_CURVE_AREA := (
	AIR_DASH_ACCEL_END * (AIR_DASH_START_FACTOR + 1.0) * 0.5
	+ (AIR_DASH_DECEL_START - AIR_DASH_ACCEL_END)
	+ (1.0 - AIR_DASH_DECEL_START) * (1.0 + AIR_DASH_END_FACTOR) * 0.5
)

## 四格均为 256×256，鞋底统一在 y=224。
const DASH_BOOT_OFFSET := 224.0 - 128.0
## 玩家根节点到脚底的距离（碰撞体高 40，根节点居中）；略大一点让尘土贴地不悬空
const FEET_OFFSET := 21.5
## 新版旋风斩精灵表的8帧内容底边（播放顺序与 WhirlwindSprite 的 SpriteFrames 一致）。
const CLEAN_WHIRLWIND_FRAME_BOTTOMS: Array[float] = [457.0, 460.0, 453.0, 461.0, 457.0, 446.0, 454.0, 448.0]
const CLEAN_WHIRLWIND_FRAME_CANVAS_CENTER_Y := 260.0
const CLEAN_WHIRLWIND_VISUAL_SCALE := 0.14
const SKILL_ONE_RANGE := 105.0
const DEATH_FRAME_BOTTOMS: Array[float] = [577.0, 577.0, 577.0, 577.0, 577.0, 578.0]
const DEATH_FRAME_CONTENT_CENTERS_X: Array[float] = [180.5, 182.0, 181.5, 173.5, 184.0, 186.5]
const DEATH_FRAME_CANVAS_CENTERS_X: Array[float] = [184.0, 170.5, 175.0, 170.0, 184.0, 194.0]
const DEATH_VISUAL_SCALE := 0.14 # 放大死亡姿态；素材各帧的实际接地点统一在 y=577
const SWORD_SLASH_TEXTURE := preload("res://assets/sprites/player/sword_slash_effect.png")
const UPGRADE_TEXTURE := preload("res://assets/sprites/player/upgrade.png")
const UPGRADE_FRAME_RECTS: Array[Rect2] = [
	Rect2(0, 0, 515, 740),
	Rect2(515, 0, 538, 740),
	Rect2(1053, 0, 523, 740),
	Rect2(1576, 0, 550, 740),
]
const UPGRADE_FRAME_DURATION := 0.13

@onready var giant_visual_root: Node2D = $GiantVisualRoot
@onready var whirlwind_guard: Node2D = $WhirlwindGuard
@onready var shield_visual: AnimatedSprite2D = $GiantVisualRoot/RainbowShieldAura
@onready var shield_barrier: RainbowShieldBarrier = $GiantVisualRoot/RainbowShieldAura/Barrier
@onready var body_visual: AnimatedSprite2D = $GiantVisualRoot/Sprite2D
@onready var _hurt_flash_material: ShaderMaterial = body_visual.material as ShaderMaterial
@onready var whirlwind_visual: AnimatedSprite2D = $GiantVisualRoot/WhirlwindSprite
@onready var whirlwind_slash_visual: AnimatedSprite2D = $WhirlwindSpriteSlash
@onready var attack_area: Area2D = $AttackArea
@onready var attack_shape: CollisionShape2D = $AttackArea/CollisionShape2D
@onready var climb_detector: Area2D = $ClimbDetector
@onready var pet_manager: Node2D = $PetManager
var slash_visual: Sprite2D
const EMBER_SLASH := preload("res://assets/sprites/player/fox_dash_ember_slash_v2.png")
const EMBER_HIT := preload("res://assets/sprites/player/fox_dash_ember_hit.png")
const EMBER_BONUS := 8
var _trail_speed_left := 0.0
const MAX_EMBER_CHARGES := 3
var _ember_charges := 0
var _swing_released := false
var _ember_swing := false
var _ember_marker: Node2D
var _fox_ember_marker: Node2D
var _impact_frames: SpriteFrames
var upgrade_visual: Sprite2D
var upgrade_frame_textures: Array[Texture2D] = []
var upgrade_effect_remaining := 0.0
var upgrade_frame_timer := 0.0
var upgrade_frame_index := 0

var health: int
var hedgehog_time_remaining := 0.0
var giant_time_remaining := 0.0
var guard_time_remaining := 0.0
var shield_time_remaining := 0.0
var _shield_flash_remaining := 0.0
var _stomp_armed := false
var _run_step_timer := 0.0
var _has_stood_on_floor := false
var stamina := MAX_STAMINA
var stamina_regen_elapsed := 0.0
var skill_one_active := false
var _whirlwind_hit_ids: Dictionary = {}
var _whirlwind_hit_shape := CircleShape2D.new()
var coins := 0
var xp := 0
var potions_used := 0
var level := 1
var facing := 1
var jumps_used := 0
var is_climbing_ladder := false
var _climbing_vine: MossClimbVine
var _vine_passage_platform: Node2D
var attack_cooldown_remaining := 0.0
var empty_swing_lock_remaining := 0.0
var is_attacking := false
var attacked_target_ids: Dictionary = {}
var _attack_buffer_left := 0.0
var _combo_window_left := 0.0
var _combo_step := 0
var _attack_hit_pause_left := 0.0
var hurt_invulnerability_remaining := 0.0
var hurt_animation_remaining := 0.0
var _hurt_flash_remaining := 0.0
var dash_remaining := 0.0
var _dash_started_in_air := false
var _air_dash_used := false
var _air_dash_ghost_delay := 0.0
var _air_dash_ghost_material: ShaderMaterial
var dash_cooldown_remaining := 0.0
var dash_end_lag_remaining := 0.0
var dash_direction := 1
var dead := false
var _coop_camera_offset_y := NAN
## 由外部场景独占相机驱动时设为 true：本脚本不再抢相机（玩家1/2 距离约束仍生效）。
## 集成测试场景 forest_player_enemy_test 会开启它，用自己的相机逻辑（地形1:1跟随/跳跃30%）。
@export var external_camera_control := false


func _ready() -> void:
	_whirlwind_hit_shape.radius = SKILL_ONE_RANGE
	add_to_group("players")
	health = max_health
	body_visual.animation_finished.connect(_on_sprite_animation_finished)
	body_visual.frame_changed.connect(_on_sprite_frame_changed)
	whirlwind_visual.animation_finished.connect(_on_whirlwind_animation_finished)
	whirlwind_visual.frame_changed.connect(_on_whirlwind_frame_changed)
	whirlwind_visual.stop()
	whirlwind_visual.frame = 0
	whirlwind_visual.visible = false
	whirlwind_slash_visual.stop()
	whirlwind_slash_visual.frame = 0
	whirlwind_slash_visual.visible = false
	shield_visual.stop()
	shield_visual.visible = false
	shield_barrier.projectile_blocked.connect(_on_shield_projectile_blocked)
	# 护罩留足所有动作的空间；测试场景的额外人物倍率也同步应用。
	shield_visual.scale *= visual_scale_multiplier
	shield_visual.position = Vector2(shield_visual.position.x * visual_scale_multiplier,
		FEET_OFFSET + (shield_visual.position.y - FEET_OFFSET) * visual_scale_multiplier)
	slash_visual = Sprite2D.new()
	slash_visual.name = "SwordSlashEffect"
	slash_visual.texture = SWORD_SLASH_TEXTURE
	slash_visual.centered = true
	slash_visual.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	slash_visual.visible = false
	add_child(slash_visual)
	_impact_frames = _ember_frames(EMBER_HIT)
	_ember_marker = _make_ember_marker(self, -56.0)
	upgrade_visual = Sprite2D.new()
	upgrade_visual.name = "UpgradeEffect"
	upgrade_visual.centered = true
	upgrade_visual.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	upgrade_visual.visible = false
	upgrade_visual.z_index = 2
	giant_visual_root.add_child(upgrade_visual)
	for frame_rect in UPGRADE_FRAME_RECTS:
		var atlas_frame := AtlasTexture.new()
		atlas_frame.atlas = UPGRADE_TEXTURE
		atlas_frame.region = frame_rect
		upgrade_frame_textures.append(atlas_frame)
	_update_attack_position()
	body_visual.play("idle")
	health_changed.emit(health, max_health)
	stamina_changed.emit(stamina, MAX_STAMINA)
	inventory_changed.emit(coins, xp, potions_used)
	level_changed.emit(level, xp, _xp_required())


func _physics_process(delta: float) -> void:
	if _hurt_flash_remaining > 0.0:
		_hurt_flash_remaining = maxf(0.0, _hurt_flash_remaining - delta)
		_hurt_flash_material.set_shader_parameter("flash", _hurt_flash_remaining / HURT_FLASH_DURATION)
	if dead:
		velocity = Vector2.ZERO
		return
	hedgehog_time_remaining = maxf(0.0, hedgehog_time_remaining - delta)
	giant_time_remaining = maxf(0.0, giant_time_remaining - delta)
	guard_time_remaining = maxf(0.0, guard_time_remaining - delta)
	shield_time_remaining = maxf(0.0, shield_time_remaining - delta)
	_update_shield_visual(delta)
	whirlwind_guard.modulate.a = lerpf(0.48, 1.0, clampf(guard_time_remaining / 3.0, 0.0, 1.0))
	if guard_time_remaining <= 0.0:
		whirlwind_guard.call("set_active", false)
	_update_giant_visual()
	_update_upgrade_effect(delta)
	_update_stamina(delta)
	attack_cooldown_remaining = maxf(0.0, attack_cooldown_remaining - delta)
	empty_swing_lock_remaining = maxf(0.0, empty_swing_lock_remaining - delta)
	_attack_buffer_left = maxf(0.0, _attack_buffer_left - delta)
	_combo_window_left = maxf(0.0, _combo_window_left - delta)
	if _attack_hit_pause_left > 0.0:
		_attack_hit_pause_left = maxf(0.0, _attack_hit_pause_left - delta)
		if is_zero_approx(_attack_hit_pause_left) and is_attacking:
			body_visual.play("attack")
	hurt_invulnerability_remaining = maxf(0.0, hurt_invulnerability_remaining - delta)
	hurt_animation_remaining = maxf(0.0, hurt_animation_remaining - delta)
	dash_cooldown_remaining = maxf(0.0, dash_cooldown_remaining - delta)
	dash_end_lag_remaining = maxf(0.0, dash_end_lag_remaining - delta)

	_trail_speed_left = maxf(0.0, _trail_speed_left - delta)
	var run_speed := move_speed * (1.25 if _trail_speed_left > 0.0 else 1.0)
	var horizontal := Input.get_axis("move_left", "move_right")
	if skill_one_active:
		horizontal = 0.0
	var controlled_pet := pet_manager.get("active_pet") as Node2D
	if not is_zero_approx(horizontal):
		facing = 1 if horizontal > 0.0 else -1
		body_visual.flip_h = facing < 0
	_update_attack_position()

	var climb_axis := Input.get_axis("climb_up", "climb_down")
	if is_instance_valid(controlled_pet) and not is_zero_approx(climb_axis):
		if _would_vertical_action_exceed_coop_gap(controlled_pet, climb_axis * climb_speed, delta):
			climb_axis = 0.0
	_update_climb_state(controlled_pet, horizontal, climb_axis)
	var moving_in_dash := dash_remaining > 0.0
	if moving_in_dash:
		player_dash_step(delta, horizontal)
	elif dash_end_lag_remaining > 0.0:
		velocity.x = 0.0
		_apply_gravity(delta)
	elif is_climbing_ladder:
		velocity.x = 0.0
		velocity.y = climb_axis * climb_speed
		if is_instance_valid(_climbing_vine):
			var horizontal_gap := _climbing_vine.global_position.x - global_position.x
			velocity.x = clampf(horizontal_gap / delta, -VINE_ALIGN_SPEED, VINE_ALIGN_SPEED)
			if velocity.y < 0.0:
				var top_y := _climbing_vine.get_climb_top_y(BODY_FEET_OFFSET)
				velocity.y = maxf(velocity.y, minf(0.0, (top_y - global_position.y) / delta))
	else:
		velocity.x = horizontal * run_speed
		_apply_gravity(delta)

	if is_on_floor():
		jumps_used = 0
	if Input.is_action_just_pressed("jump") and not $BuffIntroCard.consumed_jump() and jumps_used < 2 and not is_climbing_ladder and dash_remaining <= 0.0 and not skill_one_active:
		var next_jump_speed := jump_speed if jumps_used == 0 else jump_speed * second_jump_speed_multiplier
		var jump_would_split := is_instance_valid(controlled_pet) and _would_jump_exceed_coop_gap(controlled_pet, next_jump_speed, gravity)
		if not jump_would_split:
			velocity.y = next_jump_speed
			jumps_used += 1
			SfxManager.play("player_jump", global_position, 1.15 if jumps_used == 2 else 1.0, 11.0)
			if jumps_used == 2:
				JumpPuff.spawn(self, Vector2.DOWN * BODY_FEET_OFFSET, Color("fff3cf"))

	if Input.is_action_just_pressed("interact"):
		_try_pickup_nearby()
		if get_tree().paused:
			return
	if Input.is_action_just_pressed("player_skill_one"):
		_try_use_skill_one()

	if Input.is_action_just_pressed("dash") and not moving_in_dash:
		_try_start_dash(horizontal)
		moving_in_dash = dash_remaining > 0.0
		if moving_in_dash:
			player_dash_step(delta, horizontal)
	_update_attack_input()
	_update_attack()
	# 只有玩家确实站过地面、离开地面后才准备踩踏，出生落地不触发。
	if is_on_floor():
		_has_stood_on_floor = true
	if is_climbing_ladder:
		_stomp_armed = false
	elif _has_stood_on_floor and (not is_on_floor() or velocity.y < 0.0):
		_stomp_armed = true
	var was_on_floor := is_on_floor()
	var landing_speed := velocity.y
	var falling_before_move := landing_speed > 0.0
	_update_vine_passage(delta)
	velocity.x = CoopMotion.limit_x(self, controlled_pet, velocity.x, delta)
	var normal_snap := floor_snap_length
	if moving_in_dash and is_on_floor() and velocity.y >= 0.0:
		floor_snap_length = maxf(normal_snap, dash_snap_length)
	move_and_slide()
	floor_snap_length = normal_snap
	if is_on_floor():
		_air_dash_used = false
	if moving_in_dash and is_on_wall() and get_wall_normal().x * dash_direction < 0.0:
		dash_remaining = 0.0
		dash_end_lag_remaining = 0.1
		velocity.x = 0.0
	if skill_one_active and whirlwind_slash_visual.is_playing():
		_update_whirlwind_hits()
	if climb_axis < 0.0 and is_climbing_ladder and is_instance_valid(_climbing_vine):
		if _climbing_vine.reaches_platform() and global_position.y <= _climbing_vine.get_climb_top_y(BODY_FEET_OFFSET) + 0.1:
			is_climbing_ladder = false
			pet_manager.complete_cooperation("moss")
			_climbing_vine = null
			velocity.y = 0.0
			_end_vine_passage()
	if is_on_floor():
		if _stomp_armed and falling_before_move and giant_time_remaining > 0.0 and not is_climbing_ladder:
			_spawn_giant_stomp()
		elif (_has_stood_on_floor and not was_on_floor and not is_climbing_ladder
				and giant_time_remaining <= 0.0 and landing_speed >= LAND_DUST_MIN_SPEED):
			_spawn_landing_dust(landing_speed)
		_stomp_armed = false
		_has_stood_on_floor = true
	_update_coop_camera(delta)
	_update_locomotion_animation(horizontal)
	if moving_in_dash and _dash_started_in_air and not is_on_floor() and dash_remaining > 0.0:
		_update_air_dash_afterimage(delta)
	# 跑步脚步声按固定间隔触发：平地冲刺时用更密的节奏，空中冲刺仍用 player_dash
	var dashing_on_ground := dash_remaining > 0.0 and is_on_floor() and not _dash_started_in_air
	if (not dead and is_on_floor() and not is_climbing_ladder
			and (not is_zero_approx(horizontal) or dashing_on_ground)
			and giant_time_remaining <= 0.0 and dash_end_lag_remaining <= 0.0
			and not is_attacking and not skill_one_active and hurt_animation_remaining <= 0.0
			and (dashing_on_ground or dash_remaining <= 0.0)):
		_run_step_timer -= delta
		if _run_step_timer <= 0.0:
			if dashing_on_ground:
				SfxManager.play("player_run_step", global_position, randf_range(1.02, 1.10), -19.0)
				_run_step_timer = RUN_DASH_STEP_INTERVAL
			else:
				SfxManager.play("player_run_step", global_position, randf_range(0.94, 1.06), -20.0)
				_run_step_timer = RUN_STEP_INTERVAL
	else:
		_run_step_timer = minf(_run_step_timer, 0.08)


func _exit_tree() -> void:
	_end_vine_passage()


func _update_vine_passage(delta: float) -> void:
	if not is_climbing_ladder or not is_instance_valid(_climbing_vine) or not _climbing_vine.reaches_platform():
		_end_vine_passage()
		return
	var vine := _climbing_vine
	var head_y := global_position.y - BODY_FEET_OFFSET
	if is_instance_valid(_vine_passage_platform):
		if _vine_passage_platform != vine.platform_body:
			_end_vine_passage()
		else:
			# 下穿时等头部也离开台底，恢复碰撞才不会夹住角色。
			if velocity.y > 0.0 and head_y > vine.platform_bottom_y + VINE_PASSAGE_VERTICAL_MARGIN:
				_end_vine_passage()
			return

	if is_zero_approx(velocity.y) or absf(global_position.x - vine.global_position.x) > VINE_PASSAGE_ALIGN_TOLERANCE:
		return
	if velocity.y > 0.0:
		if not is_on_floor() or not vine.can_descend_from_platform(global_position, BODY_FEET_OFFSET):
			return
	else:
		if head_y + velocity.y * delta > vine.platform_bottom_y + VINE_PASSAGE_VERTICAL_MARGIN:
			return
		if global_position.y + BODY_FEET_OFFSET <= vine.platform_top_y:
			return

	vine.lock_platform_contact()
	_vine_passage_platform = vine.platform_body
	vine_passage_requested.emit(self, vine.platform_body, vine.platform_shape_index,
		vine.global_position.x, vine.platform_top_y)


func _end_vine_passage() -> void:
	var platform := _vine_passage_platform
	_vine_passage_platform = null
	if is_instance_valid(platform):
		vine_passage_ended.emit(self, platform)


func _update_climb_state(controlled_pet: Node2D, horizontal: float, climb_axis: float) -> void:
	var available_vine: MossClimbVine
	if is_instance_valid(controlled_pet) and controlled_pet.has_method("get_climb_vine"):
		available_vine = controlled_pet.call("get_climb_vine") as MossClimbVine
	var moving_sideways := not is_zero_approx(horizontal)
	if is_instance_valid(_climbing_vine):
		if is_climbing_ladder and available_vine == _climbing_vine and not moving_sideways \
				and _climbing_vine.can_hold_at(global_position, BODY_FEET_OFFSET):
			return
		if is_climbing_ladder:
			velocity.y = maxf(velocity.y, 0.0)
		_climbing_vine = null
		is_climbing_ladder = false

	var overlaps_ladder := climb_detector.has_overlapping_areas()
	if is_climbing_ladder:
		is_climbing_ladder = overlaps_ladder and not moving_sideways
		return
	if moving_sideways or is_zero_approx(climb_axis):
		return
	if overlaps_ladder:
		is_climbing_ladder = true
	elif dash_remaining <= 0.0 and dash_end_lag_remaining <= 0.0 and not skill_one_active:
		if is_instance_valid(available_vine) and available_vine.can_grab_at(global_position, BODY_FEET_OFFSET, climb_axis):
			_climbing_vine = available_vine
			is_climbing_ladder = true


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y = minf(velocity.y + gravity * delta, max_fall_speed)


func _update_giant_visual() -> void:
	var factor := GIANT_SCALE if giant_time_remaining > 0.0 and not dead else 1.0
	_ember_marker.position.y = FEET_OFFSET - (56.0 + FEET_OFFSET) * factor
	giant_visual_root.scale = Vector2.ONE * factor
	giant_visual_root.position.y = FEET_OFFSET * (1.0 - factor)


func _activate_rainbow_effect(effect: StringName) -> void:
	if effect == &"rainbow_shield":
		shield_time_remaining = RAINBOW_SHIELD_DURATION
		if not shield_visual.is_playing():
			shield_visual.play("rainbow_shield")
		_update_shield_visual(0.0)
		notice_requested.emit("获得彩虹护盾：20秒内推开怪物、挡下弹体并免伤")
	elif effect == &"whirlwind_guard":
		guard_time_remaining = GUARD_DURATION
		whirlwind_guard.call("set_active", true)
		notice_requested.emit("获得旋风护卫：20秒两把光剑自动环绕攻击，每次6伤害")
	elif effect == &"giant_stomp":
		giant_time_remaining = GIANT_DURATION
		_update_giant_visual()
		notice_requested.emit("获得巨人踩踏：20秒人物放大2倍，每走一步及跳跃/跳下落地均产生15伤害冲击波")
	else:
		hedgehog_time_remaining = HEDGEHOG_DURATION
		notice_requested.emit("获得刺猬时间：20秒免伤与等额反伤；再次获得刷新时间")
	rainbow_effect_acquired.emit(effect)


func _update_shield_visual(delta: float) -> void:
	_shield_flash_remaining = maxf(0.0, _shield_flash_remaining - delta)
	if shield_time_remaining <= 0.0 or dead:
		shield_visual.visible = false
		shield_visual.stop()
		_shield_flash_remaining = 0.0
		return
	shield_visual.visible = true
	var opacity := 1.0
	if shield_time_remaining <= 3.0:
		opacity *= 0.55 + 0.45 * absf(sin(shield_time_remaining * 10.0))
	(shield_visual.material as ShaderMaterial).set_shader_parameter("hit_flash", clampf(_shield_flash_remaining / 0.15, 0.0, 1.0))
	if shield_time_remaining <= 3.0:
		opacity *= 0.86 + 0.14 * cos(TAU * shield_time_remaining * 2.0)
	shield_visual.modulate.a = opacity


func _on_shield_projectile_blocked() -> void:
	_shield_flash_remaining = 0.15
	_update_shield_visual(0.0)
	SfxManager.play("player_block", global_position, 1.0, -8.0)


func _spawn_landing_dust(landing_speed: float) -> void:
	var impact := clampf(inverse_lerp(LAND_DUST_MIN_SPEED, 520.0, landing_speed), 0.0, 1.0)
	SfxManager.play("player_land", global_position, 1.0, lerpf(-10.0, -4.0, impact))
	var dust := Sprite2D.new()
	dust.name = "LandingDust"
	dust.texture = LAND_DUST_TEXTURE
	dust.hframes = 4
	dust.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# 每帧中心在 (32, 32)，落地基线在 y=48。
	dust.offset.y = -16.0
	var dust_scale := lerpf(0.78, 1.15, impact)
	dust.scale = Vector2.ONE * dust_scale
	dust.z_index = z_index
	var world := get_parent()
	world.add_child(dust, true)
	world.move_child(dust, get_index())
	dust.global_position = global_position + Vector2.DOWN * BODY_FEET_OFFSET
	var animation := dust.create_tween()
	for next_frame in range(1, 4):
		animation.tween_interval(0.05)
		animation.tween_property(dust, "frame", next_frame, 0.0)
	animation.tween_interval(0.05)
	animation.tween_callback(dust.queue_free)


func _spawn_giant_stomp() -> void:
	var wave := GIANT_WAVE_SCENE.instantiate() as Node2D
	wave.set("terrain_mask", collision_mask & ~(1 << 4))
	wave.set("source_player", self)
	get_parent().add_child(wave)
	wave.global_position = global_position + Vector2(0.0, FEET_OFFSET)


func _update_coop_camera(delta: float) -> void:
	if external_camera_control:
		return # 外部场景独占相机驱动，避免两套逻辑拉扯同一台相机
	if not is_instance_valid(pet_manager):
		return
	var controlled_pet := pet_manager.get("active_pet") as Node2D
	var active_camera := get_viewport().get_camera_2d()
	if active_camera == null:
		return
	var partner := global_position
	if is_instance_valid(controlled_pet):
		partner = controlled_pet.global_position
	elif pet_manager.is_hatching():
		partner = pet_manager.hatch_camera_target()
	else:
		return
	if is_nan(_coop_camera_offset_y):
		_coop_camera_offset_y = active_camera.global_position.y - global_position.y
	var target_x := (global_position.x + partner.x) * 0.5
	var target_y := (global_position.y + partner.y) * 0.5 + _coop_camera_offset_y
	var camera_blend := 1.0 - exp(-COOP_CAMERA_FOLLOW_RATE * delta)
	active_camera.global_position = Vector2(
		lerpf(active_camera.global_position.x, target_x, camera_blend),
		lerpf(active_camera.global_position.y, target_y, camera_blend)
	)


func _would_vertical_action_exceed_coop_gap(partner: Node2D, vertical_speed: float, delta: float) -> bool:
	if not is_instance_valid(partner) or delta <= 0.0:
		return false
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return false
	var visible_height := get_viewport_rect().size.y / maxf(absf(camera.zoom.y), 0.001)
	var max_gap := maxf(120.0, visible_height - COOP_VERTICAL_VIEW_MARGIN)
	var partner_speed_y := (partner as CharacterBody2D).velocity.y if partner is CharacterBody2D else 0.0
	var gap := global_position.y - partner.global_position.y
	var next_gap := gap + (vertical_speed - partner_speed_y) * delta
	return absf(next_gap) > max_gap and absf(next_gap) > absf(gap)


func _would_jump_exceed_coop_gap(partner: Node2D, jump_velocity: float, gravity_value: float) -> bool:
	if not is_instance_valid(partner):
		return false
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return false
	var visible_height := get_viewport_rect().size.y / maxf(absf(camera.zoom.y), 0.001)
	var max_gap := maxf(120.0, visible_height - COOP_VERTICAL_VIEW_MARGIN)
	var gap := global_position.y - partner.global_position.y
	if gap >= 0.0:
		return false # 向上跳会缩短或维持距离。
	var jump_height := pow(absf(jump_velocity), 2.0) / (2.0 * maxf(gravity_value, 0.001))
	return absf(gap) + jump_height > max_gap


func _update_stamina(delta: float) -> void:
	if stamina >= MAX_STAMINA:
		return
	stamina_regen_elapsed += delta
	while stamina < MAX_STAMINA and stamina_regen_elapsed >= STAMINA_REGEN_INTERVAL:
		stamina_regen_elapsed -= STAMINA_REGEN_INTERVAL
		_set_stamina(stamina + STAMINA_REGEN_AMOUNT)


func get_stamina_recovery_progress() -> float:
	return stamina_regen_elapsed / STAMINA_REGEN_INTERVAL if not dead and stamina < MAX_STAMINA else 0.0


func _set_stamina(value: int) -> void:
	var next_value := clampi(value, 0, MAX_STAMINA)
	if stamina == next_value:
		return
	stamina = next_value
	if stamina == MAX_STAMINA:
		stamina_regen_elapsed = 0.0
	stamina_changed.emit(stamina, MAX_STAMINA)


func _try_use_skill_one() -> void:
	if dead or skill_one_active or is_attacking or hurt_animation_remaining > 0.0 or is_climbing_ladder or dash_remaining > 0.0 or dash_end_lag_remaining > 0.0:
		return
	if stamina < SKILL_ONE_COST:
		stamina_insufficient.emit(SKILL_ONE_COST, MAX_STAMINA)
		return
	_set_stamina(stamina - SKILL_ONE_COST)
	_reset_attack_combo()
	skill_one_active = true
	_whirlwind_hit_ids.clear()
	velocity.x = 0.0
	body_visual.visible = false
	whirlwind_visual.visible = true
	whirlwind_visual.flip_h = facing < 0
	whirlwind_visual.frame = 0
	whirlwind_visual.play("whirlwind")
	_update_clean_whirlwind_frame_position()
	whirlwind_slash_visual.visible = true
	whirlwind_slash_visual.flip_h = facing < 0
	whirlwind_slash_visual.frame = 0
	whirlwind_slash_visual.play("spin-slash")
	SfxManager.play("player_spin", global_position, 1.0, -3.0)


func _update_whirlwind_hits() -> void:
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _whirlwind_hit_shape
	query.transform = Transform2D(0.0, global_position)
	query.collision_mask = attack_area.collision_mask
	query.collide_with_areas = true
	query.collide_with_bodies = false
	for hit in get_world_2d().direct_space_state.intersect_shape(query, 64):
		var hurtbox := hit["collider"] as Area2D
		if not is_instance_valid(hurtbox):
			continue
		var enemy := hurtbox.get_parent() as Node2D
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			continue
		if not enemy.is_in_group("attack_targets") or not enemy.has_method("take_damage"):
			continue
		var target_id := enemy.get_instance_id()
		if _whirlwind_hit_ids.has(target_id) or _is_defeated(enemy) or _is_attack_blocked(enemy):
			continue
		_whirlwind_hit_ids[target_id] = true
		_show_hit_sparks(hurtbox.global_position, 0.65)
		enemy.call("take_damage", 20)
		_apply_skill_knockback(enemy, 24.0)
		if not skill_one_active:
			break


func _apply_skill_knockback(enemy: Node2D, force: float) -> void:
	if enemy is CharacterBody2D:
		(enemy as CharacterBody2D).velocity.x = signf(enemy.global_position.x - global_position.x) * force


func _try_start_dash(horizontal: float) -> void:
	if dead or hurt_animation_remaining > 0.0 or skill_one_active or dash_cooldown_remaining > 0.0:
		return
	_dash_started_in_air = not is_on_floor() or velocity.y < 0.0
	if _dash_started_in_air and _air_dash_used:
		return
	if _dash_started_in_air:
		_air_dash_used = true
		_air_dash_ghost_delay = 0.0
		velocity.y = 0.0
	dash_direction = (1 if horizontal > 0.0 else -1) if not is_zero_approx(horizontal) else facing
	dash_remaining = air_dash_duration if _dash_started_in_air else dash_duration
	dash_cooldown_remaining = dash_cooldown
	_reset_attack_combo()
	_cancel_attack()
	attack_area.monitoring = false
	is_climbing_ladder = false
	if _dash_started_in_air:
		SfxManager.play("player_dash", global_position, 1.0, -4.0)
	else:
		# 平地冲刺用密集的高频跑步声起手，后续由 _physics_process 的冲刺节奏接上
		SfxManager.play("player_run_step", global_position, randf_range(1.02, 1.10), -19.0)
		_run_step_timer = RUN_DASH_STEP_INTERVAL


func _update_air_dash_afterimage(delta: float) -> void:
	_air_dash_ghost_delay -= delta
	if _air_dash_ghost_delay > 0.0 or absf(get_position_delta().x) < 0.5:
		return
	_air_dash_ghost_delay = 0.09
	if _air_dash_ghost_material == null:
		_air_dash_ghost_material = ShaderMaterial.new()
		_air_dash_ghost_material.shader = _hurt_flash_material.shader
		_air_dash_ghost_material.set_shader_parameter("flash", 0.68)
	var ghost := Sprite2D.new()
	ghost.name = "AirDashAfterimage"
	ghost.texture = body_visual.sprite_frames.get_frame_texture(body_visual.animation, body_visual.frame)
	ghost.centered = body_visual.centered
	ghost.offset = body_visual.offset
	ghost.flip_h = body_visual.flip_h
	ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ghost.z_index = z_index
	ghost.material = _air_dash_ghost_material
	ghost.modulate = Color(0.45, 0.9, 1.0, 0.64)
	# 与主角共用绘制层，避免地图背景盖住残影。
	var world := get_parent()
	world.add_child(ghost, true)
	world.move_child(ghost, get_index())
	ghost.global_transform = body_visual.global_transform
	var fade := ghost.create_tween()
	fade.tween_property(ghost, "modulate:a", 0.0, 0.24).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	fade.tween_callback(ghost.queue_free)


func player_dash_step(delta: float, horizontal: float) -> void:
	var duration := air_dash_duration if _dash_started_in_air else dash_duration
	var previous_remaining := dash_remaining
	var step := minf(previous_remaining, delta)
	dash_remaining = maxf(0.0, previous_remaining - delta)
	# 冲刺中按住反方向键立即掉头，冲刺总时长不变
	if not is_zero_approx(horizontal):
		dash_direction = 1 if horizontal > 0.0 else -1
	var speed := dash_distance / duration
	if _dash_started_in_air:
		var elapsed := duration - previous_remaining
		var mid_progress := clampf((elapsed + step * 0.5) / duration, 0.0, 1.0)
		speed = dash_distance / (duration * AIR_DASH_CURVE_AREA) * _get_air_dash_speed_factor(mid_progress)
	velocity.x = dash_direction * speed * (step / delta)
	if is_on_floor():
		velocity.y = 0.0
	else:
		var ratio := air_dash_gravity_ratio if _dash_started_in_air else 1.0
		velocity.y = minf(velocity.y + gravity * ratio * delta, max_fall_speed)
	if dash_remaining < 0.00001:
		dash_remaining = 0.0
		dash_end_lag_remaining = 0.1


func _get_air_dash_speed_factor(progress: float) -> float:
	if progress < AIR_DASH_ACCEL_END:
		return lerpf(AIR_DASH_START_FACTOR, 1.0, progress / AIR_DASH_ACCEL_END)
	if progress > AIR_DASH_DECEL_START:
		return lerpf(1.0, AIR_DASH_END_FACTOR, (progress - AIR_DASH_DECEL_START) / (1.0 - AIR_DASH_DECEL_START))
	return 1.0


func receive_fox_trail() -> void:
	if dead:
		return
	pet_manager.complete_cooperation("firefox")
	_trail_speed_left = 1.5
	var fox := pet_manager.get("active_pet") as FirefoxPlayer2
	if is_instance_valid(fox) and not is_instance_valid(_fox_ember_marker):
		_fox_ember_marker = _make_ember_marker(fox, -50.0)
	_set_ember_charges(MAX_EMBER_CHARGES)


func _make_ember_marker(host: Node2D, height: float) -> Node2D:
	var marker := Node2D.new()
	marker.name = "EmberCharges"
	marker.position.y = height
	marker.z_index = 12
	marker.hide()
	host.add_child(marker)
	marker.draw.connect(_draw_embers.bind(marker))
	return marker


func _set_ember_charges(count: int) -> void:
	_ember_charges = count
	for marker in [_ember_marker, _fox_ember_marker]:
		if is_instance_valid(marker):
			marker.visible = count > 0
			marker.queue_redraw()


func _draw_embers(marker: Node2D) -> void:
	# 固定三个位置，由右向左熄灭。深色轮廓让火星在亮背景上也清楚。
	for i in range(_ember_charges):
		var p := Vector2((i - 1) * 11, 0)
		for layer in 3:
			var tint := [Color("532014"), Color("ff7722"), Color("fff3a6")][layer] as Color
			var width := 4 - layer
			var height := 10 - layer * 2
			marker.draw_rect(Rect2(p - Vector2(width, height) * 0.5, Vector2(width, height)), tint)
			marker.draw_rect(Rect2(p - Vector2(height, width) * 0.5, Vector2(height, width)), tint)


func _ember_frames(sheet: Texture2D) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.set_animation_loop(&"default", false)
	frames.set_animation_speed(&"default", 24.0)
	var side := sheet.get_height()
	for i in range(4):
		var tile := AtlasTexture.new()
		tile.atlas = sheet
		tile.region = Rect2(i * side, 0, side, side)
		frames.add_frame(&"default", tile)
	return frames


func _show_hit_sparks(at: Vector2, size_multiplier := 1.0) -> void:
	var sparks := AnimatedSprite2D.new()
	sparks.sprite_frames = _impact_frames
	sparks.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sparks.z_index = 4
	sparks.scale = Vector2.ONE * size_multiplier
	get_parent().add_child(sparks)
	sparks.global_position = at
	sparks.animation_finished.connect(sparks.queue_free)
	sparks.play()


func _update_attack_input() -> void:
	if dead or hurt_animation_remaining > 0.0 or skill_one_active or dash_remaining > 0.0 or dash_end_lag_remaining > 0.0 or is_climbing_ladder:
		_reset_attack_combo()
		return
	if Input.is_action_just_pressed("attack"):
		_attack_buffer_left = ATTACK_BUFFER_TIME
	if _attack_buffer_left <= 0.0 or is_attacking or attack_cooldown_remaining > 0.0 or empty_swing_lock_remaining > 0.0:
		return
	_attack_buffer_left = 0.0
	_try_start_attack()


func _try_start_attack() -> void:
	attack_cooldown_remaining = attack_interval
	is_attacking = true
	_combo_step = (_combo_step + 1) % ATTACK_SPARK_SCALES.size() if _combo_window_left > 0.0 else 0
	_swing_released = false
	_ember_swing = false
	attacked_target_ids.clear()
	body_visual.scale = Vector2(0.136, 0.136) * visual_scale_multiplier
	body_visual.position.y = -7.7
	body_visual.play("attack")
	SfxManager.play("player_sword_swing", global_position, randf_range(0.96, 1.04), -6.0)


func _update_attack() -> void:
	var hit_frame_active := is_attacking and body_visual.animation == "attack" and body_visual.frame == 1
	# 只在进入出剑帧时结算一次，挥空也消耗，后续踩火留给下一刀。
	if hit_frame_active and not _swing_released:
		_swing_released = true
		_ember_swing = _ember_charges > 0
		if _ember_swing:
			_set_ember_charges(_ember_charges - 1)
		# 按两张图的可见刃口对齐，主弧约 102×64，攻击判定仍共用 AttackArea。
		slash_visual.texture = EMBER_SLASH if _ember_swing else SWORD_SLASH_TEXTURE
		slash_visual.scale = Vector2(1.23, 1.18) if _ember_swing else Vector2.ONE * 0.085
	attack_area.monitoring = hit_frame_active
	if is_instance_valid(slash_visual):
		slash_visual.visible = hit_frame_active
		slash_visual.flip_h = facing < 0
		slash_visual.position = Vector2(43.0 * facing, -8.0)
	if not hit_frame_active:
		return
	for hitbox in attack_area.get_overlapping_areas():
		var target := hitbox.get_parent() as Node2D
		if not is_instance_valid(target):
			continue
		var target_id := target.get_instance_id()
		if target.is_in_group("attack_targets") and not attacked_target_ids.has(target_id) and target.has_method("take_damage") and not _is_attack_blocked(target):
			var first_hit := attacked_target_ids.is_empty()
			attacked_target_ids[target_id] = true
			var spark_scale: float = ATTACK_SPARK_SCALES[_combo_step]
			_show_hit_sparks(hitbox.global_position, spark_scale if not _ember_swing else spark_scale * 1.3)
			if first_hit:
				_combo_window_left = ATTACK_COMBO_WINDOW
				SfxManager.play("player_sword_hit", hitbox.global_position, ATTACK_HIT_PITCHES[_combo_step], ATTACK_HIT_VOLUMES[_combo_step])
				if _combo_step == ATTACK_SPARK_SCALES.size() - 1:
					_attack_hit_pause_left = THIRD_HIT_PAUSE
					body_visual.pause()
			target.call("take_damage", current_attack_damage() + (EMBER_BONUS if _ember_swing else 0))
			if not is_attacking:
				break


func _is_attack_blocked(target: Node2D) -> bool:
	# 只用一条"身体中心→目标中心"的射线会被斜坡↔顶部交界的凸角误判成遮挡：
	# 孢子菇站在坡顶转角时，地面凸起的那一小块正好卡在两人身体中心连线上，
	# 明明近在咫尺却判成"被墙挡住"，打不到它。
	# 改成在身体上半部打一束平行射线（中心 + 略高 + 再高），只要有一条通就放行；
	# 真正被墙/平台挡住时三条都会被挡，防穿墙判定仍然成立。
	var space := get_world_2d().direct_space_state
	var base_from := global_position
	var base_to := target.global_position
	var controlled_pet := pet_manager.get("active_pet") as PhysicsBody2D
	var excl: Array[RID] = [get_rid()]
	if is_instance_valid(controlled_pet):
		excl.append(controlled_pet.get_rid())
	# 从胸口往上采样；抬高量受脚底高度限制，别把射线整体顶到敌人头顶上方
	for lift: float in [0.0, 8.0, 15.0]:
		var query := PhysicsRayQueryParameters2D.create(
			base_from + Vector2(0.0, -lift), base_to + Vector2(0.0, -lift))
		# 只让地形/墙体遮挡攻击：去掉第 8 层（清怪闸门等只用于挡路的隐形墙），
		# 以及第 5 层（Boss 身体专用层，用于挡住玩家不让穿过）——
		# 否则玩家贴身挥砍到 Boss 时射线会被 Boss 自身身体挡住而打不到 Boss。
		query.collision_mask = collision_mask & ~(1 << 7) & ~(1 << 4)
		query.collide_with_areas = false
		query.exclude = excl
		if space.intersect_ray(query).is_empty():
			return false
	return true


func _is_defeated(target: Node) -> bool:
	for property in target.get_property_list():
		if str(property.get("name", "")) == "hp":
			return int(target.get("hp")) <= 0
	return false


func _update_locomotion_animation(horizontal: float) -> void:
	if dash_remaining > 0.0 or dash_end_lag_remaining > 0.0:
		if is_on_floor():
			if body_visual.animation != "dash":
				body_visual.play("dash")
			var dash_scale := 0.29 * visual_scale_multiplier
			body_visual.scale = Vector2(dash_scale, dash_scale)
			body_visual.position.y = BODY_FEET_OFFSET - DASH_BOOT_OFFSET * dash_scale
			return
		if _dash_started_in_air:
			if body_visual.animation != "air_dash":
				body_visual.play("air_dash")
			var air_dash_scale := 0.29 * visual_scale_multiplier
			body_visual.scale = Vector2(air_dash_scale, air_dash_scale)
			body_visual.position.y = -7.7
			return
	if skill_one_active:
		return
	if is_attacking:
		return
	if hurt_animation_remaining > 0.0:
		if body_visual.animation != "hurt":
			body_visual.play("hurt")
		body_visual.scale = Vector2(0.08, 0.08) * visual_scale_multiplier
		body_visual.position.y = -7.7
		return
	if is_climbing_ladder:
		if body_visual.animation != "climb":
			body_visual.play("climb")
		body_visual.scale = Vector2(0.19, 0.19) * visual_scale_multiplier
		body_visual.position.y = -8.1
		if is_zero_approx(Input.get_axis("climb_up", "climb_down")):
			body_visual.pause()
		elif not body_visual.is_playing():
			body_visual.play("climb")
		return
	var moving := not is_zero_approx(horizontal) or dash_remaining > 0.0
	var animation_name := "jump" if not is_climbing_ladder and not is_on_floor() else ("run" if moving else "idle")
	if body_visual.animation != animation_name:
		body_visual.play(animation_name)
	if animation_name == "run":
		body_visual.scale = Vector2(0.12, 0.12) * visual_scale_multiplier
	elif animation_name == "jump":
		body_visual.scale = Vector2(0.08, 0.08) * visual_scale_multiplier
	else:
		body_visual.scale = Vector2(0.07, 0.07) * visual_scale_multiplier
	body_visual.position.y = -7.7 if animation_name == "jump" else -8.1


func _on_sprite_animation_finished() -> void:
	if body_visual.animation == "death":
		death_animation_finished.emit()
		return
	if body_visual.animation == "attack":
		if attacked_target_ids.is_empty():
			empty_swing_lock_remaining = 0.15
			_combo_window_left = 0.0
		_cancel_attack()
		_update_locomotion_animation(Input.get_axis("move_left", "move_right"))


func _on_sprite_frame_changed() -> void:
	if body_visual.animation == "death":
		_update_death_frame_position()
	elif (body_visual.animation == "run" and giant_time_remaining > 0.0 and not dead
			and is_on_floor() and not is_climbing_ladder and not is_zero_approx(velocity.x)
			and dash_remaining <= 0.0 and dash_end_lag_remaining <= 0.0
			and body_visual.frame % 2 == 0):
		# 每两帧触发一次：四帧移动动画的第1、3帧（索引0、2）。
		_spawn_giant_stomp()


func _on_whirlwind_animation_finished() -> void:
	if not skill_one_active:
		return
	skill_one_active = false
	whirlwind_visual.visible = false
	whirlwind_slash_visual.visible = false
	body_visual.visible = true
	_update_locomotion_animation(Input.get_axis("move_left", "move_right"))


func _on_whirlwind_frame_changed() -> void:
	_update_clean_whirlwind_frame_position()


func _update_death_frame_position() -> void:
	var frame_index := clampi(body_visual.frame, 0, DEATH_FRAME_BOTTOMS.size() - 1)
	var death_scale := DEATH_VISUAL_SCALE * visual_scale_multiplier
	var horizontal_offset := (DEATH_FRAME_CANVAS_CENTERS_X[frame_index] - DEATH_FRAME_CONTENT_CENTERS_X[frame_index]) * death_scale
	body_visual.position.x = -horizontal_offset if body_visual.flip_h else horizontal_offset
	body_visual.position.y = FEET_OFFSET - (DEATH_FRAME_BOTTOMS[frame_index] - 362.0) * death_scale


func _update_clean_whirlwind_frame_position() -> void:
	var frame_index := clampi(whirlwind_visual.frame, 0, CLEAN_WHIRLWIND_FRAME_BOTTOMS.size() - 1)
	var spin_scale := CLEAN_WHIRLWIND_VISUAL_SCALE * visual_scale_multiplier
	whirlwind_visual.scale = Vector2.ONE * spin_scale
	whirlwind_visual.position.x = 0.0
	whirlwind_visual.position.y = FEET_OFFSET - (CLEAN_WHIRLWIND_FRAME_BOTTOMS[frame_index] - CLEAN_WHIRLWIND_FRAME_CANVAS_CENTER_Y) * spin_scale


func _stop_clean_whirlwind() -> void:
	if is_instance_valid(whirlwind_visual):
		whirlwind_visual.stop()
		whirlwind_visual.visible = false
	if is_instance_valid(whirlwind_slash_visual):
		whirlwind_slash_visual.stop()
		whirlwind_slash_visual.visible = false
	body_visual.visible = true


func _reset_attack_combo() -> void:
	_attack_buffer_left = 0.0
	_combo_window_left = 0.0


func _cancel_attack() -> void:
	is_attacking = false
	_attack_hit_pause_left = 0.0
	attack_area.monitoring = false
	if is_instance_valid(slash_visual):
		slash_visual.visible = false


func _update_attack_position() -> void:
	if is_instance_valid(attack_area):
		attack_area.position.x = absf(attack_area.position.x) * facing


func take_damage(amount: int) -> bool:
	# 兼容无来源伤害：刺猬时间/护盾免伤；只有刺猬时间且来源有效时反伤。
	return receive_enemy_hit(amount)


## 敌人近战传自身根节点，投射物/毒区传发射者。true表示命中已处理，含免伤反伤。
func receive_enemy_hit(amount: int, source: Node2D = null) -> bool:
	if dead or amount <= 0 or hurt_invulnerability_remaining > 0.0:
		return false
	if hedgehog_time_remaining > 0.0 or shield_time_remaining > 0.0:
		# 沿用正常受击的0.8秒保护；先设置保护，防止反伤回调重复触发。
		SfxManager.play("player_block", global_position, 1.0, -6.0)
		hurt_invulnerability_remaining = hurt_invulnerability
		if shield_time_remaining > 0.0:
			_shield_flash_remaining = 0.15
			_update_shield_visual(0.0)
		if hedgehog_time_remaining > 0.0 and is_instance_valid(source) and source != self and not source.is_queued_for_deletion() and source.has_method("take_damage"):
			source.call("take_damage", amount, global_position, "reflect")
			PickupFeedback.defense(self, amount)
		else:
			PickupFeedback.defense(self, 0)
		return true
	health = maxi(0, health - amount)
	hurt_invulnerability_remaining = hurt_invulnerability
	skill_one_active = false
	_stop_clean_whirlwind()
	_reset_attack_combo()
	_cancel_attack()
	# 冲刺不提供无敌：受击立即打断冲刺（含硬直与排队），播放受伤动画
	dash_remaining = 0.0
	dash_end_lag_remaining = 0.0
	velocity.x = 0.0
	hurt_animation_remaining = 0.25
	body_visual.scale = Vector2(0.08, 0.08) * visual_scale_multiplier
	body_visual.position.y = -7.7
	body_visual.play("hurt")
	_hurt_flash_remaining = HURT_FLASH_DURATION
	_hurt_flash_material.set_shader_parameter("flash", 1.0)
	if health <= 0:
		SfxManager.play("player_death", global_position, 1.0, -1.0)
	else:
		SfxManager.play("player_hurt", global_position, randf_range(0.96, 1.04), -2.0)
	health_changed.emit(health, max_health)
	if health <= 0:
		dead = true
		_set_ember_charges(0)
		_trail_speed_left = 0.0
		_end_vine_passage()
		hedgehog_time_remaining = 0.0
		giant_time_remaining = 0.0
		guard_time_remaining = 0.0
		shield_time_remaining = 0.0
		_update_shield_visual(0.0)
		whirlwind_guard.call("set_active", false)
		_update_giant_visual()
		velocity = Vector2.ZERO
		body_visual.scale = Vector2(DEATH_VISUAL_SCALE, DEATH_VISUAL_SCALE) * visual_scale_multiplier
		body_visual.position.y = FEET_OFFSET - (DEATH_FRAME_BOTTOMS[0] - 362.0) * DEATH_VISUAL_SCALE * visual_scale_multiplier
		body_visual.play("death")
		_update_death_frame_position()
		died.emit()
	return true


## 灵宠治疗入口。返回实际恢复量；玩家倒下或满血时返回 0。
func heal(amount: int) -> int:
	if dead or amount <= 0:
		return 0
	var previous_health := health
	health = mini(max_health, health + amount)
	var restored := health - previous_health
	if restored > 0:
		SfxManager.play("player_heal", global_position, 1.0, -6.0)
		health_changed.emit(health, max_health)
	return restored


func _try_pickup_nearby() -> void:
	PickupInteraction.collect(self, global_position + Vector2.DOWN * BODY_FEET_OFFSET, false)


func receive_pickup(item_id: String, amount: int, pickup_position: Vector2 = Vector2.ZERO) -> bool:
	if dead or amount <= 0:
		return false
	match item_id:
		"rainbow_potion":
			var effects: Array[StringName] = [&"hedgehog", &"giant_stomp", &"whirlwind_guard", &"rainbow_shield"]
			_activate_rainbow_effect(effects[randi_range(0, effects.size() - 1)])
		"coin":
			coins += amount
		"xp_shard":
			_gain_player_exp(10 * amount)
		"health_potion":
			var restored := heal(15 * amount)
			PickupFeedback.potion(self, restored)
			if restored == 0:
				return false
			potions_used += amount
		"pet_moss_egg":
			if amount != 1 or not pet_manager.has_method("start_moss_hatching"):
				return false
			var egg_position := pickup_position if pickup_position != Vector2.ZERO else global_position
			if not bool(pet_manager.call("start_moss_hatching", egg_position)):
				return false
			notice_requested.emit("拾取苔团蛋：开始孵化")
		"pet_firefox_egg":
			if amount != 1 or not pet_manager.has_method("start_firefox_hatching"):
				return false
			var fox_egg_position := pickup_position if pickup_position != Vector2.ZERO else global_position
			if not bool(pet_manager.call("start_firefox_hatching", fox_egg_position)):
				return false
			notice_requested.emit("拾取火狐蛋：开始孵化")
		_:
			return false
	inventory_changed.emit(coins, xp, potions_used)
	return true


## 当前攻击力 = 武器基础伤害 + 等级加成（每级 +2）
func current_attack_damage() -> int:
	return attack_damage + (level - 1) * ATTACK_PER_LEVEL


## 升到下一级所需经验；满级返回 0
func _xp_required() -> int:
	if level >= MAX_LEVEL:
		return 0
	return LEVEL_XP_REQUIRED[level - 1]


## HUD 绑定用：返回当前等级信息
func restore_level_growth(growth: Dictionary) -> void:
	if growth.is_empty():
		return
	var restored_level := clampi(int(growth.get("level", 1)), 1, MAX_LEVEL)
	max_health += (restored_level - level) * MAX_HEALTH_PER_LEVEL
	level = restored_level
	xp = clampi(int(growth.get("xp", 0)), 0, maxi(0, _xp_required() - 1))


func get_level_info() -> Dictionary:
	return {"level": level, "xp": xp, "required": _xp_required(), "maxed": level >= MAX_LEVEL}


## 经验瓶统一结算给玩家 1；满级后不再累计。
func _gain_player_exp(amount: int) -> void:
	if level >= MAX_LEVEL:
		notice_requested.emit("已达到最高等级 Lv.%d" % MAX_LEVEL)
		return
	var previous_level := level
	var previous_hp := health
	var previous_energy := stamina
	xp += amount
	while level < MAX_LEVEL and xp >= LEVEL_XP_REQUIRED[level - 1]:
		xp -= LEVEL_XP_REQUIRED[level - 1]
		_apply_level_up()
	var gained := level - previous_level
	if gained > 0:
		PickupFeedback.level_up(self, level, gained * ATTACK_PER_LEVEL, gained * MAX_HEALTH_PER_LEVEL,
				health - previous_hp, stamina - previous_energy)
	if level >= MAX_LEVEL:
		xp = 0
		notice_requested.emit("已达到最高等级 Lv.%d" % MAX_LEVEL)
	level_changed.emit(level, xp, _xp_required())


## 升级：提升攻击力与最大生命，并恢复生命、精力各30点（不超过上限）。
func _apply_level_up() -> void:
	SfxManager.play("level_up", global_position, 1.0, -3.0)
	level += 1
	max_health += MAX_HEALTH_PER_LEVEL
	health = mini(max_health, health + 30)
	_set_stamina(stamina + 30)
	_start_upgrade_effect()
	health_changed.emit(health, max_health)
	notice_requested.emit("升级！Lv.%d：攻击 +%d，生命上限 +%d，恢复生命和精力各30点（不超过上限）" % [level, ATTACK_PER_LEVEL, MAX_HEALTH_PER_LEVEL])


func _start_upgrade_effect() -> void:
	if upgrade_frame_textures.is_empty():
		return
	upgrade_frame_index = 0
	upgrade_frame_timer = 0.0
	upgrade_effect_remaining = UPGRADE_FRAME_DURATION * upgrade_frame_textures.size()
	upgrade_visual.texture = upgrade_frame_textures[0]
	upgrade_visual.scale = Vector2(0.18, 0.18) * visual_scale_multiplier
	upgrade_visual.position = Vector2(0.0, -18.0)
	upgrade_visual.visible = true


func _update_upgrade_effect(delta: float) -> void:
	if upgrade_effect_remaining <= 0.0:
		return
	upgrade_effect_remaining = maxf(0.0, upgrade_effect_remaining - delta)
	upgrade_frame_timer += delta
	if upgrade_frame_timer >= UPGRADE_FRAME_DURATION:
		upgrade_frame_timer -= UPGRADE_FRAME_DURATION
		upgrade_frame_index += 1
		if upgrade_frame_index >= upgrade_frame_textures.size():
			upgrade_effect_remaining = 0.0
			upgrade_visual.visible = false
			return
		upgrade_visual.texture = upgrade_frame_textures[upgrade_frame_index]


func is_invulnerable() -> bool:
	return hurt_invulnerability_remaining > 0.0
