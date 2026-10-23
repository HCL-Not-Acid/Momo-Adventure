extends CharacterBody2D

@export var speed: float = 300.0
@export var jump_velocity: float = -550.0
@export var gravity: float = 1400.0

func _physics_process(delta: float) -> void:
	# 左右移动
	var input_dir = 0.0
	if Input.is_key_pressed(KEY_LEFT):
		input_dir -= 1
	if Input.is_key_pressed(KEY_RIGHT):
		input_dir += 1

	velocity.x = input_dir * speed

	# 重力
	if not is_on_floor():
		velocity.y += gravity * delta

	# 跳跃：改用 _input 方案或者用动作，这里最简单稳妥写法
	# 方案A：用输入动作（推荐，标准写法）
	# if Input.is_action_just_pressed("jump") and is_on_floor():
	#     velocity.y = jump_velocity
	
	# 方案B：直接检测按键按下事件（不用去项目设置加动作，适合快速测试）
	move_and_slide()
	
	if velocity.x < 0:
		$Sprite2D.flip_h = true
	elif velocity.x > 0:
		$Sprite2D.flip_h = false

func _input(event: InputEvent):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE and is_on_floor():
			velocity.y = jump_velocity
