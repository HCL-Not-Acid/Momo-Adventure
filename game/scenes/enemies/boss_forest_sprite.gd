class_name ForestSprite
extends CharacterBody2D
## 幽林古树灵召唤的林精（level2_bossmini）：从 Boss 身旁出现，靠近玩家贴脸停，直线吐孢子弹。
## 行为直接复用 forest_spore（spore_enemy.gd）的「靠近→贴脸停→直线孢子弹」，
## 但美术走独立的 48×48 帧表 boss_forest_ancient_mini_frames.tres（不并入 Boss 96 帧表）。
## 数值按 enemy-rules.md §4.2：生命 40、孢子弹 10、接触 10（本版不做接触伤害，
## 沿用孢子菇的"身体挡人不掉血"处理，避免和 Boss 的近身招叠伤）。
## 头顶血条复用 enemy_hp_bar.gd（与孢子菇同款），每帧读 hp / max_hp 自动更新。
## 场上最多 1 只，由 Boss 脚本保证；Boss 死亡时清掉。

signal died(enemy_id: String, is_boss: bool)

const ENEMY_ID := "forest_sprite"
const FRAMES := preload("res://scenes/enemies/boss_forest_ancient_mini_frames.tres")
# 林精专属等离子弹（plasma-bolt-flight 8 帧动画）；不再用孢子菇共用的 spore_bullet，
# 避免改到孢子菇外观。数值接口 setup(dmg,spd,life,dir) 与原弹一致。
const BULLET_SCENE := preload("res://scenes/combat/sprite_bullet.tscn")
const HP_BAR_SCRIPT := preload("res://scenes/enemies/enemy_hp_bar.gd")

# 96×96 规格（原 48×48 整体放大 2 倍）：脚底 = 节点 y + 48
const BODY_HALF_W := 48.0
const FOOT_OFFSET := 48.0
const FLOOR_MASK := 3
const SPRITE_SCALE := 0.44                 # 原 0.22 → 显示尺寸 2 倍（帧高 ~100px → 显示约 45px，物理体 96px）
const SCALE_MINI_IDLE := 0.44
const OFFSET_MINI_IDLE: Array = [0.0, 4.0, 5.0, 2.0, 3.0]
const OFFSET_MINI_WALK: Array = [1.0, 7.5, 3.0, 0.0, 4.0, 4.0]
const OFFSET_MINI_ATTACK: Array = [0.0, 2.0, 1.5, 1.0]
const OFFSET_MINI_HURT: Array = [7.0, 0.0]
const OFFSET_MINI_DEATH: Array = [0.0, 11.5, 24.5, 24.5]
# 脚底锚点（本地像素）：20/scale - C，C 由切帧产物算出
const ANCHOR := {
	"idle": 43.41, "walk": 44.41, "attack": 45.91, "hurt": 41.91, "death": 41.91,
}
const OFFSETS := {
	"idle": OFFSET_MINI_IDLE, "walk": OFFSET_MINI_WALK, "attack": OFFSET_MINI_ATTACK,
	"hurt": OFFSET_MINI_HURT, "death": OFFSET_MINI_DEATH,
}

@export var max_hp: int = 40
@export var move_speed: float = 60.0        # 走向玩家的速度（比孢子菇快，配合 Boss 压迫感）
@export var stop_distance: float = 50.0     # 贴脸停
@export var detect_range: float = 400.0
@export var bullet_speed: float = 180.0
@export var bullet_life: float = 2.0
@export var bullet_damage: int = 10
@export var windup_time: float = 0.7
@export var recover_time: float = 0.4
@export var attack_cooldown: float = 0.9

enum State { IDLE, WINDUP, RECOVER, HURT, DEATH }

var hp: int = max_hp
var state: State = State.IDLE
var _alive := true
var _t := 0.0
var _cd := 0.0
var _facing := 1.0
var _anim := ""
var _anim_frame := 0
var _anim_t := 0.0

@onready var sprite: AnimatedSprite2D = $Sprite

func _ready() -> void:
	hp = max_hp
	add_to_group("enemies")
	add_to_group("attack_targets")
	_play("idle")
	# 头顶血条：精灵放大 2 倍后约 40px 宽、头顶在节点 y≈+2（物理脚底 FOOT_OFFSET=48）
	var bar := HP_BAR_SCRIPT.new()
	bar.setup(44.0, 2.0, 3.0)
	add_child(bar)

func _physics_process(delta: float) -> void:
	_advance_anim(delta)
	if not _alive:
		return
	if not is_on_floor():
		velocity.y += 980.0 * delta
	else:
		velocity.y = 0.0
	_cd = maxf(0.0, _cd - delta)

	var p := _nearest_player()
	if p != null:
		var dx := p.global_position.x - global_position.x
		if absf(dx) > 8.0:
			_facing = signf(dx)
		sprite.flip_h = _facing < 0.0
		var moving := absf(dx) > stop_distance
		velocity.x = _facing * move_speed if moving else 0.0
		if state == State.IDLE:
			_play("walk" if moving else "idle")
	else:
		velocity.x = 0.0
		_play("idle")

	match state:
		State.IDLE:
			if p != null and absf(p.global_position.x - global_position.x) <= detect_range and _cd <= 0.0:
				_enter_windup()
		State.WINDUP:
			_t += delta
			if _t >= windup_time:
				_fire_bullet()
				_enter_recover()
		State.RECOVER:
			_t += delta
			if _t >= recover_time:
				state = State.IDLE
				_t = 0.0
		State.HURT:
			pass

	move_and_slide()
	EnemySlope.align(self, delta, BODY_HALF_W, FOOT_OFFSET, FLOOR_MASK)

