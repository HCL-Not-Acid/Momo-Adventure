extends Control

const HUD_FRAME := preload("res://assets/ui/Hp bar.png")
const HEALTH_FILL := preload("res://assets/ui/red bar.png")
const ENERGY_FILL := preload("res://assets/ui/Blue bar.png")
const EXP_FILL := preload("res://assets/ui/yellow bar.png")
const PET_VOLLEY_ICON := preload("res://assets/ui/hud_buff_pet_volley.png")
const PET_SPLASH_ICON := preload("res://assets/ui/hud_buff_pet_splash.png")
const PET_ORB_SIZE := Vector2(54.0, 54.0)
const PET_ORB_OFFSET := Vector2(30, -7)
const PickupInteraction := preload("res://scenes/player/pickup_interaction.gd")
const ENERGY_SEGMENT_COUNT := 10
const BUFF_ICON_GAP := 6.0
const BUFF_TIMERS := {
	&"hedgehog": &"hedgehog_time_remaining",
	&"giant_stomp": &"giant_time_remaining",
	&"whirlwind_guard": &"guard_time_remaining",
	&"rainbow_shield": &"shield_time_remaining",
}
const HEALTH_IDLE_WAVE := 0.012
const HEALTH_LIQUID_SHADER := """
shader_type canvas_item;
uniform float fill_ratio : hint_range(0.0, 1.0) = 1.0;
uniform float pulse = 0.0;
uniform float wave_phase = 0.0;
uniform float wave_strength = 0.0;
uniform bool rear_orb = false;
uniform bool orange_liquid = false;
uniform vec2 rear_orb_size;
uniform vec2 rear_orb_offset;


vec4 draw_pet_orb(vec2 pixel, float surface) {
	vec2 uv = pixel / rear_orb_size;
	float radius = distance(uv, vec2(0.5));
	if (radius >= 0.49) {
		return vec4(0.0);
	}
	if (radius >= 0.47 || (radius >= 0.42 && uv.y >= 0.64)) {
		return vec4(0.10, 0.07, 0.09, 1.0);
	}
	if (radius >= 0.44) {
		return vec4(0.50, 0.40, 0.34, 1.0);
	}
	if (radius >= 0.42) {
		return vec4(0.24, 0.19, 0.20, 1.0);
	}
	if (fill_ratio <= 0.0 || uv.y < surface) {
		return vec4(0.0);
	}
	if (distance(uv, vec2(0.74, 0.24)) < 0.045) {
		return vec4(0.95, 0.98, 0.88, 1.0);
	}
	float light_distance = distance(uv, vec2(0.70, 0.28));
	if (light_distance < 0.13) {
		return orange_liquid ? vec4(1.0, 0.70, 0.27, 1.0) : vec4(0.58, 0.78, 0.36, 1.0);
	}
	if (light_distance < 0.25) {
		return orange_liquid ? vec4(0.96, 0.45, 0.10, 1.0) : vec4(0.33, 0.62, 0.27, 1.0);
	}
	if (light_distance < 0.39) {
		return orange_liquid ? vec4(0.73, 0.26, 0.06, 1.0) : vec4(0.18, 0.45, 0.21, 1.0);
	}
	return orange_liquid ? vec4(0.44, 0.13, 0.03, 1.0) : vec4(0.09, 0.28, 0.15, 1.0);
}

void fragment() {
	float surface = 1.0 - fill_ratio;
	if (rear_orb) {
		// 火狐血球藏在主角血球后方，按露出的高度显示液面。
		surface = mix(0.08, orange_liquid ? 0.67 : 0.92, surface);
	}
	if (fill_ratio < 0.999) {
		surface += sin(UV.x * 10.0 + wave_phase) * wave_strength;
	}
	if (rear_orb) {
		vec2 pixel = floor(UV * rear_orb_size) + vec2(0.5);
		if (distance(pixel + rear_orb_offset, vec2(32.0)) < 31.0) {
			discard;
		}
		COLOR = draw_pet_orb(pixel, surface);
	} else {
		vec4 liquid = texture(TEXTURE, UV) * COLOR;
		if (fill_ratio <= 0.0 || UV.y < surface) {
			liquid.a = 0.0;
		}
		COLOR = liquid;
	}
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 0.84, 0.55), pulse);
}
"""

