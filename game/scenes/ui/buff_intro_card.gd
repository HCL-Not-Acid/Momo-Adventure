extends CanvasLayer

const EFFECTS := {
	&"hedgehog": {
		"title": "刺猬时间",
		"description": "敢打我？扎你一下！\n免疫伤害和受击打断。敌人打你多少，就把多少伤害还给它。",
		"icon": preload("res://assets/sprites/player/hud_buff_hedgehog.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_hedgehog.png"),
	},
	&"giant_stomp": {
		"title": "巨人踩踏",
		"description": "大靴子，出动！\n身形变成两倍大。跑起来或从空中落地，都会震出冲击波，每波造成 15 点伤害。",
		"icon": preload("res://assets/sprites/player/hud_buff_giant_stomp.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_giant_stomp.png"),
	},
	&"whirlwind_guard": {
		"title": "旋风护卫",
		"description": "两把小剑，绕圈巡逻！\n碰到怪物就砍 6 点伤害，同一只怪每半秒最多挨一剑。",
		"icon": preload("res://assets/sprites/player/hud_buff_whirlwind_guard.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_whirlwind_guard.png"),
	},
	&"rainbow_shield": {
		"title": "彩虹护盾",
		"description": "把彩虹穿在身上！\n免疫伤害和受击打断。挨打时护罩亮一下，最后 3 秒会闪烁提醒你。",
		"icon": preload("res://assets/sprites/player/hud_buff_rainbow_shield.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_rainbow_shield.png"),
	},
}

## 同一次游戏进程共用记录，切换关卡或重建玩家后也只介绍一次。
static var _seen_effects: Dictionary = {}

@onready var _overlay: Control = $Overlay
@onready var _card: Control = $Overlay/Card
@onready var _back: TextureRect = $Overlay/Card/Back
@onready var _front: TextureRect = $Overlay/Card/Front
@onready var _title: Label = $Overlay/Card/Front/Title
@onready var _icon: TextureRect = $Overlay/Card/Front/Icon
@onready var _description: Label = $Overlay/Card/Front/Description
@onready var _continue_button: Button = $Overlay/Card/Front/ContinueButton

var _owns_pause := false


func present_first_time(effect: StringName) -> void:
	if get_tree().paused or _seen_effects.has(effect) or not EFFECTS.has(effect):
		return

	var details: Dictionary = EFFECTS[effect]
	_back.texture = details["back"]
	_title.text = details["title"]
	_icon.texture = details["icon"]
	_description.text = "%s\n持续 20 秒。" % details["description"]

	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2.ONE
	_back.show()
	_front.hide()
	_continue_button.disabled = true
	_overlay.show()
	_seen_effects[effect] = true
	_owns_pause = true
	get_tree().paused = true

	var flip := create_tween()
	flip.tween_interval(0.30)
	flip.tween_property(_card, "scale:x", 0.02, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	flip.tween_callback(_show_front)
	flip.tween_property(_card, "scale:x", 1.0, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	flip.tween_callback(_enable_continue)


func _show_front() -> void:
	_back.hide()
	_front.show()


func _enable_continue() -> void:
	_continue_button.disabled = false


func _on_continue_pressed() -> void:
	if not _owns_pause or _continue_button.disabled:
		return
	_overlay.hide()
	_release_pause()


func _exit_tree() -> void:
	_release_pause()


func _release_pause() -> void:
	if _owns_pause:
		_owns_pause = false
		get_tree().paused = false
