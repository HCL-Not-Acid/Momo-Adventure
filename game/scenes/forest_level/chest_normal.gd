class_name ChestNormal
extends Node2D
## 普通宝箱交互脚本
##
## 挂载节点：chest_normal.tscn 的根节点 ChestNormal
## 子节点结构：
##   - Area2D（子节点 CollisionShape2D，交互触发区域）
##   - Sprite2D（显示宝箱精灵）
## 素材：res://game/assets/backgrounds/chest.png（横向精灵表，共 4 帧）
##   帧 0 = 关闭 | 帧 1 = 准备打开 | 帧 2 = 打开 | 帧 3 = 打开发光
##
## 机制：
##   1) 玩家进入 Area2D 范围 → 显示【按E打开】提示；
##   2) 在范围内按下 E（输入动作 interact）→ 顺序播放 4 帧开启动画；
##   3) 只能打开一次，开完不再响应交互；
##   4) 金币生成逻辑预留 _give_reward() 注释位置，后续扩展。

signal opened(chest: ChestNormal)

const FRAME_CLOSED := 0
const FRAME_READY := 1
const FRAME_OPEN := 2
const FRAME_GLOW := 3

@export var hint_text: String = "按E打开"
@export var hint_offset: Vector2 = Vector2(0, -44)
## 每帧动画时长（秒）
@export var frame_duration: float = 0.18
## 交互感应区尺寸（自动贴着 Sprite 中心摆放）
@export var sensor_size: Vector2 = Vector2(48, 48)

@onready var _area: Area2D = $Area2D
@onready var _sprite: Sprite2D = $Sprite2D

var _is_opened := false
var _player_in_range := false
var _hint: Label


func _ready() -> void:
	# 横向精灵表：4 帧
	_sprite.hframes = 4
	_sprite.frame = FRAME_CLOSED

	# 让交互感应区贴着 Sprite，而不是留在默认原点
	_fit_sensor()

	_hint = _create_hint()
	_hint.visible = false

	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)


func _unhandled_input(event: InputEvent) -> void:
	if _is_opened or not _player_in_range:
		return
	if event.is_action_pressed("interact"):
		open()


## 打开宝箱（只会生效一次）
func open() -> void:
	if _is_opened:
		return
	_is_opened = true
	_hint.visible = false
	_play_open_animation()


func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("players"):
		return
	_player_in_range = true
	if not _is_opened:
		_hint.visible = true


func _on_body_exited(body: Node2D) -> void:
	if not body.is_in_group("players"):
		return
	_player_in_range = false
	_hint.visible = false


## 播放开启动画：顺序播放 4 帧（关闭 → 准备打开 → 打开 → 打开发光）
func _play_open_animation() -> void:
	var tween := create_tween()
	tween.tween_callback(_set_frame.bind(FRAME_CLOSED))
	tween.tween_interval(frame_duration)
	tween.tween_callback(_set_frame.bind(FRAME_READY))
	tween.tween_interval(frame_duration)
	tween.tween_callback(_set_frame.bind(FRAME_OPEN))
	tween.tween_interval(frame_duration)
	tween.tween_callback(_set_frame.bind(FRAME_GLOW))
	tween.tween_callback(_on_open_animation_finished)


func _set_frame(frame: int) -> void:
	_sprite.frame = frame


func _on_open_animation_finished() -> void:
	opened.emit(self)
	_give_reward()


## 将 Area2D 的碰撞形状对齐到 Sprite 中心，尺寸用 sensor_size
## （运行时生成新形状，不依赖场景文件里 CollisionShape2D 的设置）
func _fit_sensor() -> void:
	var shape := _area.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape == null:
		return
	var rect := RectangleShape2D.new()
	rect.size = sensor_size
	shape.shape = rect
	shape.position = _sprite.position


## 奖励生成接口（预留）：金币/道具生成逻辑后续在此补充
## 例如：预加载金币场景 -> 实例化 -> 设置位置 -> add_child 到关卡
func _give_reward() -> void:
	# TODO: 在这里实现金币生成逻辑
	pass


## 运行时创建【按E打开】提示 Label（无需在编辑器中手动添加节点）
## 提示以 Sprite 正上方为中心，hint_offset 为相对 Sprite 的偏移
func _create_hint() -> Label:
	var label := Label.new()
	label.name = "InteractHint"
	label.text = hint_text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size = Vector2(160, 20)
	label.position = _sprite.position + Vector2(
		hint_offset.x - label.size.x * 0.5,
		hint_offset.y - label.size.y * 0.5)

	var settings := LabelSettings.new()
	settings.font_size = 12
	settings.outline_size = 4
	settings.outline_color = Color.BLACK
	label.label_settings = settings

	add_child(label)
	return label
