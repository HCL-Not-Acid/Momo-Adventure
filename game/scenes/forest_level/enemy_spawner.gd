extends Node2D
## 第一关稳定刷怪器：按"战斗房间表"刷怪，配合整合场景的固定机位相机状态机。
## 每个房间在 ROOM_TEMPLATES 中写明模板字段；运行时按 Enemy/Room 的 Marker2D 点位
## 构建实际房间表 _rooms，中心（cam_x / cam_y）取点位坐标、trigger_x 按模板相对偏移跟随，
## 本房间负责的高台段（highs，仅作地形记录）、普通敌人数量（ground_enemies），
## 以及左右两侧镜头外刷怪带（spawn_left / spawn_right，可为空表示该侧没有可用实地）。
## 藤蔓投手不再按高台随机挑选，也不随进房激活：改为游戏开始时就在 Enemy/Single 的每个
## Marker2D 点位固定放一只（不随机、不移动、一直待在原地），并归属对应房间的 live 参与清怪判定。
## 相机锁定进房后调用 activate_room()：
##   - 普通敌人按概率分到左右两侧（左侧概率更高），在镜头视野边缘之外逐个生成，再自己走进画面；
##   - 同一房间史莱姆左右两侧各 1~2 只（两侧都会出现），总数最多 SLIME_MAX_COUNT(4) 只；
##   - 野猪只在后段房间出现（前三个房间没有），单房一般 2~3 只、最多 BOAR_MAX_COUNT(4) 只；
##   - 开局固定生成 1 只苔藓团子（prologue，位于开局画面内），玩家孵化出玩家二后才开始房间刷怪；
##   - 未进入画面（未入画）的敌人不会发起攻击，见 enemy_engagement.gd。

const SPORE_SCENE := preload("res://scenes/enemies/spore_enemy.tscn")
const SLIME_SCENE := preload("res://scenes/enemies/slime_enemy.tscn")
const BOAR_SCENE := preload("res://scenes/enemies/boar_enemy.tscn")
const VINE_SCENE := preload("res://scenes/enemies/vine_lobber_enemy.tscn")
const MOSS_PET_SCENE := preload("res://scenes/enemies/pet_moss_enemy.tscn")
const FOX_SCENE := preload("res://scenes/enemies/fox_spirit_enemy.tscn")
const BOSS_SCENE := preload("res://scenes/enemies/boss_moss_guardian.tscn")

## 出生点相对地面的上抬量（落地后靠重力自然落稳）。
const FOOT_LIFT := {
	"spore": 34.0, "slime": 18.0, "boar": 24.0, "vine": 24.0,
	"moss_pet": 18.0, "fox": 18.0,
}

const GROUND_MASK := 2              # 只打地形层（layer2），避开玩家(layer1)与左右墙
const SPAWN_GAP := 0.5              # 后段小房间快速逐个生成；最多 8 只时 0.5+7*0.5=4 秒内出完
const SPAWN_START_DELAY := 0.5      # 锁房后第一只地面敌人最晚 0.5 秒出现（藤蔓先就位）
const SPAWN_SPACING := 26.0         # 同侧普通敌人生成点的理想间距（优先集中在靠画面边缘一侧，减少画外等待）
const SPAWN_EDGE_CLEAR := 28.0      # 地面敌人生成中心距画面边缘的最小距离（约半个身位，保证初始整个人在画外）
const SPAWN_MAX_HEIGHT_DIFF := 100.0 # 落点与刷怪带参考地面的最大允许高差，防止落到别的层

## 左右两侧都有可用刷怪带时，每只普通敌人刷在左侧的概率（左侧略高）。
const LEFT_SPAWN_CHANCE := 0.65
## 藤蔓投手改由 Enemy/Single 的固定点位生成，不再按高台随机概率出现。
## 史莱姆按左右两侧分别配置：每个可用侧只出 1~2 只（两侧都会出现），
## SLIME_TWO_CHANCE 为每侧出 2 只的概率；同一房间史莱姆总数上限 SLIME_MAX_COUNT(4) 只。
const SLIME_MAX_COUNT := 4
const SLIME_TWO_CHANCE := 0.5
## 野猪：只在标注 boar_allowed 的后段房间（第 4 间起）出现；单房一般 2~3 只，最多 BOAR_MAX_COUNT(4) 只。
const BOAR_MIN_COUNT := 2
const BOAR_MAX_COUNT := 4
const BOAR_TWO_CHANCE := 0.45    # 2 只
const BOAR_THREE_CHANCE := 0.40  # 3 只（其余 15% 为 4 只）
## 开局苔藓团子固定出生点（第一段草地 G0，顶面 y=328，位于开局画面内）。
const PROLOGUE_MOSS_X := 500.0
const PROLOGUE_MOSS_GROUND_Y := 328.0

