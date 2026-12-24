extends Node2D
## 负责宠物蛋孵化与唯一的玩家 2 伙伴。

const MOSS_PET_SCENE := preload("res://scenes/pets/moss_pet.tscn")
const FIREFOX_PET_SCENE := preload("res://scenes/pets/firefox_player2.tscn")
const EGG_HATCH_SCENE := preload("res://scenes/pets/pet_egg_hatch.tscn")
const HATCH_DURATION := 4.0

signal pet_exp_changed(current: int, required: int, stage: int, maxed: bool)
signal pet_spawned(pet: Node2D)

var player: Node2D
var active_pet: CharacterBody2D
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


func is_hatching() -> bool:
	return _hatching


func hatch_camera_target() -> Vector2:
	var start := player.global_position
	var weight := smoothstep(2.0, HATCH_DURATION, _hatch_elapsed)
	# 蛋已经远离主角时逐渐取消牵引，避免出壳时镜头大幅回摆。
	var camera := get_viewport().get_camera_2d()
	if camera:
		var half_view := get_viewport_rect().size / camera.zoom * 0.5
		var gap := (_hatch_position - start).abs() / half_view
		weight *= 1.0 - smoothstep(0.65, 1.1, maxf(gap.x, gap.y))
	return start.lerp(_hatch_position, weight)


func _physics_process(delta: float) -> void:
	if is_instance_valid(active_pet):
		_update_coop_hint(delta)
		return
	if not _hatching or player.get("dead"):
		return
	_hatch_elapsed += delta
	if _hatch_elapsed >= HATCH_DURATION:
		var spawn := _choose_spawn()
		if spawn.is_finite():
			_finish_hatching(spawn)
		else:
			# 腾空或整段地面危险时等待下一处安全落点。
			_hatch_elapsed = HATCH_DURATION - 0.1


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


const FLOOR_MASK := 2 | 128
const TRAIL := preload("res://scenes/pets/fox_dash_trail.gd")


func _choose_spawn() -> Vector2:
	var view := get_viewport_rect().grow(-36.0)
	var canvas := get_canvas_transform()
	var feet := player.global_position + Vector2.DOWN * 20.0
	var hazards := _hazard_bounds()
	var candidates: Array[Vector2] = []
	if absf(_hatch_position.x - feet.x) >= 32.0 or absf(_hatch_position.y - feet.y) > 56.0:
		candidates.append(_hatch_position)
	var behind := -float(player.get("facing"))
	for distance in [40, 32, 48, 64, 80, 96, 120]:
		for side in [behind, -behind]:
			candidates.append(feet + Vector2.RIGHT * distance * side)
	# 极窄平台允许同站，避免一直卡在孵化状态。
	candidates.append(feet)
	for point in candidates:
		if not view.has_point(canvas * point):
			continue
		var ground := _safe_ground(point, hazards)
		if not ground.is_finite() or not view.has_point(canvas * ground):
			continue
		if point == _hatch_position and absf(ground.y - feet.y) > 150.0:
			continue
		if point != _hatch_position:
			var path := PhysicsRayQueryParameters2D.create(player.global_position, ground + Vector2.UP * 12, FLOOR_MASK)
			if not get_world_2d().direct_space_state.intersect_ray(path).is_empty():
				continue
		return ground
	return Vector2.INF


func _hazard_bounds() -> Array[Rect2]:
	# 部分地刺的 collision_layer 为 0，不能只靠物理遮罩过滤。
	var bounds: Array[Rect2] = []
	for area in get_tree().root.find_children("*", "Area2D", true, false):
		var id := String(area.name).to_lower()
		if not (area.is_in_group("hazards") or area.is_in_group("traps") or "damage" in area
				or "spike" in id or "icefloor" in id or "trap" in id or "hazard" in id):
			continue
		for shape in area.get_children():
			if shape is CollisionShape2D and shape.shape:
				bounds.append(shape.global_transform * shape.shape.get_rect())
			elif shape is CollisionPolygon2D and not shape.polygon.is_empty():
				var rect := Rect2(shape.polygon[0], Vector2.ZERO)
				for vertex in shape.polygon:
					rect = rect.expand(vertex)
				bounds.append(shape.global_transform * rect)
	return bounds


func _safe_ground(point: Vector2, hazards: Array[Rect2]) -> Vector2:
	var space := get_world_2d().direct_space_state
	var ground := point
	for dx in [0, -11, 11]:
		var origin := point + Vector2(dx, -24)
		var ray := PhysicsRayQueryParameters2D.create(origin, origin + Vector2.DOWN * 68, FLOOR_MASK)
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y > -0.85 or hit.collider is CharacterBody2D:
			return Vector2.INF
		if dx == 0:
			ground = hit.position
		elif absf(ground.y - hit.position.y) > 2.0:
			return Vector2.INF
	var box := RectangleShape2D.new()
	box.size = Vector2(22, 26)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = box
	query.transform = Transform2D(0, ground + Vector2.UP * 14)
	query.collision_mask = FLOOR_MASK
	if not space.intersect_shape(query, 1).is_empty():
		return Vector2.INF
	for hazard in hazards:
		if hazard.intersects(Rect2(ground - Vector2(13, 28), Vector2(26, 32))):
			return Vector2.INF
	return ground


