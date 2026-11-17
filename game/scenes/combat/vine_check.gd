extends Node2D
## 临时验收：藤蔓投手
##   A. 玩家在左侧 → flip_h=true（素材朝右，朝左要翻转），藤团往左飞
##   B. 玩家在右侧 → flip_h=false，藤团往右飞
##   C. 中间立墙 → 藤团撞墙不穿透，垂直落到墙脚展开毒苔圈
##   D. 藤团显示缩放 = 0.14
const LOBBER_SCENE := preload("res://scenes/enemies/vine_lobber_enemy.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")

var lobber: Node2D
var player: CharacterBody2D
var _t := 0.0
var _log: Array[String] = []
var _phase := 0
var _ball_track: Dictionary = {}    # 实例id -> 是否已过墙
var _wall_x := 1150.0
var _wall: StaticBody2D = null
var _results := {"A_flip": null, "A_dir": null, "B_flip": null, "B_dir": null,
	"C_blocked": null, "C_zone": null, "D_scale": null}
var _first_ball_seen := {}
var _zone_seen := false

func _ready() -> void:
	var level := preload("res://scenes/forest_level/level_forest.tscn").instantiate()
	add_child(level)
	for body in level.find_children("*", "StaticBody2D", true, false):
		(body as StaticBody2D).collision_layer = 2

	lobber = LOBBER_SCENE.instantiate()
	add_child(lobber)
	lobber.position = Vector2(1000, 248)   # 脚底 272
	lobber.add_to_group("enemies")

	player = PLAYER_SCENE.instantiate()
	add_child(player)
	player.add_to_group("players")
	player.position = Vector2(700, 252)    # A 阶段：左侧

func _physics_process(delta: float) -> void:
	_t += delta
	# 跟踪场上藤团
	for b in get_tree().get_nodes_in_group("enemy_bullets"):
		var id := b.get_instance_id()
		if not _ball_track.has(id):
			_ball_track[id] = {"min_x": b.global_position.x, "max_x": b.global_position.x,
				"start_x": b.global_position.x, "landed_x": NAN, "passed_wall": false}
			var d0: Dictionary = _ball_track[id]
			d0["scale"] = (b.get_node("Sprite") as Sprite2D).scale.x
			_first_ball_seen[id] = _phase
		var d: Dictionary = _ball_track[id]
		d["min_x"] = minf(d["min_x"], b.global_position.x)
		d["max_x"] = maxf(d["max_x"], b.global_position.x)
		if _wall != null and b.global_position.x > _wall_x + 12.0:
			d["passed_wall"] = true
	# 毒苔圈出现过就算（2s 寿命，落地即出现）
	if not _zone_seen:
		for n in get_tree().root.find_children("*", "Area2D", true, false):
			var sc := n.get_script() as Script
			if n.is_in_group("enemy_zones") or (sc != null and sc.resource_path.contains("poison_moss_zone")):
				_zone_seen = true
	match _phase:
		0:
			# A：玩家在左，等第一发
			if _t >= 0.8 and not _first_ball_seen.is_empty():
				_phase = 1
		1:
			# A 发已出：记录朝向；等它落地后把玩家挪到右侧
			if _t >= 2.8:
				_record_A()
				_phase = 2
				player.position = Vector2(1300, 252)
		2:
			# B：玩家在右，等第二发（CD 2.2s），5.6s 时记录并立墙
			if _t >= 5.6:
				_record_B()
				_phase = 3
				# C：立墙挡在投手与玩家之间
				_wall = StaticBody2D.new()
				_wall.collision_layer = 2
				var cs := CollisionShape2D.new()
				var sh := RectangleShape2D.new()
				sh.size = Vector2(24, 360)
				cs.shape = sh
				_wall.add_child(cs)
				_wall.position = Vector2(_wall_x, 92)   # 从 y=-88 到 272，拦截弧线
				add_child(_wall)
		3:
			# C：等第三发被墙挡下并落地（观察 6s）
			if _t >= 12.0:
				_record_C()
				_finish()

func _record_A() -> void:
	var bid: int = _first_ball_seen.keys()[0]
	var d: Dictionary = _ball_track[bid]
	_results["A_flip"] = lobber.sprite.flip_h
	_results["A_dir"] = "左" if (d["max_x"] as float) <= (d["start_x"] as float) + 2.0 else "右"
	var scales: Array = []
	for id in _ball_track:
		scales.append(_ball_track[id]["scale"])
	_results["D_scale"] = scales.duplicate()

func _record_B() -> void:
	var keys := _ball_track.keys()
	var bid: int = keys[keys.size() - 1]
	var d: Dictionary = _ball_track[bid]
	_results["B_flip"] = lobber.sprite.flip_h
	_results["B_dir"] = "右" if (d["max_x"] as float) > (d["start_x"] as float) + 2.0 else "左"

func _record_C() -> void:
	var blocked_seen := false
	for id in _ball_track:
		var d: Dictionary = _ball_track[id]
		if not (d["passed_wall"] as bool):
			blocked_seen = true
	_results["C_blocked"] = blocked_seen
	_results["C_zone"] = _zone_seen

func _finish() -> void:
	if _results["C_blocked"] == null:
		_results["C_blocked"] = false
	var lines: Array[String] = []
	for k in _results:
		lines.append("%s = %s" % [k, str(_results[k])])
	for id in _ball_track:
		var d: Dictionary = _ball_track[id]
		lines.append("藤团%d: start_x=%.0f min_x=%.0f max_x=%.0f" % [id, d["start_x"], d["min_x"], d["max_x"]])
	var f := FileAccess.open("res://vine_check_result.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()
