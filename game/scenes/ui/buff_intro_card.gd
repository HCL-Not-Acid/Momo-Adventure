extends CanvasLayer

const PET_CARD_BACK := preload("res://assets/sprites/player/buff_card_front.png")
const EFFECTS := {
	&"hedgehog": {
		"title": "刺猬时间",
		"description": "敢打我？扎你一下！\n免疫伤害和受击打断。\n敌人打你多少，\n就把多少伤害还给它。",
		"icon": preload("res://assets/sprites/player/hud_buff_hedgehog.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_hedgehog.png"),
	},
	&"giant_stomp": {
		"title": "巨人踩踏",
		"description": "大靴子，出动！\n身形变成两倍大。\n跑动、落地震出冲击波，\n每波造成 15 点伤害。",
		"icon": preload("res://assets/sprites/player/hud_buff_giant_stomp.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_giant_stomp.png"),
	},
	&"whirlwind_guard": {
		"title": "旋风护卫",
		"description": "两把小剑，绕圈巡逻！\n碰到怪物就砍 6 点。\n同一只怪每半秒\n最多挨一剑。",
		"icon": preload("res://assets/sprites/player/hud_buff_whirlwind_guard.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_whirlwind_guard.png"),
	},
	&"rainbow_shield": {
		"title": "彩虹护盾",
		"description": "把彩虹穿在身上！\n推开怪物，挡住子弹。\n护盾期间免伤，\n最后 3 秒闪烁。",
		"icon": preload("res://assets/sprites/player/hud_buff_rainbow_shield.png"),
		"back": preload("res://assets/sprites/player/buff_card_back_rainbow_shield.png"),
	},
	&"pet_volley": {
		"title": "余火连发",
		"description": "一招连发三枚弹！\n普攻沿水平线依次射出，\n同一只怪每轮\n最多挨一次直击。",
		"icon": preload("res://assets/ui/hud_buff_pet_volley.png"),
		"back_tint": Color(0.55, 0.68, 0.31),
	},
	&"pet_splash": {
		"title": "一锅端",
		"description": "打中一个，炸开一圈！\n直击额外加 5 点。\n90 像素内的其他敌人\n每圈各挨 5 点。",
		"icon": preload("res://assets/ui/hud_buff_pet_splash.png"),
		"back_tint": Color(0.81, 0.48, 0.26),
	},
}

## 同一次游戏进程共用记录，切换关卡或重建玩家后也只介绍一次。
static var _seen_effects: Dictionary = {}

@onready var _overlay: Control = $Overlay
@onready var _card: Control = $Overlay/Card
@onready var _back: TextureRect = $Overlay/Card/Back
@onready var _back_badge: TextureRect = $Overlay/Card/Back/Badge
@onready var _front: TextureRect = $Overlay/Card/Front
@onready var _title: Label = $Overlay/Card/Front/Title
@onready var _icon: TextureRect = $Overlay/Card/Front/Icon
@onready var _description: RichTextLabel = $Overlay/Card/Front/Description
@onready var _continue_button: Button = $Overlay/Card/Front/ContinueButton

var _owns_pause := false
var _confirmed_frame := -2


func _input(event: InputEvent) -> void:
	if not _owns_pause or not event is InputEventKey:
		return
	if event.keycode not in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and event.physical_keycode not in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		return
	get_viewport().set_input_as_handled()
	if event.pressed and not event.echo and not _continue_button.disabled:
		_confirmed_frame = Engine.get_physics_frames()
		_on_continue_pressed()


func consumed_jump() -> bool:
	return Engine.get_physics_frames() <= _confirmed_frame + 1


func present_partner(species: String, icon: Texture2D) -> void:
	var key := StringName("partner_" + species)
	if get_tree().paused or _seen_effects.has(key):
		return
	var fox := species == "firefox"
	var pickup := Player2Keys.key_text(&"p2_pickup", false)
	var attack := Player2Keys.key_text(&"p2_attack", false).replace("[", "[lb]")
	var action := Player2Keys.key_text(&"p2_skill", false).replace("]", "[rb]")
	var controls := "[color=#27613c]← →[/color] 移动　[color=#27613c]↑[/color] 可跳两次\n"
	controls += "主键盘\n" if Player2Keys.compact else "小键盘\n"
	controls += "[color=#27613c]%s[/color] 拾取　[color=#27613c]%s[/color] 攻击\n" % [pickup, attack]
	var skill := "[color=#27613c]%s[/color] 地面冲刺\n踩火尾加速，强化三刀" % action if fox else "按住 [color=#27613c]%s[/color] 伸出藤蔓\n主角靠近按 [color=#27613c]W[/color] 攀爬！" % action
	_present(key, {
		"title": "火狐加入！" if fox else "苔藓团子加入！",
		"icon": icon, "back_tint": Color(0.94, 0.56, 0.28) if fox else Color(0.55, 0.68, 0.31),
		"description": controls + skill,
	})


func present_first_time(effect: StringName) -> void:
	if get_tree().paused or _seen_effects.has(effect) or not EFFECTS.has(effect):
		return

	var details: Dictionary = EFFECTS[effect].duplicate()
	details["description"] += "\n持续 20 秒。"
	_present(effect, details)


func _present(effect: StringName, details: Dictionary) -> void:
	_back.texture = details.get("back", PET_CARD_BACK)
	_back.self_modulate = details.get("back_tint", Color.WHITE)
	_back_badge.visible = details.has("back_tint")
	_back_badge.texture = details["icon"]
	_title.text = details["title"]
	_icon.texture = details["icon"]
	_description.text = "[center]%s[/center]" % details["description"]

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
	SfxManager.play("card_flip", null, 1.0, -3.0)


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