@onready var player_panel: Node2D = $PlayerPanel
@onready var pet_panel: Node2D = $PetPanel
@onready var player_level_label: Label = $PlayerPanel/LevelLabel
@onready var _buff_icons: Dictionary = {
	&"hedgehog": $PlayerPanel/HedgehogBuff,
	&"giant_stomp": $PlayerPanel/GiantStompBuff,
	&"whirlwind_guard": $PlayerPanel/WhirlwindGuardBuff,
	&"rainbow_shield": $PlayerPanel/RainbowShieldBuff,
}
@onready var _buff_row_start: Vector2 = $PlayerPanel/HedgehogBuff.position

var player_bars: Dictionary
var pet_bars: Dictionary
var _pickup_prompts: Array[Label] = []
var _player: Node
var _pet_manager: Node
var _buff_pet: MossPlayer2
var _pet_volley_icon: TextureRect
var _pet_splash_icon: TextureRect
var _health_fills: Array[Dictionary] = []
var _shown_level := 0
var _level_flash := 0.0
var _overlap_tags: Array[Label] = []
var _wave_phase := 0.0
var _active_buff_order: Array[StringName] = []
var _liquid_shader := Shader.new()
var _energy_feedback: Node2D
var _energy_hint: Label
var _energy_flash_left := 0.0
var _energy_required := 0
var _energy_maximum := 100


func _ready() -> void:
	_liquid_shader.code = HEALTH_LIQUID_SHADER
	player_bars = _create_status_panel(player_panel)
	_create_energy_feedback(player_bars["energy"])
	_add_player_tag(player_panel, "P1")
	pet_panel.position = player_panel.position
	pet_bars = _create_pet_status_panel(pet_panel)
	_add_player_tag(pet_panel, "P2")
	_create_pickup_prompts()
	for i in 2:
		var tag := Label.new()
		tag.text = "P%d ▾" % (i + 1)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_theme_font_size_override("font_size", 11)
		tag.add_theme_color_override("font_color", Color("ffe391") if i == 0 else Color("90ff97"))
		tag.add_theme_color_override("font_outline_color", Color("231529"))
		tag.add_theme_constant_override("outline_size", 4)
		tag.hide()
		add_child(tag)
		_overlap_tags.append(tag)
	_pet_volley_icon = _create_pet_buff_icon("VolleyBuff", PET_VOLLEY_ICON)
	_pet_splash_icon = _create_pet_buff_icon("SplashBuff", PET_SPLASH_ICON)
	_health_fills = [player_bars["health"], pet_bars["health"]]
	pet_panel.hide()
	_update_buff_status()
	call_deferred("_bind_existing_player")


## 双人 HUD 的玩家标识：伙伴加入时 P2 跟随右上方的小球
func _add_player_tag(panel: Node2D, text: String) -> void:
	var tag := Label.new()
	tag.name = "PlayerTag"
	tag.text = text
	tag.position = Vector2(19, 36) if panel == player_panel else Vector2(55, 10)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.z_index = 3
	tag.size = Vector2(24.0, 14.0)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_font_size_override("font_size", 10)
	tag.add_theme_color_override("font_color", Color(1, 0.95, 0.78, 1))
	tag.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 1))
	tag.add_theme_constant_override("outline_size", 3)
	panel.add_child(tag)


func _create_pickup_prompts() -> void:
	for i in 2:
		var hint := Label.new()
		hint.name = "PickupPrompt%d" % (i + 1)
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", Color("ffe6a3") if i == 0 else Color("b8ffe2"))
		hint.add_theme_color_override("font_outline_color", Color("20141a"))
		hint.add_theme_constant_override("outline_size", 4)
		hint.hide()
		add_child(hint)
		_pickup_prompts.append(hint)


