extends MossPlayer2
## 固定形象苔藓玩家2；旧父类保留给尚未调整的火狐使用。

const ENEMY_FRAMES := preload("res://scenes/enemies/pet_moss_frames.tres")
const MossClimbVine := preload("res://scenes/pets/moss_climb_vine.gd")
const ROOT_TEXTURE := preload("res://assets/sprites/enemies/mossbud_root_bind_attack_01_raised.png")
const ROOT_CELLS: Array[Rect2] = [
	Rect2(20, 260, 480, 230), Rect2(520, 260, 460, 230),
	Rect2(980, 260, 620, 230), Rect2(1600, 260, 450, 230),
]
const ROOT_BODY_CENTERS: Array[float] = [104.0, 111.0, 117.0, 117.0]
const ROOT_VISUAL_SCALE := 0.1667
const ROOT_FEET_Y := 207.0
const VOLLEY_TEXTURE := preload("res://assets/sprites/enemies/mossbud_attack.png")
@onready var _climb_vine: MossClimbVine = $ClimbVine

var growth_enabled := false
var _hurt_remaining := 0.0
var _attack_facing := 1
var _holding_vine := false


func _ready() -> void:
	super._ready()
	_run_step_sfx = "moss_run_step"
	# 仅保留现有 HUD 状态栏，头顶不再重复显示资源条。
	for bar in [_exp_bar, _health_bar, _stamina_bar]:
		if is_instance_valid(bar):
			bar.queue_free()
	_exp_bar = null
	_health_bar = null
	_stamina_bar = null
	_sprite.frame_changed.connect(_align_sprite)
	_sprite.animation_finished.connect(_on_animation_finished)
	_align_sprite()


func _physics_process(delta: float) -> void:
	_hurt_remaining = maxf(0.0, _hurt_remaining - delta)
	_holding_vine = not dead and is_on_floor() and _is_vine_key_held() \
			and (_holding_vine or _action_lock <= 0.0)
	super._physics_process(delta)
	_holding_vine = _holding_vine and is_on_floor()
	var excluded: Array[RID] = [get_rid()]
	if is_instance_valid(player) and player is PhysicsBody2D:
		excluded.append((player as PhysicsBody2D).get_rid())
	_climb_vine.update_extension(delta, _holding_vine, collision_mask, excluded)
	_align_sprite()


func _is_vine_key_held() -> bool:
	return Input.is_action_pressed("p2_skill")


func _is_movement_locked() -> bool:
	return _holding_vine or super._is_movement_locked()


func get_climb_vine() -> MossClimbVine:
	if not dead and _holding_vine and _is_vine_key_held() and _climb_vine.is_climbable():
		return _climb_vine
	return null


func _get_sprite_frames() -> SpriteFrames:
	var result := ENEMY_FRAMES.duplicate() as SpriteFrames
	result.remove_animation("attack")
	result.rename_animation("roll", "move")
	result.add_animation("attack")
	result.set_animation_speed("attack", 14.0)
	result.set_animation_loop("attack", false)
	for cell in ROOT_CELLS:
		var texture := AtlasTexture.new()
		texture.atlas = ROOT_TEXTURE
		texture.region = cell
		result.add_frame("attack", texture)
	result.add_animation("volley")
	result.set_animation_speed("volley", 14.0)
	result.set_animation_loop("volley", false)
	for i in range(4):
		var frame := AtlasTexture.new()
		frame.atlas = VOLLEY_TEXTURE
		frame.region = Rect2(i * 543, 180, 543, 357)
		result.add_frame("volley", frame)
	return result


func _play(animation_name: String, restart := false) -> void:
	if _sprite == null or _sprite.sprite_frames == null:
		return
	if not _sprite.sprite_frames.has_animation(animation_name):
		return
	if _sprite.animation == animation_name and not restart:
		return
	_sprite.play(animation_name)
	_align_sprite()