## 战斗房间模板（提供中心点以外的字段）。视口 640x360、镜头 zoom 0.75、offset=(0,-80)：
##   可视宽 853.33（半宽 426.67），可视高 480.0；画面范围 x=[cam_x-426.67, cam_x+426.67]，
##   y=[cam_y-320.0, cam_y+160.0]。
## 实际生效的房间表 _rooms 在 _ready() 中按 Enemy/Room 的 Marker2D 点位构建：
##   房间数 = 点位数（当前共 7 间），按点位世界 x 从左到右排列，每间 cam_x/cam_y 取对应点位坐标，
##   trigger_x 按模板相对中心的固定偏移跟随，其余字段（highs / ground_enemies / spawn 带 / 标记）
##   沿用模板（超出模板数的房间复用最后一间模板）。因此挪动 Enemy/Room 点位即可改变房间中心。
## 约束：
##   1) 房间内所有高台中心距画面左右边缘 ≥ 40px，且在竖向视野内完整露出；
##   2) spawn_left / spawn_right 是该房间画面外可走进画面的实地刷怪带 [x_min, x_max, 参考地面y]，
##      为空表示该侧没有可用的画外实地；都可用时按 LEFT_SPAWN_CHANCE 优先左侧；
##   3) trigger_x：玩家1越过此横坐标、且两人都进入房间安全区时，相机开始进房滑行；
##   4) cam_y 已按"可见地面人物脚底留白 + 最高藤蔓投手顶部留白"逐房核算。
## 备查（地形扫描）：G0[64..760,328] G1[1200..1440,328] G2[1548..1650,264] G3[2272..2800,264]
##   G4[2976..3056,264] G5[3312..3376,264] G6[3760..3840,264] G7[3952..4048,200]
##   G8[4832..5010,264] G9[5360..5436,264] G10[5560..5650,200] G11[6064..6192,328]
##   G12[6512..6640,392] G13[6720..7184,360] G14[7248..7392,392] G15[7504..7548,328]
##   G16[7664..7776,264] G17[8384..8608,264] 台阶平台[4656..4816,54]。
## 刷怪带按当前房间机位（Enemy/Room 点位）的视野 [cam_x-426.67, cam_x+426.67] 逐房校准：
## 生成点须完全在镜头外（距边缘 >= SPAWN_EDGE_CLEAR=28）且落在可走进画面的平地上，
## 优先贴近画面边缘以缩短入画等待。空数组表示该侧无可用画外实地。
const ROOM_TEMPLATES := [
	{
		# 视野 [357,1211]；左侧画外 G0[64..760,328] 向右走入，右侧画外 G1[1200..1440,328] 向左走入。
		# 第一间房只出史莱姆（ground_enemies 为史莱姆上限，实际 2~4 只按左右各 1~2 配）。
		"name": "R01_start_meadow",
		"cam_x": 784.0, "cam_y": 256.0, "trigger_x": 690.0,
		"highs": [0, 1], "ground_enemies": 4, "only_slimes": true,
		"spawn_left": [64.0, 329.0, 328.0], "spawn_right": [1239.0, 1440.0, 328.0],
	},
	{
		# 视野 [1365,2219]；左侧画外 G1[1200..1440,328] 向右走入，右侧画外 G3[2272..2800,264] 向左走入。
		"name": "R02_vine_steps",
		"cam_x": 1792.0, "cam_y": 256.0, "trigger_x": 1610.0,
		"highs": [2, 3], "ground_enemies": 4,
		"spawn_left": [1200.0, 1337.0, 328.0], "spawn_right": [2272.0, 2796.0, 264.0],
	},
	{
		# 视野 [2933,3787]；左侧画外 G3[2272..2800,264] 经凹地走上 G4，右侧画外 G7[3952..4048,200] 向左走入。
		"name": "R03_high_road",
		"cam_x": 3360.0, "cam_y": 224.0, "trigger_x": 3048.0,
		"highs": [4, 5, 6], "ground_enemies": 7,
		"spawn_left": [2500.0, 2796.0, 264.0], "spawn_right": [3952.0, 4044.0, 200.0],
	},
	{
		# 视野 [3989,4843]；左侧画外 G6[3760..3840,264] 向右走入，右侧画外 G8[4832..5010,264] 向左走入。
		"name": "R04_sky_terraces",
		"cam_x": 4416.0, "cam_y": 224.0, "trigger_x": 4000.0,
		"highs": [7, 8], "ground_enemies": 6, "boar_allowed": true,
		"spawn_left": [3764.0, 3838.0, 264.0], "spawn_right": [4871.0, 5006.0, 264.0],
	},
	{
		# 视野 [5797,6651]；左侧无紧邻的画外实地，右侧画外 G13[6720..7184,360] 向左走入。
		"name": "R05_bridge_gate",
		"cam_x": 6224.0, "cam_y": 272.0, "trigger_x": 4860.0,
		"highs": [9, 10], "ground_enemies": 7, "boar_allowed": true,
		"spawn_left": [], "spawn_right": [6720.0, 7180.0, 360.0],
	},
	{
		# 视野 [6485,7339]；左侧画外 G11[6064..6192,328] 向右走入，右侧画外 G15[7504..7548,328] 向左走入。
		"name": "R06_high_canopy",
		"cam_x": 6912.0, "cam_y": 320.0, "trigger_x": 6100.0,
		"highs": [11, 12, 13], "ground_enemies": 8, "boar_allowed": true,
		"spawn_left": [6064.0, 6188.0, 328.0], "spawn_right": [7504.0, 7546.0, 328.0],
	},
	{
		# 视野 [7781,8635]；左侧画外 G16[7664..7776,264] 向右走入，右侧画面外已无实地。
		"name": "R07_last_gate",
		"cam_x": 8208.0, "cam_y": 192.0, "trigger_x": 7705.0,
		"highs": [14, 15, 16], "ground_enemies": 8, "boar_allowed": true,
		"spawn_left": [7664.0, 7753.0, 264.0], "spawn_right": [],
	},
]