## 拾取提示锚定在对应掉落物的正下方（物品世界坐标→HUD 局部坐标）。
## 每帧更新但不取整、不节流；相机移动时文字随物品一起平滑移动，
## 相对物品始终静止，不会闪烁/突然跳动。
func _update_pickup_prompts() -> void:
	var hero := _player as CharacterBody2D
	var first: Node2D
	var second: Node2D
	if is_instance_valid(hero):
		first = PickupInteraction.nearest(hero, hero.global_position + Vector2.DOWN * hero.BODY_FEET_OFFSET, false)
	if is_instance_valid(_buff_pet):
		second = PickupInteraction.nearest(_buff_pet, _buff_pet.global_position, true)
	var pickup_key := Player2Keys.key_text(&"p2_pickup")
	_place_prompt(_pickup_prompts[0], first, "[E/%s] 拾取" % pickup_key if first == second else "[E] 拾取")
	_place_prompt(_pickup_prompts[1], second if first != second else null, "[%s] 拾取" % pickup_key)


## 提示锚定到物品正下方；首次出现直接定位，之后每帧跟随（不取整，平滑无闪烁）。
func _place_prompt(hint: Label, item: Node2D, message: String) -> void:
	hint.visible = item != null
	if not item:
		hint.remove_meta("anchor_item")
		return
	if hint.text != message:
		hint.text = message
		hint.reset_size()
	var point := get_global_transform_with_canvas().affine_inverse() * item.get_global_transform_with_canvas().origin
	# 物品正下方：水平居中、竖直在物品原点下方一点（掉落物原点在脚底/地面）
	var target := Vector2(point.x - hint.size.x * 0.5, point.y + 6.0)
	target.x = clampf(target.x, 4, size.x - hint.size.x - 4)
	target.y = clampf(target.y, 4, size.y - hint.size.y - 4)
	# 换了物品或刚出现：直接定位，避免从旧物品位置滑过来造成"突然移动"
	if not hint.has_meta("anchor_item") or hint.get_meta("anchor_item") != item.get_instance_id():
		hint.position = target
		hint.set_meta("anchor_item", item.get_instance_id())
	else:
		hint.position = target


func _process(delta: float) -> void:
	_update_pickup_prompts()   # 每帧锚定到物品位置，消除闪烁
	_energy_flash_left = maxf(0.0, _energy_flash_left - delta)
	_energy_hint.visible = _energy_flash_left > 0.0 and is_instance_valid(_player) and not bool(_player.get("dead"))
	_energy_feedback.queue_redraw()
	_update_buff_status()
	_update_pet_buff_status()
	_update_overlap_tags()
	if _level_flash > 0.0:
		_level_flash = maxf(0.0, _level_flash - delta)
		var pop := sin(PI * _level_flash / 0.45)
		player_level_label.scale = Vector2.ONE * (1.0 + 0.20 * pop)
	_wave_phase += delta * 13.0
	for health_data in _health_fills:
		var displayed: float = move_toward(float(health_data["displayed"]), float(health_data["target"]), delta * 0.7)
		var wave: float = move_toward(float(health_data["wave"]), 0.0, delta * 0.04)
		health_data["displayed"] = displayed
		health_data["wave"] = wave
		_render_health_fill(health_data, HEALTH_IDLE_WAVE + wave)


func _create_status_panel(panel: Node2D) -> Dictionary:
	var health := _create_health_liquid(panel, HEALTH_FILL, Rect2(1.0, 4.0, 58.0, 56.0), "HealthFill")
	var health_label := _create_health_label(panel, Vector2(1, 46), 58.0)

	var exp_bar := TextureProgressBar.new()
	exp_bar.name = "ExpFill"
	exp_bar.position = Vector2(66.0, 47.0)
	exp_bar.size = Vector2(40.0, 6.0)
	exp_bar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	exp_bar.texture_progress = EXP_FILL
	exp_bar.fill_mode = TextureProgressBar.FILL_LEFT_TO_RIGHT
	exp_bar.z_index = 2
	panel.add_child(exp_bar)

	var frame := Sprite2D.new()
	frame.name = "StatusFrame"
	frame.centered = false
	frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.texture = HUD_FRAME
	frame.z_index = 1
	panel.add_child(frame)

	var energy_bar := TextureProgressBar.new()
	energy_bar.name = "EnergyFill"
	energy_bar.position = Vector2(65.0, 54.0)
	energy_bar.size = Vector2(49.0, 6.0)
	energy_bar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	energy_bar.texture_progress = ENERGY_FILL
	energy_bar.fill_mode = TextureProgressBar.FILL_LEFT_TO_RIGHT
	panel.add_child(energy_bar)
	return {
		"health": {"node": health, "label": health_label, "displayed": 1.0, "target": 1.0, "wave": 0.0},
		"exp": exp_bar,
		"energy": energy_bar,
	}


