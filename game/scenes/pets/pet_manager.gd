extends Node2D
## 负责宠物蛋孵化与唯一的玩家 2 伙伴。

const MOSS_PET_SCENE := preload("res://scenes/pets/moss_pet.tscn")
const FIREFOX_PET_SCENE := preload("res://scenes/pets/firefox_player2.tscn")
const EGG_HATCH_SCENE := preload("res://scenes/pets/pet_egg_hatch.tscn")
const HATCH_DURATION := 4.0

signal pet_exp_changed(current: int, required: int, stage: int, maxed: bool)
signal pet_spawned(pet: Node2D)

var player: Node2D
var active_pet: Node2D
var _hatching := false
var _hatch_elapsed := 0.0
var _hatch_visual: Node2D
var _hatch_position := Vector2.ZERO
var _hatching_species := "moss"


func _ready() -> void:
	player = get_parent() as Node2D
	set_as_top_level(true)
	if is_instance_valid(player):
		global_position = player.global_position


func _process(delta: float) -> void:
	if not _hatching:
		return
	_hatch_elapsed += delta
	if _hatch_elapsed >= HATCH_DURATION:
		_finish_hatching()


func start_moss_hatching(egg_position: Vector2) -> bool:
	return start_pet_hatching("moss", egg_position)


func start_firefox_hatching(egg_position: Vector2) -> bool:
	return start_pet_hatching("firefox", egg_position)


func start_pet_hatching(species: String, egg_position: Vector2) -> bool:
	if _hatching or is_instance_valid(active_pet):
		return false
	if species not in ["moss", "firefox"]:
		return false
	_hatching = true
	_hatching_species = species
	_hatch_elapsed = 0.0
	_hatch_position = egg_position
	_hatch_visual = EGG_HATCH_SCENE.instantiate() as Node2D
	_hatch_visual.set("species", species)
	add_child(_hatch_visual)
	_hatch_visual.global_position = _hatch_position
	return true


func get_exp_info() -> Dictionary:
	# 两种宠物均为固定形态。保留现有 HUD 所需的空进度。
	return {"stage": 1, "exp": 0, "required": 1, "maxed": false}


func get_status() -> String:
	if _hatching:
		return "火狐蛋孵化中" if _hatching_species == "firefox" else "苔团蛋孵化中"
	if is_instance_valid(active_pet):
		return "火狐玩家2出战中" if _hatching_species == "firefox" else "苔藓玩家2出战中"
	return "宠物蛋待拾取"


func _finish_hatching() -> void:
	_hatching = false
	if is_instance_valid(_hatch_visual):
		_hatch_visual.queue_free()
	_hatch_visual = null
	if not is_instance_valid(player):
		return
	active_pet = (FIREFOX_PET_SCENE if _hatching_species == "firefox" else MOSS_PET_SCENE).instantiate() as Node2D
	active_pet.set("player", player)
	add_child(active_pet)
	var intro_card := player.get_node_or_null("BuffIntroCard")
	if intro_card != null and intro_card.has_method("present_first_time"):
		active_pet.connect("rainbow_effect_acquired", Callable(intro_card, "present_first_time"))
	active_pet.global_position = _hatch_position
	pet_spawned.emit(active_pet)
	var info := get_exp_info()
	pet_exp_changed.emit(info["exp"], info["required"], info["stage"], info["maxed"])
	_notify("火狐灵宠孵化完成" if _hatching_species == "firefox" else "苔藓灵宠孵化完成")


func _notify(message: String) -> void:
	if is_instance_valid(player) and player.has_signal("notice_requested"):
		player.emit_signal("notice_requested", message)
