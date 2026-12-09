extends Control

const HUD_FRAME := preload("res://assets/ui/Hp bar.png")
const HEALTH_FILL := preload("res://assets/ui/red bar.png")
const ENERGY_FILL := preload("res://assets/ui/Blue bar.png")
const EXP_FILL := preload("res://assets/ui/yellow bar.png")
const ENERGY_SEGMENT_COUNT := 10
const HEALTH_IDLE_WAVE := 0.012
const HEALTH_LIQUID_SHADER := """
shader_type canvas_item;
uniform float fill_ratio : hint_range(0.0, 1.0) = 1.0;
uniform float wave_phase = 0.0;
uniform float wave_strength = 0.0;
void fragment() {
	vec4 liquid = texture(TEXTURE, UV) * COLOR;
	float surface = 1.0 - fill_ratio;
	if (fill_ratio < 0.999) {
		surface += sin(UV.x * 10.0 + wave_phase) * wave_strength;
	}
	if (UV.y < surface) {
		liquid.a = 0.0;
	}
	COLOR = liquid;
}
"""

@onready var player_panel: Node2D = $PlayerPanel
@onready var pet_panel: Node2D = $PetPanel
@onready var player_level_label: Label = $PlayerPanel/LevelLabel
@onready var hedgehog_icon: TextureRect = $PlayerPanel/HedgehogBuff
@onready var hedgehog_time_label: Label = $PlayerPanel/HedgehogBuff/TimeLabel
var _hedgehog_display_seconds := -1
@onready var giant_icon: TextureRect = $PlayerPanel/GiantStompBuff
@onready var giant_time_label: Label = $PlayerPanel/GiantStompBuff/TimeLabel
var _giant_display_seconds := -1
@onready var guard_icon: TextureRect = $PlayerPanel/WhirlwindGuardBuff
@onready var guard_time_label: Label = $PlayerPanel/WhirlwindGuardBuff/TimeLabel
var _guard_display_seconds := -1
@onready var shield_icon: TextureRect = $PlayerPanel/RainbowShieldBuff
@onready var shield_time_label: Label = $PlayerPanel/RainbowShieldBuff/TimeLabel
var _shield_display_seconds := -1

var player_bars: Dictionary
var pet_bars: Dictionary
var _player: Node
var _pet_manager: Node
var _health_fills: Array[Dictionary] = []
var _wave_phase := 0.0


func _ready() -> void:
	player_bars = _create_status_panel(player_panel)
	pet_bars = _create_status_panel(pet_panel)
	_health_fills = [player_bars["health"], pet_bars["health"]]
	pet_panel.hide()
	call_deferred("_bind_existing_player")


func _process(delta: float) -> void:
	_update_hedgehog_status()
	_update_giant_status()
	_update_guard_status()
	_update_shield_status()
	_wave_phase += delta * 13.0
	for health_data in _health_fills:
		var bar: TextureRect = health_data["node"]
		var health_material := bar.material as ShaderMaterial
		var displayed: float = move_toward(float(health_data["displayed"]), float(health_data["target"]), delta * 0.7)
		var wave: float = move_toward(float(health_data["wave"]), 0.0, delta * 0.04)
		health_data["displayed"] = displayed
		health_data["wave"] = wave
		health_material.set_shader_parameter("fill_ratio", displayed)
		health_material.set_shader_parameter("wave_phase", _wave_phase)
		health_material.set_shader_parameter("wave_strength", 0.0 if displayed >= 0.999 else HEALTH_IDLE_WAVE + wave)