@export var enable_debug_print := true
@export var enemy_speed_scale := 1.5   # 实例上提高移速，让"从远处走来"不至于太慢
@export var rng_seed := 0              # 调试/测试用：非 0 时固定随机种子；0 表示每次随机
## 镜头高度轨道（Path2D，位于 new_forest 根下，场景里自己画曲线）：
## 探索态相机 y 由该曲线按世界 x 采样决定，房间战斗态仍锁固定机位。留空则退回原地形层次跟随。
@export var camera_track_path: NodePath = NodePath("../CameraTrack")

var player: Node2D
var drop_target: Node = null
var _camera_track: Path2D = null        # 关卡内的镜头高度轨道（new_forest/CameraTrack）
var _rooms: Array[Dictionary] = []       # 运行时房间表：按 Enemy/Room 点位构建
var _room_states: Array[Dictionary] = []
var _active_room := -1
var _serial := 0
var _rng := RandomNumberGenerator.new()
var _prologue_moss: Node = null
var _boss: Node2D = null


func _ready() -> void:
	_camera_track = get_node_or_null(camera_track_path) as Path2D
	await get_tree().physics_frame
	player = get_tree().get_first_node_in_group("players") as Node2D
	if drop_target == null:
		drop_target = _find_drop_target()
	_build_rooms()
	_init_room_states()
	_spawn_all_single_vines()
	_spawn_prologue_moss()


## 关卡内是否配置了有效的镜头高度轨道（至少两个烘焙点）。
func has_camera_track() -> bool:
	return _camera_track != null and _camera_track.curve != null \
		and _camera_track.curve.get_baked_points().size() >= 2


## 在镜头轨迹（new_forest/CameraTrack）上按给定世界 x 取世界坐标点；
## 曲线按 x 单调前进，x 超出端点则钳到端点，y 线性插值。无有效轨道返回 (NAN, NAN)。
func track_point_at_x(x: float) -> Vector2:
	if not has_camera_track():
		return Vector2(NAN, NAN)
	var pts := _camera_track.curve.get_baked_points()
	var xf := _camera_track.global_transform
	var first: Vector2 = xf * pts[0]
	var last: Vector2 = xf * pts[pts.size() - 1]
	var cx := clampf(x, first.x, last.x)
	if cx <= first.x:
		return first
	if cx >= last.x:
		return last
	for i in range(pts.size() - 1):
		var a: Vector2 = xf * pts[i]
		var b: Vector2 = xf * pts[i + 1]
		if (cx >= a.x and cx <= b.x) or (cx >= b.x and cx <= a.x):
			var span := b.x - a.x
			if is_zero_approx(span):
				return a
			return Vector2(cx, lerpf(a.y, b.y, clampf((cx - a.x) / span, 0.0, 1.0)))
	return Vector2(NAN, NAN)