func _create_energy_feedback(bar: TextureProgressBar) -> void:
	_energy_feedback = Node2D.new()
	_energy_feedback.name = "EnergyFeedback"
	_energy_feedback.position = bar.position
	_energy_feedback.z_index = 2
	_energy_feedback.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_energy_feedback.draw.connect(_draw_energy_feedback)
	player_panel.add_child(_energy_feedback)
	_energy_hint = Label.new()
	_energy_hint.position = Vector2(-2, -39)
	_energy_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_energy_hint.add_theme_font_size_override("font_size", 10)
	_energy_hint.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))
	_energy_hint.add_theme_constant_override("outline_size", 3)
	_energy_hint.hide()
	_energy_feedback.add_child(_energy_hint)


func _draw_energy_feedback() -> void:
	if not is_instance_valid(_player) or bool(_player.get("dead")) or not _player.has_method("get_stamina_recovery_progress"):
		return
	var bar: TextureProgressBar = player_bars["energy"]
	var texture_size := ENERGY_FILL.get_size()
	if bar.value < bar.max_value:
		var recovery := float(_player.call("get_stamina_recovery_progress"))
		var track := Rect2(0, texture_size.y + 1, texture_size.x, 1)
		_energy_feedback.draw_rect(track, Color(0.1, 0.19, 0.26))
		track.size.x = floorf(texture_size.x * recovery)
		if track.size.x > 0:
			_energy_feedback.draw_rect(track, Color(0.47, 0.85, 1.0))
	if not _energy_hint.visible or fmod(_energy_flash_left, 0.25) < 0.08:
		return
	var start_x := roundf(texture_size.x * bar.value / bar.max_value)
	var end_x := roundf(texture_size.x * float(_energy_required) / _energy_maximum)
	if start_x < end_x:
		var missing := Rect2(start_x, 0, end_x - start_x, texture_size.y)
		_energy_feedback.draw_texture_rect_region(ENERGY_FILL, missing, missing, Color(0.95, 0.89, 0.7, 0.75))


func _create_pet_status_panel(panel: Node2D) -> Dictionary:
	var orb := _create_health_liquid(panel, HEALTH_FILL, Rect2(PET_ORB_OFFSET, PET_ORB_SIZE), "PetOrb")
	var health_label := _create_health_label(panel, Vector2(55, -8), 43.0)
	orb.z_index = -1
	var orb_material := orb.material as ShaderMaterial
	orb_material.set_shader_parameter("rear_orb", true)
	orb_material.set_shader_parameter("rear_orb_size", PET_ORB_SIZE)
	orb_material.set_shader_parameter("rear_orb_offset", PET_ORB_OFFSET)
	return {
		"health": {"node": orb, "label": health_label, "displayed": 1.0, "target": 1.0, "wave": 0.0},
	}


func _create_health_label(panel: Node2D, pos: Vector2, width: float) -> Label:
	var label := Label.new()
	label.name = "HealthValue"
	label.position = pos
	label.size = Vector2(width, 12)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 4
	label.add_theme_font_size_override("font_size", 9)
	label.add_theme_color_override("font_color", Color("fff1cf"))
	label.add_theme_color_override("font_outline_color", Color("321c20"))
	label.add_theme_constant_override("outline_size", 3)
	panel.add_child(label)
	return label