func _create_status_panel(panel: Node2D) -> Dictionary:
	var health := TextureRect.new()
	health.name = "HealthFill"
	health.position = Vector2(1.0, 4.0)
	health.size = Vector2(58.0, 56.0)
	health.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	health.stretch_mode = TextureRect.STRETCH_SCALE
	health.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	health.texture = HEALTH_FILL
	var liquid_shader := Shader.new()
	liquid_shader.code = HEALTH_LIQUID_SHADER
	var liquid_material := ShaderMaterial.new()
	liquid_material.shader = liquid_shader
	health.material = liquid_material
	panel.add_child(health)

	var exp_bar := TextureProgressBar.new()
	exp_bar.name = "ExpFill"
	exp_bar.position = Vector2(66.0, 47.0)
	exp_bar.size = Vector2(40.0, 6.0)
	exp_bar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	exp_bar.texture_progress = EXP_FILL
	exp_bar.fill_mode = TextureProgressBar.FILL_LEFT_TO_RIGHT
	exp_bar.z_index = 2
	panel.add_child(exp_bar)

	var energy_bar := TextureProgressBar.new()
	energy_bar.name = "EnergyFill"
	energy_bar.position = Vector2(65.0, 54.0)
	energy_bar.size = Vector2(49.0, 6.0)
	energy_bar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	energy_bar.texture_progress = ENERGY_FILL
	energy_bar.fill_mode = TextureProgressBar.FILL_LEFT_TO_RIGHT
	panel.add_child(energy_bar)

	var frame := Sprite2D.new()
	frame.name = "StatusFrame"
	frame.centered = false
	frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.texture = HUD_FRAME
	frame.z_index = 1
	panel.add_child(frame)

	return {
		"health": {"node": health, "displayed": 1.0, "target": 1.0, "wave": 0.0},
		"energy": energy_bar,
		"exp": exp_bar,
	}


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
	_player = player
	_connect_if_available(player, "health_changed", _update_player_health)
	_connect_if_available(player, "stamina_changed", _update_player_energy)
	_connect_if_available(player, "inventory_changed", _on_inventory_changed)
	_connect_if_available(player, "level_changed", _on_level_changed)
	_set_health_immediately(player_bars["health"], int(player.get("health")), int(player.get("max_health")))
	_update_player_energy(float(player.get("stamina")), 100.0)
	if player.has_method("get_level_info"):
		var info: Dictionary = player.call("get_level_info")
		_on_level_changed(int(info["level"]), int(info["xp"]), int(info["required"]))
	_bind_pet_manager(player)
	_update_hedgehog_status()
	_update_giant_status()
	_update_guard_status()
	_update_shield_status()


func _update_hedgehog_status() -> void:
	var remaining := 0.0
	if is_instance_valid(_player) and not _player.is_queued_for_deletion():
		remaining = float(_player.get("hedgehog_time_remaining"))
	hedgehog_icon.visible = remaining > 0.0
	var seconds := ceili(remaining)
	if seconds == _hedgehog_display_seconds:
		return
	_hedgehog_display_seconds = seconds
	hedgehog_time_label.text = "%ds" % seconds
	hedgehog_icon.tooltip_text = "刺猬时间\n免疫伤害和受击打断；敌人攻击命中时，将本次伤害等额反弹给攻击者。\n沿用0.8秒受击保护间隔；无有效攻击来源时只免伤。\n剩余：%d秒；再次拾取刷新至20秒。" % seconds


func _connect_if_available(target: Node, signal_name: StringName, callback: Callable) -> void:
	if target.has_signal(signal_name) and not target.is_connected(signal_name, callback):
		target.connect(signal_name, callback)


func _update_giant_status() -> void:
	var remaining := 0.0
	if is_instance_valid(_player) and not _player.is_queued_for_deletion():
		remaining = float(_player.get("giant_time_remaining"))
	giant_icon.visible = remaining > 0.0
	var seconds := ceili(remaining)
	if seconds == _giant_display_seconds:
		return
	_giant_display_seconds = seconds
	giant_time_label.text = "%ds" % seconds
	giant_icon.tooltip_text = "巨人踩踏\n人物视觉放大2倍，移动动画每两帧一次及跳跃/跳下落地均产生冲击波。\n左右各100单位，同层地面敌人每波15伤害；站立不触发，不穿墙。\n剩余%d秒，再次获得刷新至20秒。" % seconds


func _set_bar(bar: TextureProgressBar, current: float, maximum: float) -> void:
	bar.max_value = maxf(1.0, maximum)
	bar.value = clampf(current, 0.0, bar.max_value)


func _update_guard_status() -> void:
	var remaining := 0.0
	if is_instance_valid(_player) and not _player.is_queued_for_deletion():
		remaining = float(_player.get("guard_time_remaining"))
	guard_icon.visible = remaining > 0.0
	var seconds := ceili(remaining)
	if seconds == _guard_display_seconds:
		return
	_guard_display_seconds = seconds
	guard_time_label.text = "%ds" % seconds
	guard_icon.tooltip_text = "旋风护卫\n两把光剑自动环绕，实际接触敌人造成6伤害；同一敌人每0.5秒最多一次。\n约1.2秒转一圈，不穿墙；剩余%d秒，再次获得刷新至20秒。" % seconds