## 镜头轨迹在给定世界 x 处的 y（兼容旧接口）。
func track_y_at_x(x: float) -> float:
	return track_point_at_x(x).y


## 游戏开始时就在 Enemy/Single 的每个 Marker2D 位置固定放一只藤蔓投手（不随机、不移动、一直待在原地）。
## 按房间 trigger_x 区间认领归属房间，加入该房间 live 列表参与清怪判定。
func _spawn_all_single_vines() -> void:
	var single := get_node_or_null("Single")
	if single == null:
		return
	var count := 0
	for m in single.get_children():
		if not (m is Marker2D):
			continue
		var marker := m as Marker2D
		var idx := _room_index_for_x(marker.global_position.x)
		if idx < 0:
			continue
		var live: Array = _room_states[idx]["live"]
		_spawn_vine_at(marker.global_position.x, marker.global_position.y, live)
		count += 1
	if enable_debug_print:
		print("[Spawner] 开局固定生成 %d 只 Single 藤蔓投手（不随进房激活）" % count)


## 返回 x 所属的房间下标：区间 [_rooms[i].trigger_x, _rooms[i+1].trigger_x)，最后一间到无穷；
## x 小于第一间 trigger_x 时归入第一间（0），避免开局段之前的 Single 点位被丢弃。
func _room_index_for_x(x: float) -> int:
	var idx := 0
	for i in _rooms.size():
		if x >= float(_rooms[i]["trigger_x"]):
			idx = i
	return idx


## 开局固定生成 1 只苔藓团子（位于开局画面内）；击败掉蛋、孵化成玩家二之后才开始刷房间敌人。
func _spawn_prologue_moss() -> void:
	if is_instance_valid(_prologue_moss):
		return
	var gy := _spawn_ground_y(PROLOGUE_MOSS_X, PROLOGUE_MOSS_GROUND_Y)
	if is_nan(gy):
		gy = PROLOGUE_MOSS_GROUND_Y
	_prologue_moss = _spawn_node("moss_pet", Vector2(PROLOGUE_MOSS_X, gy - float(FOOT_LIFT["moss_pet"])))
	if enable_debug_print and _prologue_moss != null:
		print("[Spawner] 开局苔藓团子 @ (%.0f, %.0f)" % [PROLOGUE_MOSS_X, gy])


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("players") as Node2D
		return
	if drop_target == null:
		drop_target = _find_drop_target()
	_update_active_room(delta)


## 按 Enemy/Room 下的 Marker2D 点位构建运行时房间表 _rooms。
## 房间数 = 点位数（当前共 7 间，按世界 x 从左到右排列）；每间 cam_x/cam_y 取对应点位坐标，
## trigger_x 沿用模板相对中心的偏移，其余字段沿用模板（超出模板数复用最后一间）。
## 若场景暂无 Room 点位，则退回模板本身。
func _build_rooms() -> void:
	_rooms.clear()
	var room_node := get_node_or_null("Room")
	var markers: Array[Marker2D] = []
	if room_node != null:
		for child in room_node.get_children():
			if child is Marker2D:
				markers.append(child as Marker2D)
	markers.sort_custom(func(a: Marker2D, b: Marker2D) -> bool:
		return a.global_position.x < b.global_position.x)
	if markers.is_empty():
		for tpl in ROOM_TEMPLATES:
			_rooms.append((tpl as Dictionary).duplicate(true))
		return
	for i in markers.size():
		var tpl: Dictionary = ROOM_TEMPLATES[mini(i, ROOM_TEMPLATES.size() - 1)]
		var room: Dictionary = tpl.duplicate(true)
		var center: Vector2 = markers[i].global_position
		var trigger_offset: float = float(tpl["trigger_x"]) - float(tpl["cam_x"])
		room["name"] = "R%02d_%s" % [i + 1, String(markers[i].name)]
		room["cam_x"] = center.x
		room["cam_y"] = center.y
		room["trigger_x"] = center.x + trigger_offset
		_rooms.append(room)
	if enable_debug_print:
		print("[Spawner] 按 Enemy/Room 构建 %d 间房，中心点位：" % _rooms.size())
		for i in _rooms.size():
			print("[Spawner]   R%02d %s 中心(%.0f, %.0f) trigger_x=%.0f" % [
				i + 1, str(_rooms[i]["name"]), float(_rooms[i]["cam_x"]),
				float(_rooms[i]["cam_y"]), float(_rooms[i]["trigger_x"])])


