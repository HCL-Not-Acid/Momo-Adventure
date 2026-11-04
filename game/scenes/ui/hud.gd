extends Control

@onready var health_label: Label = $HealthLabel
@onready var stamina_label: Label = $StaminaLabel
@onready var score_label: Label = $ScoreLabel
@onready var xp_label: Label = $XpLabel
@onready var potion_label: Label = $PotionLabel
@onready var pet_exp_label: Label = $PetExpLabel


func _ready() -> void:
	# 单人场景下尝试自动绑定；若玩家稍后才加入场景，
	# 由负责整合主场景的人调用 bind_player(player)。
	call_deferred("_bind_existing_player")


func _bind_existing_player() -> void:
	var player := get_tree().get_first_node_in_group("players")
	if player != null:
		bind_player(player)


func bind_player(player: Node) -> void:
	if not is_instance_valid(player):
		return

	_connect_if_available(player, "health_changed", Callable(self, "update_health"))
	_connect_if_available(player, "stamina_changed", Callable(self, "update_stamina"))
	_connect_if_available(player, "inventory_changed", Callable(self, "update_inventory"))

	update_health(int(player.get("health")), int(player.get("max_health")))
	update_stamina(float(player.get("stamina")), float(player.get("max_stamina")))
	update_inventory(
		int(player.get("coins")),
		int(player.get("xp")),
		int(player.get("potions_used"))
	)
	_bind_pet_manager(player)


func _connect_if_available(player: Node, signal_name: StringName, callback: Callable) -> void:
	if player.has_signal(signal_name) and not player.is_connected(signal_name, callback):
		player.connect(signal_name, callback)


func update_health(current: int, maximum: int) -> void:
	health_label.text = "生命值：%d / %d" % [current, maximum]


func update_stamina(current: float, maximum: float) -> void:
	stamina_label.text = "精力：%d / %d" % [roundi(current), roundi(maximum)]


func update_inventory(coins: int, xp: int, potions_used: int) -> void:
	score_label.text = "金币：%d" % coins
	xp_label.text = "经验：%d" % xp
	potion_label.text = "血瓶：%d" % potions_used


func _bind_pet_manager(player: Node) -> void:
	var manager := player.get_node_or_null("PetManager")
	if manager == null:
		pet_exp_label.text = "灵宠经验：—"
		return
	if manager.has_signal("pet_exp_changed") and not manager.is_connected("pet_exp_changed", Callable(self, "update_pet_exp")):
		manager.connect("pet_exp_changed", Callable(self, "update_pet_exp"))
	if manager.has_method("get_exp_info"):
		var info: Dictionary = manager.call("get_exp_info")
		update_pet_exp(int(info["exp"]), int(info["required"]), int(info["stage"]), bool(info["maxed"]))


func update_pet_exp(current: int, required: int, stage: int, maxed: bool) -> void:
	if maxed:
		pet_exp_label.text = "灵宠：阶段 3（满级）"
		return
	pet_exp_label.text = "灵宠经验：%d / %d（阶段 %d）" % [current, required, stage]
