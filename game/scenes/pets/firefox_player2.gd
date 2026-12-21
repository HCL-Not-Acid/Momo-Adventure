extends MossPlayer2
class_name FirefoxPlayer2
## 可控火狐沿用玩家 2 的移动与资源规则，共用敌方火狐的动作图集。

const ENEMY_FRAMES := preload("res://scenes/enemies/fox_spirit_frames.tres")
const VOLLEY_INTERVAL := 0.8
const VOLLEY_LOCK := 0.4
const FIREBALL_RELEASE_FRAME := 3
const FIREBALL_MUZZLE := Vector2(25.0, -15.0)
const VISUAL_SCALE := 0.23
const ATTACK_BODY_CENTER_X: Array[float] = [130.0, 374.0, 641.0, 866.0]
const FRAME_BOTTOM_GAPS := {
	&"idle": [3.0, 3.0, 3.0, 5.0],
	&"move": [3.0, 3.0, 4.0, 3.0, 3.0, 3.0],
	&"attack": [2.0, 2.0, 3.0, 3.0],
	&"hurt": [2.0, 3.0],
	&"death": [3.0, 5.0, 3.0, 3.0],
}

var _attack_facing := 1
const TRAIL := preload("res://scenes/pets/fox_dash_trail.gd")
const DASH_DISTANCE := 112.0
const DASH_SPEED := 400.0
var _dash_left := 0.0
var _trail: TRAIL


func _ready() -> void:
	super._ready()
	_splash_color = Color(1.0, 0.58, 0.28)
	# 状态交给玩家 2 HUD，角色头顶不显示资源条。
	for bar in [_exp_bar, _health_bar, _stamina_bar]:
		bar.queue_free()
	_exp_bar = null
	_health_bar = null
	_stamina_bar = null
	_sprite.frame_changed.connect(_on_fox_frame_changed)
	_sprite.animation_finished.connect(_on_fox_animation_finished)


func _get_sprite_frames() -> SpriteFrames:
	var frames := ENEMY_FRAMES.duplicate() as SpriteFrames
	frames.rename_animation("walk", "move")
	frames.set_animation_speed("attack", 10.0)
	return frames


func _play(animation_name: String, restart := false) -> void:
	if _sprite.animation == animation_name and not restart:
		_align_sprite()
		return
	if restart:
		_sprite.stop()
	_sprite.play(animation_name)
	_align_sprite()


func _align_sprite() -> void:
	var clip := _sprite.animation
	var texture := _sprite.sprite_frames.get_frame_texture(clip, _sprite.frame) as AtlasTexture
	if texture == null:
		return
	_sprite.scale = Vector2.ONE * VISUAL_SCALE
	_sprite.flip_h = (_attack_facing if clip == &"attack" else facing) < 0
	var gap := float(FRAME_BOTTOM_GAPS[clip][_sprite.frame])
	var offset_x := 0.0
	if clip == &"attack":
		var center_x := ATTACK_BODY_CENTER_X[_sprite.frame] - texture.region.position.x
		offset_x = (texture.get_width() * 0.5 - center_x) * (-1 if _sprite.flip_h else 1)
	_sprite.position = Vector2(offset_x, gap - texture.get_height() * 0.5) * VISUAL_SCALE


func _try_attack() -> void:
	if dead or _dash_left > 0.0 or _action_lock > 0.0 or _attack_cooldown > 0.0:
		return
	_attack_facing = facing
	_attack_cooldown = VOLLEY_INTERVAL
	_action_lock = VOLLEY_LOCK
	_attack_hit_pending = true
	_play("attack", true)


func _on_fox_frame_changed() -> void:
	_align_sprite()
	if dead or not _attack_hit_pending or _sprite.animation != &"attack" or _sprite.frame != FIREBALL_RELEASE_FRAME:
		return
	_attack_hit_pending = false
	if has_volley():
		fire_pet_bolts(_attack_facing, FIREBALL_MUZZLE, false, [-0.13, 0.0, 0.13])
	else:
		fire_pet_bolts(_attack_facing, FIREBALL_MUZZLE, false, [0.0])


func _update_attack_hit(_delta: float) -> void:
	# 火狐在喷火帧发射弹体，跳过父类的苔藓根缚判定。
	pass


func _update_locomotion_animation(horizontal: float) -> void:
	if dead:
		return
	if _sprite.is_playing() and _sprite.animation in [&"attack", &"hurt"]:
		_align_sprite()
		return
	super._update_locomotion_animation(horizontal)


func take_damage(amount: int) -> bool:
	if not super.take_damage(amount):
		return false
	_dash_left = 0.0
	if not dead:
		_play("hurt", true)
	return true


func _on_defeated() -> void:
	velocity = Vector2.ZERO
	_play("death", true)


func _on_fox_animation_finished() -> void:
	if dead and _sprite.animation == &"death":
		died.emit()


func _update_exp_bar() -> void:
	pass


func add_pet_exp(_amount: int) -> void:
	pass


func play_evolution(_next_stage_index: int) -> void:
	pass


func _try_skill() -> void:
	if dead or _dash_left > 0.0 or _action_lock > 0.0 or not is_on_floor():
		return
	_dash_left = DASH_DISTANCE
	_trail = null
	_play("move", true)


func _physics_process(delta: float) -> void:
	if _dash_left <= 0.0:
		super._physics_process(delta)
		return
	_update_timers(delta)
	var start := global_position
	var step := minf(_dash_left, DASH_SPEED * delta)
	if is_instance_valid(player):
		var camera := get_viewport().get_camera_2d()
		var width := get_viewport_rect().size.x / (camera.zoom.x if camera else 1.0)
		var gap := (start.x - player.global_position.x) * facing
		step = clampf(maxf(160.0, width - 64.0) - gap, 0.0, step)
	velocity.x = facing * step / delta
	_apply_gravity(delta)
	move_and_slide()
	var distance := (global_position.x - start.x) * facing
	if is_on_floor() and distance > 0.1:
		if not is_instance_valid(_trail):
			_trail = TRAIL.new()
			_trail.recipient = player
			get_parent().add_child(_trail)
			_trail.global_position = start
		_trail.extend_to(start, global_position)
	_dash_left -= distance
	if _dash_left < 0.1 or is_on_wall() or not is_on_floor() or distance < 0.1:
		_dash_left = 0.0
		velocity.x = 0.0