func _init_room_states() -> void:
	_room_states.clear()
	for i in _rooms.size():
		_room_states.append({
			"activated": false, "pending": [], "spawn_timer": 0.0, "live": [],
		})
	_active_room = -1
	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	if enable_debug_print:
		print("[Spawner] 建立 %d 个战斗房间（Single 固定藤蔓点位 %d）" % [
			_rooms.size(), _single_marker_count()])


## 调试/测试用：重设随机种子（0 表示恢复随机）。
func set_seed(value: int) -> void:
	rng_seed = value
	if value != 0:
		_rng.seed = value
	else:
		_rng.randomize()


## 房间表接口（相机状态机读取）。
func get_room_count() -> int:
	return _rooms.size()


func get_room(room_index: int) -> Dictionary:
	if room_index < 0 or room_index >= _rooms.size():
		return {}
	return _rooms[room_index]


## 相机到达固定机位（LOCKED）时调用：排好普通敌人的画外生成列表。
## 固定藤蔓投手已在 _ready() 生成并归属本房间 live，这里不再重复生成。
## cam_pos 是锁定后的相机 global_position（此时相机可能还在缓动，不能用当前相机位置算视野）。
func activate_room(room_index: int, cam_pos: Vector2) -> void:
	if room_index < 0 or room_index >= _rooms.size() or room_index >= _room_states.size():
		return
	_active_room = room_index
	var state: Dictionary = _room_states[room_index]
	if bool(state["activated"]):
		return
	state["activated"] = true
	var room: Dictionary = _rooms[room_index]
	var cam := get_viewport().get_camera_2d()
	var half_w := 640.0 / 0.75 * 0.5
	if cam != null:
		half_w = get_viewport_rect().size.x / cam.zoom.x * 0.5
	var view_center := cam_pos
	if cam != null:
		view_center += cam.offset
	# 普通敌人：生成点全部落在镜头视野边缘之外（按左右概率分侧），再自己走进画面。
	var pending := _build_room_spawn_list(room, view_center, half_w)
	state["pending"] = pending
	state["spawn_timer"] = SPAWN_START_DELAY
	if enable_debug_print:
		print("[Spawner] 房间 %d（%s）锁定：机位 (%.0f, %.0f)，待入画 %d" % [
			room_index + 1, str(room["name"]), cam_pos.x, cam_pos.y,
			pending.size()])


## 当前房间是否已清空：已激活、待生成列表为空、存活列表里没有活着的敌人（含固定藤蔓投手）。
func is_room_clear(room_index: int) -> bool:
	if room_index < 0 or room_index >= _room_states.size():
		return false
	var state: Dictionary = _room_states[room_index]
	if not bool(state["activated"]):
		return false
	if not (state["pending"] as Array).is_empty():
		return false
	for e in (state["live"] as Array):
		if is_instance_valid(e) and not (e as Node).is_queued_for_deletion() and int(e.get("hp")) > 0:
			return false
	return true


## 当前房间仍存活的敌人列表（测试/调试用）。
func room_live_enemies(room_index: int) -> Array:
	var out: Array = []
	if room_index < 0 or room_index >= _room_states.size():
		return out
	for e in (_room_states[room_index]["live"] as Array):
		if is_instance_valid(e) and int(e.get("hp")) > 0:
			out.append(e)
	return out


## 当前是否有未清空的房间（兼容旧接口）。
func is_wave_active() -> bool:
	return _active_room >= 0 and not is_room_clear(_active_room)


## 当前所有已生成且进入相机视野的存活敌人数（含固定藤蔓投手，测试/调试用）。
func live_enemies_in_view() -> int:
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return 0
	var view_size := get_viewport_rect().size / cam.zoom
	var center := cam.global_position + cam.offset
	var rect := Rect2(center - view_size * 0.5, view_size)
	var n := 0
	for state in _room_states:
		for e in (state["live"] as Array):
			if is_instance_valid(e) and int(e.get("hp")) > 0 \
					and rect.has_point((e as Node2D).global_position):
				n += 1
	return n


