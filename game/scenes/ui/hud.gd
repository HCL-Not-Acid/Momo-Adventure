extends Control

@onready var player_health: ProgressBar = $PlayerPanel/HealthBar
@onready var player_energy: ProgressBar = $PlayerPanel/EnergyBar
@onready var player_exp: ProgressBar = $PlayerPanel/ExpBar
@onready var pet_panel: Node2D = $PetPanel
@onready var pet_health: ProgressBar = $PetPanel/HealthBar
@onready var pet_energy: ProgressBar = $PetPanel/EnergyBar
@onready var pet_exp: ProgressBar = $PetPanel/ExpBar

var _player: Node
var _pet_manager: Node


func _ready() -> void:
	# 无论场景保存状态如何，宠物栏启动时都隐藏，只有玩家 2 宠物生成后才显示。
	pet_panel.hide()
	call_deferred("_bind_existing_player")


func _bind_existing_player() -> void:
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
	_update_player_health(int(player.get("health")), int(player.get("max_health")))
	_update_player_energy(float(player.get("stamina")), 100.0)
	if player.has_method("get_level_info"):
		var info: Dictionary = player.call("get_level_info")
		_on_level_changed(int(info["level"]), int(info["xp"]), int(info["required"]))
	_bind_pet_manager(player)


func _connect_if_available(target: Node, signal_name: StringName, callback: Callable) -> void:
	if target.has_signal(signal_name) and not target.is_connected(signal_name, callback):
		target.connect(signal_name, callback)


func _set_bar(bar: ProgressBar, current: float, maximum: float) -> void:
	bar.max_value = maxf(1.0, maximum)
	bar.value = clampf(current, 0.0, bar.max_value)


func _update_player_health(current: int, maximum: int) -> void:
	_set_bar(player_health, current, maximum)


func _update_player_energy(current: float, maximum: float) -> void:
	_set_bar(player_energy, current, maximum)


func _on_inventory_changed(_coins: int, xp: int, _potions_used: int) -> void:
	var required := 1.0
	if is_instance_valid(_player) and _player.has_method("get_level_info"):
		required = maxf(1.0, float(_player.call("get_level_info")["required"]))
	_set_bar(player_exp, xp, required)


func _on_level_changed(_level: int, xp: int, required: int) -> void:
	_set_bar(player_exp, xp, required if required > 0 else 1)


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
	pet_panel.visible = true
	_connect_if_available(pet, "health_changed", _update_pet_health)
	_connect_if_available(pet, "stamina_changed", _update_pet_energy)
	_update_pet_health(int(pet.get("health")), int(pet.get("max_health")))
	_update_pet_energy(float(pet.get("stamina")), 100.0)


func _update_pet_health(current: int, maximum: int) -> void:
	_set_bar(pet_health, current, maximum)


func _update_pet_energy(current: float, maximum: float) -> void:
	_set_bar(pet_energy, current, maximum)


func _on_pet_exp_changed(current: int, required: int, _stage: int, maxed: bool) -> void:
	_set_bar(pet_exp, 1.0 if maxed else current, 1.0 if maxed else required)