func _enter_windup() -> void:
	state = State.WINDUP
	_t = 0.0
	_show_frame("attack", 0)

func _enter_recover() -> void:
	state = State.RECOVER
	_t = 0.0
	_cd = attack_cooldown
	_show_frame("attack", 1)

func _fire_bullet() -> void:
	var bullet: Area2D = BULLET_SCENE.instantiate()
	bullet.set("damage_source", self)
	var parent: Node = get_tree().current_scene if get_tree().current_scene != null else self
	parent.add_child(bullet)
	bullet.global_position = to_global(Vector2(0.0, 24.0))
	var dir_x := _facing if not is_zero_approx(_facing) else 1.0
	bullet.setup(bullet_damage, bullet_speed, bullet_life, Vector2(dir_x, 0.0))
	print("[林精 %s] 吐出等离子弹（伤害 %d，速度 %.0f）" % [name, bullet_damage, bullet_speed])

func take_damage(amount: int, _source_pos: Vector2 = Vector2.ZERO, _attack_type: String = "") -> void:
	if not _alive:
		return
	hp = maxi(0, hp - amount)
	if hp <= 0:
		_die()
		return
	state = State.HURT
	_t = 0.0
	_play("hurt", true)
	var tm := get_tree().create_timer(0.2)
	tm.timeout.connect(func():
		if _alive:
			state = State.IDLE
			_t = 0.0)

func apply_root(duration: float) -> void:
	EnemyRoot.apply(self, duration)

func _die() -> void:
	_alive = false
	state = State.DEATH
	for c in get_children():
		if c is CollisionShape2D:
			(c as CollisionShape2D).set_deferred("disabled", true)
	_play("death", true)
	died.emit(ENEMY_ID, false)
	var tm := get_tree().create_timer(4.0 / 8.0 + 0.1)
	tm.timeout.connect(queue_free)

# --- 动画：由脚本推进，逐帧对齐脚底 ---
func _play(anim: String, restart := false) -> void:
	if not FRAMES.has_animation(anim):
		return
	if anim == _anim and not restart:
		return
	_anim = anim
	_anim_frame = 0
	_anim_t = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

func _show_frame(anim: String, idx: int) -> void:
	if not FRAMES.has_animation(anim):
		return
	_anim = anim
	_anim_frame = clampi(idx, 0, FRAMES.get_frame_count(anim) - 1)
	_anim_t = 0.0
	sprite.animation = anim
	sprite.pause()
	_apply_frame()

func _apply_frame() -> void:
	sprite.frame = _anim_frame
	var arr: Array = OFFSETS.get(_anim, [])
	if arr.is_empty():
		return
	var fi := clampi(_anim_frame, 0, arr.size() - 1)
	sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	sprite.offset.y = float(ANCHOR.get(_anim, 0.0)) + float(arr[fi])
	# 放大 2 倍后把每帧的显示底边精确压到物理脚底（节点 y + FOOT_OFFSET），脚底贴地不悬空
	var tex := FRAMES.get_frame_texture(_anim, _anim_frame) as AtlasTexture
	if tex != null:
		var bottom_local := (sprite.offset.y + tex.region.size.y * 0.5) * sprite.scale.y
		sprite.position.y = FOOT_OFFSET - bottom_local
	else:
		sprite.position.y = 0.0

func _advance_anim(delta: float) -> void:
	if _anim == "":
		return
	var count := FRAMES.get_frame_count(_anim)
	if count <= 1:
		return
	var fps := FRAMES.get_animation_speed(_anim)
	if fps <= 0.0:
		return
	_anim_t += delta
	var step := 1.0 / fps
	while _anim_t >= step:
		_anim_t -= step
		if _anim_frame + 1 >= count:
			if not FRAMES.get_animation_loop(_anim):
				_anim_frame = count - 1
				_apply_frame()
				return
			_anim_frame = 0
		else:
			_anim_frame += 1
		_apply_frame()

func _nearest_player() -> Node2D:
	# 玩家1与火狐灵宠（玩家2）都在 players 组，谁最近就选谁
	var best: Node2D = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("players"):
		if not n is Node2D:
			continue
		var d := global_position.distance_squared_to((n as Node2D).global_position)
		if d < best_d:
			best_d = d
			best = n
	if best != null:
		return best
	for n in get_tree().get_nodes_in_group("players"):
		if n is Node2D and n.name == "Player":
			return n
	return null

func get_behavior_name() -> String:
	return "追击吐弹" if state != State.DEATH else "死亡"