func _update_active_room(delta: float) -> void:
	if _active_room < 0 or _active_room >= _room_states.size():
		return
	var state: Dictionary = _room_states[_active_room]
	if not bool(state["activated"]):
		return
	var live: Array = state["live"]
	for k in range(live.size() - 1, -1, -1):
		var e = live[k]
		if not is_instance_valid(e) or e.is_queued_for_deletion() or int(e.get("hp")) <= 0:
			live.remove_at(k)
	var pending: Array = state["pending"]
	if pending.is_empty():
		return
	state["spawn_timer"] = float(state["spawn_timer"]) - delta
	if float(state["spawn_timer"]) > 0.0:
		return
	var item: Dictionary = pending.pop_front()
	_spawn_ground_at(str(item["kind"]), float(item["x"]), float(item["y"]), live)
	state["spawn_timer"] = SPAWN_GAP if not pending.is_empty() else 0.0


## 统计 Enemy/Single 下的固定藤蔓点位数量（仅用于启动日志）。
func _single_marker_count() -> int:
	var single := get_node_or_null("Single")
	if single == null:
		return 0
	var n := 0
	for m in single.get_children():
		if m is Marker2D:
			n += 1
	return n


## 为房间排普通敌人的画外生成点：
##  - 史莱姆：每个可用侧各 1~2 只（两侧都会出现），整房总数上限 SLIME_MAX_COUNT；
##  - 非史莱姆：标注 only_slimes 的房间（第一间）只有史莱姆；未标注 boar_allowed 的房间（第 2、3 间）
##    只出孢子菇；标注 boar_allowed 的后段房间野猪一般 2~3 只、最多 BOAR_MAX_COUNT 只，其余补孢子菇；
##  - 分侧：非史莱姆按 LEFT_SPAWN_CHANCE 分到左右（左侧概率更高），只有一侧可用时全走该侧；
##  - 落点：每侧从靠画面边缘的一侧按 SPAWN_SPACING 排开（越靠画面边缘越先生成、先入画），
##    两侧按离画面边缘的名次交错排列。
func _build_room_spawn_list(room: Dictionary, view_center: Vector2, half_w: float) -> Array:
	var out: Array = []
	var total := int(room["ground_enemies"])
	if total <= 0:
		return out
	var only_slimes := bool(room.get("only_slimes", false))
	var boar_allowed := bool(room.get("boar_allowed", false))
	var left_band: Array = room["spawn_left"]
	var right_band: Array = room["spawn_right"]
	var has_left := left_band.size() >= 3
	var has_right := right_band.size() >= 3
	if not has_left and not has_right:
		return out
	var sides: Array[int] = []
	if has_left:
		sides.append(-1)
	if has_right:
		sides.append(1)

	# 1) 史莱姆按侧配：每个可用侧 1~2 只（两侧都会出现），整房不超过 SLIME_MAX_COUNT 与房间总人数
	var side_slimes := {-1: 0, 1: 0}
	var slime_budget := mini(total, SLIME_MAX_COUNT)
	var slime_total := 0
	for side in sides:
		var want := 2 if _rng.randf() < SLIME_TWO_CHANCE else 1
		var got := clampi(want, 0, slime_budget - slime_total)
		side_slimes[side] = got
		slime_total += got
	var side_kinds := {-1: [], 1: []}
	for side in sides:
		for i in int(side_slimes[side]):
			(side_kinds[side] as Array).append("slime")
	if only_slimes:
		total = slime_total

	# 2) 其余普通敌人：野猪只在允许的后段房间出现（一般 2~3 只、最多 4 只），剩余补孢子菇
	var extra := total - slime_total
	var extra_kinds: Array[String] = []
	if extra > 0:
		var boar_count := 0
		if boar_allowed:
			var roll := _rng.randf()
			if roll < BOAR_TWO_CHANCE:
				boar_count = 2
			elif roll < BOAR_TWO_CHANCE + BOAR_THREE_CHANCE:
				boar_count = 3
			else:
				boar_count = 4
			boar_count = clampi(boar_count, BOAR_MIN_COUNT, mini(BOAR_MAX_COUNT, extra))
		for i in boar_count:
			extra_kinds.append("boar")
		for i in range(boar_count, extra):
			extra_kinds.append("spore")
		# 洗牌避免野猪总是先出
		for i in range(extra_kinds.size() - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var tmp: String = extra_kinds[i]
			extra_kinds[i] = extra_kinds[j]
			extra_kinds[j] = tmp
	for kind in extra_kinds:
		var side := 1
		if has_left and has_right:
			side = -1 if _rng.randf() < LEFT_SPAWN_CHANCE else 1
		elif has_left:
			side = -1
		(side_kinds[side] as Array).append(kind)

	# 每侧洗牌让种类出现顺序混合
	for side in sides:
		var arr2: Array = side_kinds[side]
		for i in range(arr2.size() - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var tmp: String = arr2[i]
			arr2[i] = arr2[j]
			arr2[j] = tmp

	var side_slots := {-1: [], 1: []}
	for side in [-1, 1]:
		var assigned: Array = side_kinds[side]
		if assigned.is_empty():
			continue
		var band: Array = left_band if side < 0 else right_band
		var band_lo := float(band[0])
		var band_hi := float(band[1])
		var hint := float(band[2])
		var edge_x := view_center.x + float(side) * half_w
		var lo := band_lo
		var hi := band_hi
		if side < 0:
			hi = minf(hi, edge_x - SPAWN_EDGE_CLEAR)
		else:
			lo = maxf(lo, edge_x + SPAWN_EDGE_CLEAR)
		if lo > hi:
			push_warning("[Spawner] 房间刷怪带在镜头外不可用：side=%d band=[%.0f, %.0f] edge=%.1f" % [
				side, band_lo, band_hi, edge_x])
			continue
		var n := assigned.size()
		var step := SPAWN_SPACING
		if n > 1:
			step = minf(SPAWN_SPACING, (hi - lo) / float(n - 1))
		for i in n:
			# side<0：hi 靠画面左缘（先入画）；side>0：lo 靠画面右缘（先入画）。
			var want_x := hi - float(i) * step if side < 0 else lo + float(i) * step
			want_x = clampf(want_x, lo, hi)
			var spot := _pick_offscreen_spot(want_x, hint, side, edge_x, band_lo, band_hi)
			if is_nan(spot.x):
				push_warning("[Spawner] 房间刷怪带找不到镜头外平地：side=%d want=%.0f hint=%.0f" % [
					side, want_x, hint])
				continue
			(side_slots[side] as Array).append({"kind": assigned[i], "x": spot.x, "y": spot.y, "side": side})
	var left_slots: Array = side_slots[-1]
	var right_slots: Array = side_slots[1]
	var li := 0
	var ri := 0
	while li < left_slots.size() or ri < right_slots.size():
		if li < left_slots.size():
			out.append(left_slots[li])
			li += 1
		if ri < right_slots.size():
			out.append(right_slots[ri])
			ri += 1
	return out


## 从期望位置附近找一个"完全在镜头外 + 落在刷怪带内 + 平地"的落点。
func _pick_offscreen_spot(want_x: float, hint_y: float, side: int, edge_x: float,
		band_lo: float, band_hi: float) -> Vector2:
	var lo := band_lo
	var hi := band_hi
	if side < 0:
		hi = minf(hi, edge_x - SPAWN_EDGE_CLEAR)
	else:
		lo = maxf(lo, edge_x + SPAWN_EDGE_CLEAR)
	for off_value in [0.0, -6.0, 6.0, -12.0, 12.0, -18.0, 18.0, -24.0, 24.0, -32.0, 32.0]:
		var cx := clampf(want_x + float(off_value), lo, hi)
		var spot := _find_flat_offscreen(cx, hint_y, side, edge_x, lo, hi)
		if not is_nan(spot.x):
			return spot
	# 兜底：从靠画面边缘的一侧向远处按 6px 扫描，取第一个可用落点。
	var steps := int(maxf(1.0, ceil((hi - lo) / 6.0)))
	for s in steps + 1:
		var cx := clampf(hi - float(s) * 6.0 if side < 0 else lo + float(s) * 6.0, lo, hi)
		var spot := _find_flat_offscreen(cx, hint_y, side, edge_x, lo, hi)
		if not is_nan(spot.x):
			return spot
	return Vector2(NAN, NAN)


func _find_flat_offscreen(want_x: float, hint_y: float, side: int, edge_x: float,
		lo: float, hi: float) -> Vector2:
	for off in [0.0, -8.0, 8.0, -16.0, 16.0, -24.0, 24.0, -32.0, 32.0]:
		var spot := _find_flat(want_x + float(off), hint_y)
		if is_nan(spot.x):
			continue
		if spot.x < lo or spot.x > hi:
			continue
		if side < 0 and spot.x > edge_x - SPAWN_EDGE_CLEAR + 0.01:
			continue
		if side > 0 and spot.x < edge_x + SPAWN_EDGE_CLEAR - 0.01:
			continue
		if absf(spot.y - hint_y) > SPAWN_MAX_HEIGHT_DIFF:
			continue
		return spot
	return Vector2(NAN, NAN)


func _spawn_vine_at(x: float, foot_y: float, live: Array) -> void:
	var node := _spawn_node("vine", Vector2(x, foot_y - float(FOOT_LIFT["vine"])))
	if node != null:
		live.append(node)


func _spawn_ground_at(kind: String, x: float, ground_y: float, live: Array) -> void:
	var node := _spawn_node(kind, Vector2(x, ground_y - float(FOOT_LIFT.get(kind, 24.0))))
	if node != null:
		live.append(node)


## 游戏开始时直接在 Enemy/Boss/BossBorn 点位放置第一关最终 BossMossGuardian，
## 与 Enemy/Single 的固定藤蔓投手一样待在原地等待玩家（不随进房触发、不突然出现）。
## Boss 不再依赖 BossTrigger、地面射线校正或整合场景自行计算出生点。
func spawn_final_boss() -> Node2D:
	if is_instance_valid(_boss) and not _boss.is_queued_for_deletion():
		return _boss
	var marker := get_node_or_null("Boss/BossBorn") as Node2D
	if marker == null:
		push_warning("[Spawner] 找不到 Enemy/Boss/BossBorn，无法生成最终 Boss")
		return null
	var spawn_pos := marker.global_position
	_boss = BOSS_SCENE.instantiate() as Node2D
	if _boss == null:
		return null
	_boss.name = "BossMossGuardian"
	add_child(_boss)
	_boss.global_position = spawn_pos
	if drop_target == null:
		drop_target = _find_drop_target()
	if _boss.has_signal("drop_requested") and drop_target != null \
			and is_instance_valid(drop_target):
		_boss.connect("drop_requested", Callable(drop_target, "spawn"))
	print("[Boss] 第一关最终 Boss 在 BossBorn 点位生成 @ (%.0f, %.0f)" % [spawn_pos.x, spawn_pos.y])
	return _boss


func _spawn_node(kind: String, spawn_pos: Vector2) -> Node2D:
	var node := _scene_for(kind).instantiate() as Node2D
	if node == null:
		return null
	_serial += 1
	node.name = "P%d_%s_%02d" % [_serial, kind, _serial]
	node.position = spawn_pos
	_boost_speed(node)
	if node.has_signal("drop_requested") and drop_target != null and is_instance_valid(drop_target):
		if not node.is_connected("drop_requested", Callable(drop_target, "spawn")):
			node.connect("drop_requested", Callable(drop_target, "spawn"))
	add_child(node)
	if enable_debug_print:
		print("[Spawner] 生成 %s @ (%.0f, %.0f)" % [kind, spawn_pos.x, spawn_pos.y])
	return node


func _boost_speed(node: Node) -> void:
	for prop in ["move_speed", "chase_speed", "patrol_speed"]:
		var v: Variant = node.get(prop)
		if v is float or v is int:
			node.set(prop, float(v) * enemy_speed_scale)


## 找平地落点：中心及左右 12px 高差 <=12 才算平地，斜坡/台阶处跳过。
func _find_flat(x: float, hint_y: float) -> Vector2:
	for off in [0.0, -16.0, 16.0, -32.0, 32.0]:
		var cx := x + float(off)
		var gy := _spawn_ground_y(cx, hint_y)
		if is_nan(gy):
			continue
		var gl := _spawn_ground_y(cx - 12.0, hint_y)
		var gr := _spawn_ground_y(cx + 12.0, hint_y)
		if is_nan(gl) or is_nan(gr):
			continue
		if absf(gr - gl) > 12.0:
			continue
		return Vector2(cx, gy)
	return Vector2(NAN, NAN)


func _spawn_ground_y(x: float, hint_y: float) -> float:
	var space := get_world_2d().direct_space_state
	var query := PhysicsRayQueryParameters2D.create(
		Vector2(x, hint_y - 40.0), Vector2(x, hint_y + 500.0), GROUND_MASK)
	query.collide_with_areas = false
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return NAN
	return float((hit["position"] as Vector2).y)


func _scene_for(kind: String) -> PackedScene:
	match kind:
		"spore": return SPORE_SCENE
		"slime": return SLIME_SCENE
		"boar": return BOAR_SCENE
		"vine": return VINE_SCENE
		"moss_pet": return MOSS_PET_SCENE
		"fox": return FOX_SCENE
	return SPORE_SCENE


func _find_drop_target() -> Node:
	var group := get_tree().get_nodes_in_group("drop_spawner")
	if not group.is_empty():
		return group[0]
	var root := get_tree().current_scene
	if root != null:
		var n := root.find_child("DropSpawner", true, false)
		if n != null and n.has_method("spawn"):
			return n
	return null