func _finish_hatching(spawn: Vector2) -> void:
	_hatching = false
	if is_instance_valid(_hatch_visual):
		_hatch_visual.queue_free()
	_hatch_visual = null
	if not is_instance_valid(player):
		return
	active_pet = (FIREFOX_PET_SCENE if _hatching_species == "firefox" else MOSS_PET_SCENE).instantiate() as CharacterBody2D
	active_pet.set("player", player)
	active_pet.set_collision_mask_value(8, true)
	active_pet.set_collision_mask_value(5, true) # 第5层=Boss身体，玩家2也不能穿过 Boss
	active_pet.position = to_local(spawn)
	add_child(active_pet)
	SfxManager.play("pet_hatch", active_pet.global_position, 1.0, -3.0)
	var intro_card := player.get_node_or_null("BuffIntroCard")
	if intro_card != null and intro_card.has_method("present_first_time"):
		active_pet.connect("rainbow_effect_acquired", Callable(intro_card, "present_first_time"))
	pet_spawned.emit(active_pet)
	var info := get_exp_info()
	pet_exp_changed.emit(info["exp"], info["required"], info["stage"], info["maxed"])
	if intro_card != null:
		var sprite := active_pet.get_node("Sprite") as AnimatedSprite2D
		intro_card.present_partner(_hatching_species, sprite.sprite_frames.get_frame_texture("idle", 0))


static var _cooperated: Dictionary = {}
var _hint: Label
var _hint_delay := 0.0
var _hint_time := 0.0
var _last_hint := ""


func complete_cooperation(species: String) -> void:
	_cooperated[species] = true
	if is_instance_valid(_hint):
		_hint.hide()


func _update_coop_hint(delta: float) -> void:
	if _cooperated.has(_hatching_species):
		return
	# 药瓶、升级浮字与教学提示共用角色上方的空间。
	if get_tree().get_first_node_in_group("pickup_feedback") != null:
		if is_instance_valid(_hint):
			_hint.hide()
		return
	_hint_delay -= delta
	_hint_time -= delta
	if _hint_delay > 0.0:
		return
	_hint_delay = 0.15
	var message := ""
	if not player.get("dead") and not active_pet.get("dead"):
		message = _partner_tip()
	if message != _last_hint:
		_last_hint = message
		_hint_time = 4.0
	if message.is_empty() or _hint_time <= 0.0:
		if is_instance_valid(_hint):
			_hint.hide()
		return
	if not is_instance_valid(_hint):
		_hint = Label.new()
		_hint.name = "CooperationHint"
		_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hint.add_theme_font_size_override("font_size", 13)
		_hint.add_theme_color_override("font_color", Color("fff0bb"))
		_hint.add_theme_color_override("font_outline_color", Color("301a10"))
		_hint.add_theme_constant_override("outline_size", 4)
		_hint.z_index = 30
		active_pet.add_child(_hint)
	_hint.text = message
	_hint.reset_size()
	var screen := active_pet.get_global_transform_with_canvas()
	var x := clampf(screen.origin.x, _hint.size.x * 0.5 + 5, get_viewport_rect().size.x - _hint.size.x * 0.5 - 5)
	_hint.position = Vector2((x - screen.origin.x) / screen.get_scale().x - _hint.size.x * 0.5, -65 if screen.origin.y > 64 else 4).round()
	_hint.show()


func _partner_tip() -> String:
	var space := get_world_2d().direct_space_state
	var foot := active_pet.global_position
	if _hatching_species == "firefox":
		for child in get_children():
			if child is TRAIL:
				return "主角跑过火尾，获得三次焰斩！"
		if not active_pet.is_on_floor():
			return ""
		var ahead := foot + Vector2.RIGHT * float(active_pet.get("facing")) * 48
		var wall := PhysicsRayQueryParameters2D.create(foot + Vector2.UP * 10, ahead + Vector2.UP * 10, FLOOR_MASK, [active_pet.get_rid()])
		var floor_ray := PhysicsRayQueryParameters2D.create(ahead + Vector2.UP * 8, ahead + Vector2.DOWN * 8, FLOOR_MASK)
		if space.intersect_ray(wall).is_empty() and not space.intersect_ray(floor_ray).is_empty():
			return "按 %s 冲刺，留下火尾！" % Player2Keys.key_text(&"p2_skill")
	elif active_pet.is_on_floor():
		var vine := active_pet.get_node("ClimbVine")
		if vine.reaches_platform():
			return "主角靠近藤蔓，按 W 攀爬！"
		var ray := PhysicsRayQueryParameters2D.create(vine.global_position,
				vine.global_position + Vector2.UP * vine.maximum_length, FLOOR_MASK, [active_pet.get_rid()])
		var tiles := space.intersect_ray(ray).get("collider") as TileMapLayer
		if tiles and "jumpfloor" in String(tiles.name).to_lower():
			return "按住 %s，帮主角爬上跳台！" % Player2Keys.key_text(&"p2_skill")
	return ""