func _create_health_liquid(panel: Node2D, texture: Texture2D, rect: Rect2, node_name: String) -> TextureRect:
	var health := TextureRect.new()
	health.name = node_name
	health.position = rect.position
	health.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	health.stretch_mode = TextureRect.STRETCH_SCALE
	health.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	health.texture = texture
	health.size = rect.size
	health.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var liquid_material := ShaderMaterial.new()
	liquid_material.shader = _liquid_shader
	health.material = liquid_material
	panel.add_child(health)
	return health


func _bind_existing_player() -> void:
	# 测试场景重开时，旧玩家可能仍在本帧队列释放中；
	# 如果已经显式绑定了新玩家，不要再从 players 组里捞到旧对象覆盖 HUD 状态。
	if is_instance_valid(_player):
		return
	var existing := get_tree().get_first_node_in_group("players")
	if existing != null:
		bind_player(existing)


func bind_player(player: Node) -> void:
	if not is_instance_valid(player) or _player == player:
		return
	if is_instance_valid(_player) and _player.is_connected("rainbow_effect_acquired", _on_rainbow_effect_acquired):
		_player.disconnect("rainbow_effect_acquired", _on_rainbow_effect_acquired)
	if is_instance_valid(_player):
		if _player.is_connected("stamina_insufficient", _on_stamina_insufficient):
			_player.disconnect("stamina_insufficient", _on_stamina_insufficient)
		if _player.is_connected("stamina_changed", _update_player_energy):
			_player.disconnect("stamina_changed", _update_player_energy)
	_energy_flash_left = 0.0
	_active_buff_order.clear()
	_player = player
	_connect_if_available(player, "health_changed", _update_player_health)
	_connect_if_available(player, "stamina_changed", _update_player_energy)
	_connect_if_available(player, "stamina_insufficient", _on_stamina_insufficient)
	_connect_if_available(player, "inventory_changed", _on_inventory_changed)
	_connect_if_available(player, "level_changed", _on_level_changed)
	_connect_if_available(player, "rainbow_effect_acquired", _on_rainbow_effect_acquired)
	_set_health_immediately(player_bars["health"], int(player.get("health")), int(player.get("max_health")))
	_update_player_energy(float(player.get("stamina")), 100.0)
	if player.has_method("get_level_info"):
		var info: Dictionary = player.call("get_level_info")
		_shown_level = int(info["level"])
		_on_level_changed(int(info["level"]), int(info["xp"]), int(info["required"]))
	_bind_pet_manager(player)
	_update_buff_status()


func _on_rainbow_effect_acquired(_effect: StringName) -> void:
	_update_buff_status()


func _update_buff_status() -> void:
	var has_player := is_instance_valid(_player) and not _player.is_queued_for_deletion()
	for effect: StringName in BUFF_TIMERS:
		var icon: TextureRect = _buff_icons[effect]
		var remaining := float(_player.get(BUFF_TIMERS[effect])) if has_player else 0.0
		icon.visible = remaining > 0.0
		if not icon.visible:
			_active_buff_order.erase(effect)
			continue
		if not _active_buff_order.has(effect):
			_active_buff_order.append(effect)
		var time_label: Label = icon.get_node("TimeLabel")
		_style_buff_timer(icon, time_label, remaining)

	var next_position := _buff_row_start
	for effect in _active_buff_order:
		var icon: TextureRect = _buff_icons[effect]
		icon.position = next_position
		next_position.x += icon.size.x + BUFF_ICON_GAP


func _connect_if_available(target: Node, signal_name: StringName, callback: Callable) -> void:
	if target.has_signal(signal_name) and not target.is_connected(signal_name, callback):
		target.connect(signal_name, callback)


func _set_bar(bar: TextureProgressBar, current: float, maximum: float) -> void:
	bar.max_value = maxf(1.0, maximum)
	bar.value = clampf(current, 0.0, bar.max_value)


func _set_energy(bar: TextureProgressBar, current: float, maximum: float) -> void:
	var ratio := clampf(current / maxf(1.0, maximum), 0.0, 1.0)
	var filled_cells := floori(ratio * ENERGY_SEGMENT_COUNT)
	bar.max_value = ENERGY_SEGMENT_COUNT
	bar.value = filled_cells