func _align_sprite() -> void:
	if _sprite == null or _sprite.sprite_frames == null:
		return
	var texture := _sprite.sprite_frames.get_frame_texture(_sprite.animation, _sprite.frame)
	if texture == null:
		return
	if _sprite.animation == "attack":
		# 01版角色高约193px；按角色本体对齐，长根须不参与居中。
		_sprite.scale = Vector2(ROOT_VISUAL_SCALE, ROOT_VISUAL_SCALE)
		_sprite.flip_h = _attack_facing < 0
		var frame_index := mini(_sprite.frame, ROOT_BODY_CENTERS.size() - 1)
		var offset_x := (texture.get_width() * 0.5 - ROOT_BODY_CENTERS[frame_index]) * ROOT_VISUAL_SCALE
		_sprite.position = Vector2(offset_x * _attack_facing, (texture.get_height() * 0.5 - ROOT_FEET_Y) * ROOT_VISUAL_SCALE)
	elif _sprite.animation == &"volley":
		_sprite.scale = Vector2(0.10, 0.10)
		_sprite.flip_h = _attack_facing < 0
		_sprite.position = Vector2(0.0, -texture.get_height() * 0.05)
	else:
		_sprite.scale = Vector2(0.23, 0.23)
		_sprite.position = Vector2(0.0, -texture.get_height() * 0.5 * 0.23)


func _try_attack() -> void:
	if dead or _is_movement_locked() or _attack_cooldown > 0.0:
		return
	_attack_facing = facing
	_attack_cooldown = ATTACK_INTERVAL
	_action_lock = ATTACK_LOCK_TIME
	_attack_hit_elapsed = 0.0
	_attack_hit_pending = true
	_play("volley" if has_volley() else "attack", true)


func _update_attack_hit(delta: float) -> void:
	if not _attack_hit_pending:
		return
	_attack_hit_elapsed += delta
	# 第三帧根须伸展或喷出种子（14fps 下第 3 帧约 0.143 秒起）。
	if _attack_hit_elapsed < ATTACK_HIT_DELAY:
		return
	_attack_hit_pending = false
	if _sprite.animation == &"volley":
		if has_volley():
			SfxManager.play("moss_seed_volley", global_position, 1.0, -3.0)
			fire_pet_bolts(_attack_facing, Vector2(18.0, -12.0), true, [0.0, 0.0, 0.0])
		return
	SfxManager.play("moss_root_attack", global_position, 1.0, -4.0)
	var previous_facing := facing
	facing = _attack_facing
	var target := _nearest_enemy_in_front(ATTACK_RANGE, 56.0)
	facing = previous_facing
	if is_instance_valid(target):
		deal_pet_hit(target, ATTACK_DAMAGE)
		if not _is_defeated(target):
			_apply_root(target)


func _update_locomotion_animation(horizontal: float) -> void:
	if dead or _hurt_remaining > 0.0 or _action_lock > 0.0:
		return
	if _holding_vine:
		_play("idle")
		return
	super._update_locomotion_animation(horizontal)


func take_damage(amount: int) -> bool:
	if not super.take_damage(amount):
		return false
	if dead:
		velocity = Vector2.ZERO
		_play("death", true)
	else:
		_hurt_remaining = 0.25
		_play("hurt", true)
	return true


func _on_animation_finished() -> void:
	if dead and _sprite.animation == "death":
		died.emit()


func _on_defeated() -> void:
	# 等死亡动画结束再通知整队失败，避免界面暂停冻结第一帧。
	pass


func _try_skill() -> void:
	# 合作藤蔓使用物理帧中的持续按键检测。
	pass


func receive_pickup(item_id: String, amount: int, pickup_position: Vector2 = Vector2.ZERO) -> bool:
	if dead or amount <= 0:
		return false
	if item_id == "xp_shard":
		if not is_instance_valid(player) or not player.has_method("receive_pickup"):
			return false
		return bool(player.call("receive_pickup", item_id, amount))
	return super.receive_pickup(item_id, amount, pickup_position)


func set_exp(_current: int, _required: int, _maxed: bool) -> void:
	pass


func _update_exp_bar() -> void:
	pass


func add_pet_exp(_amount: int) -> void:
	pass


func play_evolution(_next: int) -> void:
	pass
