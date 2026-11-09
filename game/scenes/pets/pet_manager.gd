extends Node2D
## 玩家灵宠管理：负责苔团蛋孵化、唯一出战宠物与Q键治疗。

const MOSS_PET_SCENE := preload("res://scenes/pets/moss_pet.tscn")
const EGG_HATCH_SCENE := preload("res://scenes/pets/pet_egg_hatch.tscn")
const HATCH_DURATION := 3.0
const HEAL_COOLDOWN := 30.0
const HEAL_RANGE := 72.0
const PET_EXP_PER_PICKUP := 10                      # 玩家每次获得经验时宠物获得的经验
const STAGE_EXP_REQUIRED: Array[int] = [200, 500]   # 阶段 1→2、阶段 2→3 所需经验
const HEAL_AMOUNTS: Array[int] = [30, 35, 40]       # 各阶段 Q 技能治疗量

signal pet_exp_changed(current: int, required: int, stage: int, maxed: bool)
signal pet_evolved(stage: int)

var player: Node2D
var active_pet: Node2D
var pet_exp := 0
var pet_stage := 1
var _hatching := false
var _hatch_elapsed := 0.0
var _hatch_visual: Node2D
var _hatch_position := Vector2.ZERO
var _heal_cooldown := 0.0


func _ready() -> void:
	player = get_parent() as Node2D
	set_as_top_level(true)
	if is_instance_valid(player):
		global_position = player.global_position


func _process(delta: float) -> void:
	_heal_cooldown = maxf(0.0, _heal_cooldown - delta)
	if not _hatching:
		return
	_hatch_elapsed += delta
	if _hatch_elapsed >= HATCH_DURATION:
		_finish_hatching()


func start_moss_hatching(egg_position: Vector2) -> bool:
	if _hatching or is_instance_valid(active_pet):
		return false
	_hatching = true
	_hatch_elapsed = 0.0
	_hatch_position = egg_position
	_hatch_visual = EGG_HATCH_SCENE.instantiate() as Node2D
	add_child(_hatch_visual)
	_hatch_visual.global_position = _hatch_position
	return true


func try_use_heal() -> bool:
	if not is_instance_valid(active_pet):
		_notify("还没有可用的灵宠")
		return false
	if _heal_cooldown > 0.0:
		_notify("灵宠技能冷却中：%d 秒" % ceili(_heal_cooldown))
		return false
	if not is_instance_valid(player):
		return false
	if player.global_position.distance_to(active_pet.global_position) > HEAL_RANGE:
		_notify("灵宠不在身边")
		return false
	if not player.has_method("heal"):
		return false
	var heal_amount: int = HEAL_AMOUNTS[clampi(pet_stage - 1, 0, HEAL_AMOUNTS.size() - 1)]
	var restored := int(player.call("heal", heal_amount))
	if restored <= 0:
		_notify("生命值已满")
		return false
	_heal_cooldown = HEAL_COOLDOWN
	if active_pet.has_method("play_heal_skill"):
		active_pet.call("play_heal_skill")
	_notify("苔藓灵宠恢复 %d 点生命" % restored)
	return true


## 玩家获得经验时调用：宠物按固定值累积经验，达到阈值后进化。
func add_pet_exp(amount: int) -> void:
	if amount <= 0 or not is_instance_valid(active_pet):
		return
	if pet_stage >= 3:
		return
	pet_exp += amount
	_check_stage_up()
	_emit_pet_exp()


func get_exp_info() -> Dictionary:
	var maxed := pet_stage >= 3
	var required: int = 0 if maxed else STAGE_EXP_REQUIRED[pet_stage - 1]
	return {"stage": pet_stage, "exp": pet_exp, "required": required, "maxed": maxed}


func get_status() -> String:
	if _hatching:
		return "苔团蛋孵化中"
	if is_instance_valid(active_pet):
		var info := get_exp_info()
		if bool(info["maxed"]):
			return "苔藓灵宠出战中（阶段 3·满级）"
		return "苔藓灵宠出战中（阶段 %d：%d/%d）" % [info["stage"], info["exp"], info["required"]]
	return "苔团蛋待拾取"


func _finish_hatching() -> void:
	_hatching = false
	if is_instance_valid(_hatch_visual):
		_hatch_visual.queue_free()
	_hatch_visual = null
	if not is_instance_valid(player):
		return
	pet_exp = 0
	pet_stage = 1
	active_pet = MOSS_PET_SCENE.instantiate() as Node2D
	active_pet.set("player", player)
	add_child(active_pet)
	active_pet.global_position = _hatch_position
	_emit_pet_exp()
	_notify("苔藓灵宠孵化完成")


func _check_stage_up() -> void:
	while pet_stage < 3 and pet_exp >= STAGE_EXP_REQUIRED[pet_stage - 1]:
		pet_exp = 0
		pet_stage += 1
		if active_pet.has_method("play_evolution"):
			active_pet.call("play_evolution", pet_stage)
		pet_evolved.emit(pet_stage)
		_notify("灵宠进化为第 %d 阶段" % pet_stage)


func _emit_pet_exp() -> void:
	var info := get_exp_info()
	if is_instance_valid(active_pet) and active_pet.has_method("set_exp"):
		active_pet.call("set_exp", info["exp"], info["required"], info["maxed"])
	pet_exp_changed.emit(int(info["exp"]), int(info["required"]), int(info["stage"]), bool(info["maxed"]))


func _notify(message: String) -> void:
	if is_instance_valid(player) and player.has_signal("notice_requested"):
		player.emit_signal("notice_requested", message)