func _update_shield_status() -> void:
	var remaining := 0.0
	if is_instance_valid(_player) and not _player.is_queued_for_deletion():
		remaining = float(_player.get("shield_time_remaining"))
	shield_icon.visible = remaining > 0.0
	var seconds := ceili(remaining)
	if seconds == _shield_display_seconds:
		return
	_shield_display_seconds = seconds
	shield_time_label.text = "%ds" % seconds
	shield_icon.tooltip_text = "彩虹护盾\n免疫伤害和受击打断，不单独反伤。受到有效攻击时光晕变亮，最后3秒闪烁。\n与刺猬时间共存时仍等额反伤；剩余%d秒，再次获得刷新至20秒。" % seconds


func _set_energy(bar: TextureProgressBar, current: float, maximum: float) -> void:
	var ratio := clampf(current / maxf(1.0, maximum), 0.0, 1.0)
	var filled_cells := ceili(ratio * ENERGY_SEGMENT_COUNT)
	bar.max_value = ENERGY_SEGMENT_COUNT
	bar.value = filled_cells


func _update_player_health(current: int, maximum: int) -> void:
	_set_health(player_bars["health"], current, maximum)


func _update_player_energy(current: float, maximum: float) -> void:
	_set_energy(player_bars["energy"], current, maximum)


func _on_inventory_changed(_coins: int, xp: int, _potions_used: int) -> void:
	var required := 1.0
	if is_instance_valid(_player) and _player.has_method("get_level_info"):
		required = maxf(1.0, float(_player.call("get_level_info")["required"]))
	_set_bar(player_bars["exp"], xp, required)


func _on_level_changed(level: int, xp: int, required: int) -> void:
	player_level_label.text = "Lv.%d" % level
	_set_bar(player_bars["exp"], xp, required if required > 0 else 1)


func _bind_pet_manager(player: Node) -> void:
	_pet_manager = player.get_node_or_null("PetManager")
	if not is_instance_valid(_pet_manager):
		return
	_connect_if_available(_pet_manager, "pet_spawned", _on_pet_spawned)
	_connect_if_available(_pet_manager, "pet_exp_changed", _on_pet_exp_changed)
	var active_pet: Node = _pet_manager.get("active_pet")
	if is_instance_valid(active_pet) and active_pet is MossPlayer2:
		_on_pet_spawned(active_pet)
	if _pet_manager.has_method("get_exp_info"):
		var info: Dictionary = _pet_manager.call("get_exp_info")
		_on_pet_exp_changed(int(info["exp"]), int(info["required"]), int(info["stage"]), bool(info["maxed"]))


func _on_pet_spawned(pet: Node2D) -> void:
	if not is_instance_valid(pet) or not pet is MossPlayer2:
		return
	pet_panel.show()
	_connect_if_available(pet, "health_changed", _update_pet_health)
	_connect_if_available(pet, "stamina_changed", _update_pet_energy)
	_set_health_immediately(pet_bars["health"], int(pet.get("health")), int(pet.get("max_health")))
	_update_pet_energy(int(pet.get("stamina")), 100)


func _update_pet_health(current: int, maximum: int) -> void:
	_set_health(pet_bars["health"], current, maximum)


func _update_pet_energy(current: int, maximum: int) -> void:
	_set_energy(pet_bars["energy"], current, maximum)


func _on_pet_exp_changed(current: int, required: int, _stage: int, maxed: bool) -> void:
	_set_bar(pet_bars["exp"], float(1 if maxed else current), float(1 if maxed else required))


func _set_health(health_data: Dictionary, current: float, maximum: float) -> void:
	var ratio := clampf(current / maxf(1.0, maximum), 0.0, 1.0)
	var previous: float = health_data["target"]
	health_data["target"] = ratio
	if not is_equal_approx(ratio, previous):
		health_data["wave"] = 0.06


func _set_health_immediately(health_data: Dictionary, current: float, maximum: float) -> void:
	var ratio := clampf(float(current) / maxf(1.0, float(maximum)), 0.0, 1.0)
	health_data["displayed"] = ratio
	health_data["target"] = ratio
	health_data["wave"] = 0.0
	var health_material := (health_data["node"] as TextureRect).material as ShaderMaterial
	health_material.set_shader_parameter("fill_ratio", ratio)
	health_material.set_shader_parameter("wave_strength", 0.0)