func _update_player_health(current: int, maximum: int) -> void:
	_set_health(player_bars["health"], current, maximum)


func _update_player_energy(current: float, maximum: float) -> void:
	_set_energy(player_bars["energy"], current, maximum)
	if _energy_flash_left > 0.0:
		if current >= _energy_required:
			_energy_flash_left = 0.0
			_energy_hint.hide()
		else:
			_energy_hint.text = "精力差 %d" % (_energy_required - current)


func _on_stamina_insufficient(required: int, maximum: int) -> void:
	_energy_required = required
	_energy_maximum = maximum
	_energy_flash_left = 0.8
	_energy_hint.text = "精力差 %d" % (required - int(_player.get("stamina")))
	_energy_hint.show()


func _on_inventory_changed(_coins: int, xp: int, _potions_used: int) -> void:
	var required := 1.0
	if is_instance_valid(_player) and _player.has_method("get_level_info"):
		required = maxf(1.0, float(_player.call("get_level_info")["required"]))
	_set_bar(player_bars["exp"], xp, required)


func _on_level_changed(level: int, xp: int, required: int) -> void:
	if _shown_level > 0 and level > _shown_level:
		player_level_label.pivot_offset = player_level_label.size * 0.5
		_level_flash = 0.45
	_shown_level = level
	player_level_label.text = "Lv.%d" % level
	_set_bar(player_bars["exp"], xp, required if required > 0 else 1)


func _bind_pet_manager(player: Node) -> void:
	_pet_manager = player.get_node_or_null("PetManager")
	if not is_instance_valid(_pet_manager):
		return
	_connect_if_available(_pet_manager, "pet_spawned", _on_pet_spawned)
	var active_pet: Node = _pet_manager.get("active_pet")
	if is_instance_valid(active_pet) and active_pet is MossPlayer2:
		_on_pet_spawned(active_pet)


func _on_pet_spawned(pet: Node2D) -> void:
	if not is_instance_valid(pet) or not pet is MossPlayer2:
		return
	_buff_pet = pet
	var orb := pet_bars["health"]["node"] as TextureRect
	_energy_hint.position = Vector2(56, -5)
	(orb.material as ShaderMaterial).set_shader_parameter("orange_liquid", pet is FirefoxPlayer2)
	pet_panel.show()
	_connect_if_available(pet, "health_changed", _update_pet_health)
	_set_health_immediately(pet_bars["health"], int(pet.get("health")), int(pet.get("max_health")))


func _create_pet_buff_icon(icon_name: String, texture: Texture2D) -> TextureRect:
	var icon := TextureRect.new()
	icon.name = icon_name
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.size = Vector2(18.0, 18.0)
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.z_index = 4
	var timer := Label.new()
	timer.name = "TimeLabel"
	timer.position = Vector2(-5.0, 19.0)
	timer.size.x = 28.0
	timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timer.add_theme_color_override("font_color", Color(1.0, 0.95, 0.78))
	timer.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04))
	timer.add_theme_font_size_override("font_size", 10)
	timer.add_theme_constant_override("outline_size", 3)
	icon.add_child(timer)
	pet_panel.add_child(icon)
	icon.hide()
	return icon


func _update_pet_buff_status() -> void:
	var active := is_instance_valid(_buff_pet) and not _buff_pet.dead
	_pet_volley_icon.visible = active and _buff_pet.has_volley()
	_pet_splash_icon.visible = active and _buff_pet.splash_remaining > 0.0
	if not active:
		return
	var origin := Vector2(91, 2)
	_pet_volley_icon.position = origin
	_pet_splash_icon.position = origin + Vector2(18 + BUFF_ICON_GAP, 0) if _pet_volley_icon.visible else origin
	if _pet_volley_icon.visible:
		_style_buff_timer(_pet_volley_icon, _pet_volley_icon.get_node("TimeLabel"), _buff_pet.volley_remaining)
	if _pet_splash_icon.visible:
		_style_buff_timer(_pet_splash_icon, _pet_splash_icon.get_node("TimeLabel"), _buff_pet.splash_remaining)


