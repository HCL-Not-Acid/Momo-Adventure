extends Node2D
## winter_enemy_controller.gd 的纯控制器测试入口。
## 只实例化原版 winter_level（含 Group / GroupBorn / Enemies 控制器）+ 玩家 + 相机 + 掉落生成器，
## 不额外撒怪，方便单独验证点位触发、同屏上限、隐形墙、清怪撤墙。
## 操作：A/D 移动、空格跳、J 攻击、K 冲刺、E 拾取。

const WINTER_SCENE := preload("res://scenes/winter-level/winter_level.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")

var player: CharacterBody2D
var ctrl: Node2D
var info_label: Label


func _ready() -> void:
	var map: Node2D = WINTER_SCENE.instantiate() as Node2D
	add_child(map)
	ctrl = map.find_child("Enemies", true, false) as Node2D

	var drop_spawner := Node2D.new()
	drop_spawner.name = "DropSpawner"
	drop_spawner.set_script(DROP_SPAWNER_SCRIPT)
	drop_spawner.set("ground_lift_extra", 8.0)
	drop_spawner.add_to_group("drop_spawner")
	add_child(drop_spawner)

	# 出生在 G01(x=96) 左侧，向右走一小段才触发第一波
	player = PLAYER_SCENE.instantiate() as CharacterBody2D
	player.name = "Player"
	player.position = Vector2(32.0, 200.0)
	player.collision_mask = 3 | (1 << 4)
	player.add_to_group("players")
	add_child(player)

	var cam := Camera2D.new()
	cam.name = "TestCamera"
	cam.position_smoothing_enabled = false
	cam.offset = Vector2(0.0, -80.0)
	cam.zoom = Vector2(0.85, 0.85)
	cam.limit_left = -200
	cam.limit_top = -900
	cam.limit_right = 10000
	cam.limit_bottom = 1300
	player.add_child(cam)
	cam.make_current()

	var canvas := CanvasLayer.new()
	canvas.name = "DebugHUD"
	add_child(canvas)
	info_label = Label.new()
	info_label.position = Vector2(12.0, 12.0)
	canvas.add_child(info_label)


func _process(_delta: float) -> void:
	if not is_instance_valid(info_label):
		return
	var px: float = player.global_position.x if is_instance_valid(player) else -1.0
	var busy: bool = false
	var locked: bool = false
	if is_instance_valid(ctrl):
		# Enemies 节点挂的是 winter_enemy_controller.gd，没有 _busy/_locked 成员；
		# 改成按实际房间状态显示：有激活房间即视为战斗/立墙阶段。
		var active_room: int = int(ctrl.get("_active_room"))
		if active_room >= 0:
			locked = true
			if ctrl.has_method("is_room_clear"):
				busy = not bool(ctrl.call("is_room_clear", active_room))
	info_label.text = "A/D移动 空格跳 J攻击 K冲刺 E拾取\n玩家x=%.0f  战斗=%s  立墙=%s" % [
		px, "是" if busy else "否", "是" if locked else "否"]
