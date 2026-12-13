extends Node2D
## 玩家灵宠管理：负责苔团蛋孵化、唯一玩家 2 伙伴与宠物经验。

const MOSS_PET_SCENE := preload("res://scenes/pets/moss_pet.tscn")
const FIREFOX_PET_SCENE := preload("res://scenes/pets/firefox_player2.tscn")
const EGG_HATCH_SCENE := preload("res://scenes/pets/pet_egg_hatch.tscn")
const HATCH_DURATION := 4.0
const STAGE_EXP_REQUIRED: Array[int] = [200, 500]   # 阶段 1→2、阶段 2→3 所需经验

signal pet_exp_changed(current: int, required: int, stage: int, maxed: bool)
signal pet_evolved(stage: int)
signal pet_spawned(pet: Node2D)

var player: Node2D
var active_pet: Node2D
var pet_exp := 0
var pet_stage := 1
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
	# 当前通用孵化演出使用苔藓蛋图集。火狐蛋动画素材确认后可替换此视觉层；
	# 火狐孵化逻辑仍按同一时长/位置执行，不依赖敌人侧节点实现。
	_hatch_visual = EGG_HATCH_SCENE.instantiate() as Node2D
	add_child(_hatch_visual)
	_hatch_visual.global_position = _hatch_position
	return true


## 玩家 2 拾取经验瓶时调用：仅增加玩家 2 的阶段经验，达到阈值后进化。
func add_pet_exp(amount: int) -> void:
	if amount <= 0 or not is_instance_valid(active_pet):
		return
	if _hatching_species == "moss":
		return
	if pet_stage >= 3:
		return
	pet_exp += amount
	_check_stage_up()
	_emit_pet_exp()


func get_exp_info() -> Dictionary:
	# 保留旧 HUD 接口，固定形象苔藓的旧经验显示保持为空进度。
	if _hatching_species == "moss":
		return {"stage": 1, "exp": 0, "required": 200, "maxed": false}
	var maxed := pet_stage >= 3
	var required: int = 0 if maxed else STAGE_EXP_REQUIRED[pet_stage - 1]
	return {"stage": pet_stage, "exp": pet_exp, "required": required, "maxed": maxed}


func get_status() -> String:
	if _hatching:
		return "苔团蛋孵化中"
	if is_instance_valid(active_pet):
		if _hatching_species == "moss":
			return "苔藓玩家2出战中"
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
	active_pet = (FIREFOX_PET_SCENE if _hatching_species == "firefox" else MOSS_PET_SCENE).instantiate() as Node2D
	active_pet.set("player", player)
	add_child(active_pet)
	active_pet.global_position = _hatch_position
	pet_spawned.emit(active_pet)
	_emit_pet_exp()
	_notify("火狐灵宠孵化完成" if _hatching_species == "firefox" else "苔藓灵宠孵化完成")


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