func _update_pet_health(current: int, maximum: int) -> void:
	_set_health(pet_bars["health"], current, maximum)


func _set_health(health_data: Dictionary, current: float, maximum: float) -> void:
	(health_data["label"] as Label).text = "%d/%d" % [int(current), int(maximum)]
	var ratio := clampf(current / maxf(1.0, maximum), 0.0, 1.0)
	var previous: float = health_data["target"]
	health_data["target"] = ratio
	if not is_equal_approx(ratio, previous):
		health_data["wave"] = 0.06


func _set_health_immediately(health_data: Dictionary, current: float, maximum: float) -> void:
	(health_data["label"] as Label).text = "%d/%d" % [int(current), int(maximum)]
	var ratio := clampf(float(current) / maxf(1.0, float(maximum)), 0.0, 1.0)
	health_data["displayed"] = ratio
	health_data["target"] = ratio
	health_data["wave"] = 0.0
	_render_health_fill(health_data, HEALTH_IDLE_WAVE)


func _render_health_fill(health_data: Dictionary, wave_strength: float) -> void:
	var displayed: float = health_data["displayed"]
	var health_material := (health_data["node"] as TextureRect).material as ShaderMaterial
	var ratio: float = health_data["target"]
	var pulse := 0.0
	if ratio > 0.0 and ratio <= 0.25:
		pulse = 0.17 * (1.0 - cos(_wave_phase * 0.5))
	if health_data["node"] == player_bars["health"]["node"] and _level_flash > 0.0:
		pulse = maxf(pulse, 0.55 * sin(PI * _level_flash / 0.45))
	health_material.set_shader_parameter("pulse", pulse)
	health_material.set_shader_parameter("fill_ratio", displayed)
	health_material.set_shader_parameter("wave_phase", _wave_phase)
	health_material.set_shader_parameter("wave_strength", wave_strength)


func _style_buff_timer(icon: TextureRect, label: Label, remaining: float) -> void:
	label.text = "%ds" % ceili(remaining)
	label.modulate = Color("ffd098") if remaining <= 3.0 else (Color("fff1a5") if remaining <= 5.0 else Color.WHITE)
	var alpha := 1.0
	if remaining <= 3.0:
		alpha = 0.78 + 0.22 * cos(TAU * remaining * 2.0)
	icon.modulate.a = alpha * clampf(remaining / 0.22, 0.0, 1.0)


func _update_overlap_tags() -> void:
	var hero := _player as Node2D
	var active := is_instance_valid(hero) and is_instance_valid(_buff_pet)
	if active:
		active = not hero.get("dead") and not _buff_pet.dead
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	if active:
		a = hero.get_global_transform_with_canvas().origin
		b = _buff_pet.get_global_transform_with_canvas().origin
		active = absf(a.x - b.x) < 32.0 and absf(a.y - b.y) < 38.0
	for tag in _overlap_tags:
		tag.visible = active
	if not active:
		return
	var first_left := a.x <= b.x
	var side := -1.0 if first_left else 1.0
	var giant_offset := 45.0 if float(hero.get("giant_time_remaining")) > 0.0 else 0.0
	var view_size := get_viewport().get_visible_rect().size
	_place_overlap_tag(_overlap_tags[0], a + Vector2(side * 14.0, -52.0 - giant_offset), view_size)
	_overlap_tags[1].add_theme_color_override("font_color", Color("ffc083") if _buff_pet is FirefoxPlayer2 else Color("90ff97"))
	_place_overlap_tag(_overlap_tags[1], b + Vector2(-side * 14.0, -49.0), view_size)


func _place_overlap_tag(tag: Label, anchor: Vector2, view_size: Vector2) -> void:
	tag.position = Vector2(
		clampf(anchor.x - tag.size.x * 0.5, 3.0, view_size.x - tag.size.x - 3.0),
		clampf(anchor.y, 3.0, view_size.y - tag.size.y - 3.0)
	).round()
