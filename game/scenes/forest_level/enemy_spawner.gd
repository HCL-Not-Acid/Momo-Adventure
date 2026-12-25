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
##   - 分批出现：敌人较多的房间按 2~3 只一批生成（批内间隔 SPAWN_GAP），一批出完后停顿
##     BATCH_PAUSE 秒（约 3 秒）再放下一批，批内落点在整条刷怪带上尽量拉开，避免一堆怪挤在一起；
##   - 总敌人数很少的房间（≤ SMALL_ROOM_MAX_ENEMIES，如第一间只出 2~4 只史莱姆）整间作为一批快速放完
##     （从左右两侧交替或从单侧依次出现），不等批间停顿；
##   - 已出过敌人且场上全部被清空、队列还有剩余时，跳过批间等待立刻开始下一批，绝不让玩家干等；
##   - 史莱姆数量逐房递减：前段每侧 1~2 只（单房最多 SLIME_MAX_COUNT(4) 只），后段房间减少到 0~2 只；
##   - 野猪只在后段房间出现（前三个房间没有），单房 1~3 只、最多 BOAR_MAX_COUNT(3) 只；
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
const SPAWN_GAP := 0.35             # 同一批内相邻敌人逐个生成的间隔
const SPAWN_START_DELAY := 0.2      # 锁房后第一只地面敌人出现前的短暂停顿（藤蔓先就位）
## 分批出现：敌人较多的房间按 2~3 只一批生成，一批结束停顿 BATCH_PAUSE 秒再出下一批（约 3 秒）。
const BATCH_MIN_ENEMIES := 2
const BATCH_MAX_ENEMIES := 3
const BATCH_PAUSE := 3.0
## 批内同侧相邻落点的最小间距（刷怪带太窄放不下 3 只时自动改为每批 2 只）。
const BATCH_MIN_SPACING := 44.0
## 小房间（队列总数 ≤ SMALL_ROOM_MAX_ENEMIES，例如第一间只出 2~4 只史莱姆）：整间一批快速出完，
## 相邻间隔 SMALL_ROOM_SPAWN_GAP，看起来是左右两侧（或单侧）接连出现，而不是打一只等一只。
const SMALL_ROOM_MAX_ENEMIES := 4
const SMALL_ROOM_SPAWN_GAP := 0.15
const SPAWN_EDGE_CLEAR := 28.0      # 地面敌人生成中心距画面边缘的最小距离（约半个身位，保证初始整个人在画外）
const SPAWN_MAX_HEIGHT_DIFF := 100.0 # 落点与刷怪带参考地面的最大允许高差，防止落到别的层
const SPAWN_CLEAR_RETRY := 0.1      # 生成点被其它敌人占着时的重试间隔（秒）
const SPAWN_CLEAR_MARGIN := 2.0     # 生成点与已有敌人本体之间至少留出的空隙
const SPAWN_HALF := {
	"spore": Vector2(24.0, 24.0), "slime": Vector2(16.0, 16.0), "boar": Vector2(24.0, 24.0),
	"vine": Vector2(24.0, 24.0), "moss_pet": Vector2(16.0, 16.0), "fox": Vector2(16.0, 16.0),
}

## 左右两侧都有可用刷怪带时，每只普通敌人刷在左侧的概率（左侧略高）。
const LEFT_SPAWN_CHANCE := 0.65
## 藤蔓投手改由 Enemy/Single 的固定点位生成，不再按高台随机概率出现。
## 史莱姆总数按房间模板的 slime_min~slime_max 掷出（受 SLIME_MAX_COUNT 与房间总人数约束）；
## 两侧都有可用刷怪带且总数≥2 时先各 1 只（两侧都会出现），剩余随机补到未满 SLIME_MAX_PER_SIDE 的一侧；
## 只有一侧可用时全部走该侧，仍不超过每侧上限。前段房间 2~4 只，后段房间递减到 0~2 只。
const SLIME_MAX_COUNT := 4
const SLIME_MAX_PER_SIDE := 2
const SLIME_DEFAULT_MIN := 0
const SLIME_DEFAULT_MAX := SLIME_MAX_COUNT
## 野猪：只在标注 boar_allowed 的后段房间（第 4 间起）出现；单房 1~3 只，最多 BOAR_MAX_COUNT(3) 只。
const BOAR_MIN_COUNT := 1
const BOAR_MAX_COUNT := 3
const BOAR_ONE_CHANCE := 0.30    # 1 只
const BOAR_TWO_CHANCE := 0.40    # 2 只
const BOAR_THREE_CHANCE := 0.30  # 3 只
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
##      它同时是 Single 藤蔓投手归属区间的下界，需保证每只藤蔓落在其归属房间的画面内；
##   4) cam_y 已按"可见地面人物脚底留白 + 最高藤蔓投手顶部留白"逐房核算。
## 备查（地形扫描）：G0[64..760,328] G1[1200..1440,328] G2[1548..1650,264] G3[2272..2800,264]
##   G4[2976..3056,264] G5[3312..3376,264] G6[3760..3840,264] G7[3952..4048,200]
##   G8[4832..5010,264] G9[5360..5436,264] G10[5560..5650,200] G11[6064..6192,328]
##   G12[6512..6640,392] G13[6720..7184,360] G14[7248..7392,392] G15[7504..7548,328]
##   G16[7664..7776,264] G17[8384..8608,264] 台阶平台[4656..4816,54]；G17 右侧下坡后 y=200 平地[8736..8800]。
## 刷怪带按当前房间机位（Enemy/Room 点位）的视野 [cam_x-426.67, cam_x+426.67] 逐房校准：
## 生成点须完全在镜头外（距边缘 >= SPAWN_EDGE_CLEAR=28）且落在可走进画面的平地上，
## 优先贴近画面边缘以缩短入画等待。空数组表示该侧无可用画外实地。
## 敌人构成随房间推进：史莱姆 R01/R02 为 2~4 只、R03/R04 减到 1~3 只、R05/R06/R07 减到 0~2 只；
##   野猪从第 4 间起出现（boar_allowed），单房 1~3 只。
const ROOM_TEMPLATES := [
	{
		# 视野 [357,1211]；左侧画外 G0[64..760,328] 向右走入，右侧画外 G1[1200..1440,328] 向左走入。
		# 第一间房只出史莱姆（ground_enemies 为史莱姆上限，实际 2~4 只按左右各 1~2 配）。
		"name": "R01_start_meadow",
		"cam_x": 784.0, "cam_y": 256.0, "trigger_x": 690.0,
		"highs": [0, 1], "ground_enemies": 4, "only_slimes": true,
		"slime_min": 2, "slime_max": 4,
		"spawn_left": [64.0, 329.0, 328.0], "spawn_right": [1239.0, 1440.0, 328.0],
	},
	{
		# 视野 [1365,2219]；左侧画外 G1[1200..1440,328] 向右走入，右侧画外 G3[2272..2800,264] 向左走入。
		"name": "R02_vine_steps",
		"cam_x": 1792.0, "cam_y": 256.0, "trigger_x": 1610.0,
		"highs": [2, 3], "ground_enemies": 4,
		"slime_min": 2, "slime_max": 4,
		"spawn_left": [1200.0, 1337.0, 328.0], "spawn_right": [2272.0, 2796.0, 264.0],
	},
	{
		# 视野 [2933,3787]；左侧画外 G3[2272..2800,264] 经凹地走上 G4，右侧画外 G7[3952..4048,200] 向左走入。
		"name": "R03_high_road",
		"cam_x": 3360.0, "cam_y": 224.0, "trigger_x": 3048.0,
		"highs": [4, 5, 6], "ground_enemies": 7,
		"slime_min": 1, "slime_max": 3,
		"spawn_left": [2500.0, 2796.0, 264.0], "spawn_right": [3952.0, 4044.0, 200.0],
	},
	{
		# 视野 [3989,4843]；左侧画外 G6[3760..3840,264] 向右走入，右侧画外 G8[4832..5010,264] 向左走入。
		"name": "R04_sky_terraces",
		"cam_x": 4416.0, "cam_y": 224.0, "trigger_x": 4000.0,
		"highs": [7, 8], "ground_enemies": 6, "boar_allowed": true,
		"slime_min": 1, "slime_max": 3,
		"spawn_left": [3764.0, 3838.0, 264.0], "spawn_right": [4871.0, 5006.0, 264.0],
	},
	{
		# 视野 [5797,6651]；左侧无紧邻的画外实地，右侧画外 G13[6720..7184,360] 向左走入。
		"name": "R05_bridge_gate",
		"cam_x": 6224.0, "cam_y": 272.0, "trigger_x": 4860.0,
		"highs": [9, 10], "ground_enemies": 7, "boar_allowed": true,
		"slime_min": 1, "slime_max": 3,
		"spawn_left": [], "spawn_right": [6720.0, 7180.0, 360.0],
	},
	{
		# 视野 [6485,7339]；左侧画外 G11[6064..6192,328] 向右走入，右侧画外 G15[7504..7548,328] 向左走入。
		"name": "R06_high_canopy",
		"cam_x": 6912.0, "cam_y": 320.0, "trigger_x": 6100.0,
		"highs": [11, 12, 13], "ground_enemies": 8, "boar_allowed": true,
		"slime_min": 0, "slime_max": 2,
		"spawn_left": [6064.0, 6188.0, 328.0], "spawn_right": [7504.0, 7546.0, 328.0],
	},
	{
		# 视野 [7781,8635]；左侧画外 G16[7664..7776,264] 向右走入，右侧画面外已无实地。
		"name": "R07_last_gate",
		"cam_x": 8208.0, "cam_y": 192.0, "trigger_x": 7705.0,
		"highs": [14, 15, 16], "ground_enemies": 8, "boar_allowed": true,
		"slime_min": 0, "slime_max": 2,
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
			"small_room": false, "spawned_any": false,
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
	state["small_room"] = pending.size() <= SMALL_ROOM_MAX_ENEMIES
	state["spawned_any"] = false
	if enable_debug_print:
		print("[Spawner] 房间 %d（%s）锁定：机位 (%.0f, %.0f)，待入画 %d%s" % [
			room_index + 1, str(room["name"]), cam_pos.x, cam_pos.y,
			pending.size(), "（小房间一次性快出）" if bool(state["small_room"]) else ""])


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
	# 已经出过敌人、而场上敌人全部被清空、队列却还有剩余时：跳过批间等待，立刻开始下一批，
	# 避免“清空敌人后还要干等下一批从画外走进来”；但仍分批生成，不一口气全放出来挤成一团。
	if bool(state.get("spawned_any", false)) and live.is_empty():
		state["spawn_timer"] = 0.0
	state["spawn_timer"] = float(state["spawn_timer"]) - delta
	if float(state["spawn_timer"]) > 0.0:
		return
	# 生成点还被上一批/前面的敌人占着（慢速怪还没走出刷怪带）：等它走开再生成，绝不在别人身上叠着出生
	if not _spawn_spot_clear(pending[0]):
		state["spawn_timer"] = SPAWN_CLEAR_RETRY
		return
	var item: Dictionary = pending.pop_front()
	_spawn_ground_at(str(item["kind"]), float(item["x"]), float(item["y"]), live)
	state["spawned_any"] = true
	if pending.is_empty():
		state["spawn_timer"] = 0.0
		return
	var gap := SPAWN_GAP
	if bool(state.get("small_room", false)):
		gap = SMALL_ROOM_SPAWN_GAP
	elif bool(item.get("batch_end", false)):
		gap = BATCH_PAUSE
	state["spawn_timer"] = gap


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
##  - 史莱姆：按房间模板 slime_min~slime_max 掷总数（前段 2~4 只、后段递减到 0~2 只），
##    受 SLIME_MAX_COUNT 与房间总人数限制；两侧都有可用带且总数≥2 时先各 1 只（两侧都会出现），
##    剩余随机补到未满 SLIME_MAX_PER_SIDE 的一侧；只有一侧可用时全走该侧，仍受单侧上限约束；
##  - 非史莱姆：标注 only_slimes 的房间（第一间）只有史莱姆；未标注 boar_allowed 的房间（第 2、3 间）
##    只出孢子菇；标注 boar_allowed 的后段房间（第 4~6 间）野猪 1~3 只、最多 BOAR_MAX_COUNT 只，其余补孢子菇；
##  - 分侧：非史莱姆按 LEFT_SPAWN_CHANCE 分到左右（左侧概率更高），只有一侧可用时全走该侧；
##  - 分批：敌人总数 > SMALL_ROOM_MAX_ENEMIES 时按 2~3 只一批；批内同一侧的多只在刷怪带上等距拉开，
##    越靠画面边缘越先生成、先入画，两侧按离画面边缘的名次交错排列；每批最后一个元素带 batch_end=true。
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

	# 1) 史莱姆总数：按房间模板 slime_min~slime_max 掷出（不超过房间总人数与 SLIME_MAX_COUNT），
	#    两侧都有带且总数≥2 时先两侧各 1 只，剩余随机补到未满 SLIME_MAX_PER_SIDE 的一侧。
	var slime_min := clampi(int(room.get("slime_min", SLIME_DEFAULT_MIN)), 0, SLIME_MAX_COUNT)
	var slime_max := clampi(int(room.get("slime_max", SLIME_DEFAULT_MAX)), slime_min, SLIME_MAX_COUNT)
	var slime_cap := mini(total, slime_max)
	var slime_total := 0
	if slime_cap > 0:
		slime_total = _rng.randi_range(mini(slime_min, slime_cap), slime_cap)
	if sides.size() == 1:
		# 只有一侧可用：数量不能超过单侧上限（SLIME_MAX_PER_SIDE）
		slime_total = mini(slime_total, SLIME_MAX_PER_SIDE)
	var side_slimes := {-1: 0, 1: 0}
	if sides.size() == 1:
		side_slimes[sides[0]] = slime_total
	elif slime_total >= 2:
		side_slimes[-1] = 1
		side_slimes[1] = 1
		var remain := slime_total - 2
		while remain > 0:
			var room_for_more: Array[int] = []
			for side in sides:
				if int(side_slimes[side]) < SLIME_MAX_PER_SIDE:
					room_for_more.append(side)
			if room_for_more.is_empty():
				break
			var pick: int = room_for_more[_rng.randi_range(0, room_for_more.size() - 1)]
			side_slimes[pick] += 1
			remain -= 1
	elif slime_total == 1:
		side_slimes[sides[_rng.randi_range(0, sides.size() - 1)]] = 1
	var side_kinds := {-1: [], 1: []}
	for side in sides:
		for i in int(side_slimes[side]):
			(side_kinds[side] as Array).append("slime")
	if only_slimes:
		total = slime_total

	# 2) 其余普通敌人：野猪只在允许的后段房间出现（单房 1~3 只、最多 BOAR_MAX_COUNT 只），剩余补孢子菇
	var extra := total - slime_total
	var extra_kinds: Array[String] = []
	if extra > 0:
		var boar_count := 0
		if boar_allowed:
			var roll := _rng.randf()
			if roll < BOAR_ONE_CHANCE:
				boar_count = 1
			elif roll < BOAR_ONE_CHANCE + BOAR_TWO_CHANCE:
				boar_count = 2
			else:
				boar_count = 3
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

	var bounds := {}
	for side in sides:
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
		bounds[side] = {"lo": lo, "hi": hi, "hint": hint, "edge": edge_x, "band_lo": band_lo, "band_hi": band_hi}

	# 左右交替排成一条生成序列（越靠前的越先入画）。
	var ordered: Array = []
	var left_queue: Array = (side_kinds[-1] as Array).duplicate()
	var right_queue: Array = (side_kinds[1] as Array).duplicate()
	while not left_queue.is_empty() or not right_queue.is_empty():
		# 视口较宽（stretch/aspect=expand）时，某侧刷怪带可能整体落在可视区内而被排除出 bounds；
		# 若此时仍无进展地空转，整局主线程会永久卡死。一旦本轮两侧都没能出队，
		# 说明剩余队列已无可用画外刷怪带，直接收尾避免死循环。
		var popped := false
		if not left_queue.is_empty() and bounds.has(-1):
			ordered.append({"kind": str(left_queue.pop_front()), "side": -1})
			popped = true
		if not right_queue.is_empty() and bounds.has(1):
			ordered.append({"kind": str(right_queue.pop_front()), "side": 1})
			popped = true
		if not popped:
			break
	if ordered.is_empty():
		return out

	# 分批：小房间整间一批；其余按 2~3 只一批，批内不足也照常。
	var batches: Array = []
	if ordered.size() <= SMALL_ROOM_MAX_ENEMIES:
		batches.append(ordered)
	else:
		var max_batch := BATCH_MAX_ENEMIES
		if bounds.size() == 1:
			var only: Dictionary = bounds[bounds.keys()[0]]
			var width := float(only["hi"]) - float(only["lo"])
			max_batch = clampi(int(floor(width / BATCH_MIN_SPACING)) + 1, BATCH_MIN_ENEMIES, BATCH_MAX_ENEMIES)
		else:
			for side in bounds:
				var width := float(bounds[side]["hi"]) - float(bounds[side]["lo"])
				if width < BATCH_MIN_SPACING:
					max_batch = BATCH_MIN_ENEMIES
		var idx := 0
		while idx < ordered.size():
			var remain := ordered.size() - idx
			var want := _rng.randi_range(BATCH_MIN_ENEMIES, max_batch)
			if remain <= max_batch:
				want = remain
			want = mini(want, remain)
			var batch: Array = []
			for j in want:
				batch.append(ordered[idx + j])
			idx += want
			batches.append(batch)

	# 逐批落位：同一批内同一侧的多只敌人在可用刷怪带上尽量等距拉开（不再整间共用 26px 固定间距），
	# 越靠前的越贴近画面边缘、先入画；批与批之间错开时间自然就不会挤在一起。
	for batch in batches:
		var side_seen := {-1: 0, 1: 0}
		var side_count := {-1: 0, 1: 0}
		for item in batch:
			side_count[int(item["side"])] += 1
		var batch_start := out.size()
		for bi in batch.size():
			var kind := str(batch[bi]["kind"])
			var side := int(batch[bi]["side"])
			var b: Dictionary = bounds.get(side, {})
			if b.is_empty():
				continue
			var lo := float(b["lo"])
			var hi := float(b["hi"])
			var n_side := int(side_count[side])
			var q := int(side_seen[side])
			side_seen[side] = q + 1
			var want_x := hi if side < 0 else lo
			if n_side > 1:
				var step := (hi - lo) / float(n_side - 1)
				want_x = hi - float(q) * step if side < 0 else lo + float(q) * step
			want_x = clampf(want_x, lo, hi)
			var spot := _pick_offscreen_spot(want_x, float(b["hint"]), side, float(b["edge"]), float(b["band_lo"]), float(b["band_hi"]))
			if is_nan(spot.x):
				push_warning("[Spawner] 房间刷怪带找不到镜头外平地：side=%d want=%.0f hint=%.0f" % [
					side, want_x, float(b["hint"])])
				continue
			out.append({"kind": kind, "x": spot.x, "y": spot.y, "side": side, "batch_end": false})
		if out.size() > batch_start:
			(out[out.size() - 1] as Dictionary)["batch_end"] = true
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


## 生成点是否空闲：待生成敌人按实际出生位置/体型算出的本体矩形（外扩 SPAWN_CLEAR_MARGIN）
## 不与场上任何存活敌人的本体矩形相交，否则等占位的敌人走开后再生成。
func _spawn_spot_clear(item: Dictionary) -> bool:
	var kind := str(item["kind"])
	var spawn_pos := Vector2(float(item["x"]), float(item["y"]) - float(FOOT_LIFT.get(kind, 24.0)))
	var half: Vector2 = SPAWN_HALF.get(kind, Vector2(24.0, 24.0))
	var rect := Rect2(spawn_pos - half - Vector2(SPAWN_CLEAR_MARGIN, SPAWN_CLEAR_MARGIN),
			half * 2.0 + Vector2(SPAWN_CLEAR_MARGIN, SPAWN_CLEAR_MARGIN) * 2.0)
	for n in get_tree().get_nodes_in_group("enemies"):
		if not (n is Node2D) or not is_instance_valid(n) or (n as Node).is_queued_for_deletion():
			continue
		var hv: Variant = n.get("hp")
		if hv != null and float(hv) <= 0.0:
			continue
		if rect.intersects(_enemy_body_rect(n as Node2D)):
			return false
	return true


## 敌人本体矩形：取根节点下直接挂着的矩形碰撞体（按当前旋转换算成轴对齐包围盒）。
func _enemy_body_rect(other: Node2D) -> Rect2:
	for c in other.get_children():
		var cs := c as CollisionShape2D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		if cs.shape is RectangleShape2D:
			var s := (cs.shape as RectangleShape2D).size
			var center := other.to_global(cs.position)
			var t := absf(other.rotation)
			if t > 0.01:
				var ex := absf(cos(t)) * s.x * 0.5 + absf(sin(t)) * s.y * 0.5
				var ey := absf(sin(t)) * s.x * 0.5 + absf(cos(t)) * s.y * 0.5
				return Rect2(center.x - ex, center.y - ey, ex * 2.0, ey * 2.0)
			return Rect2(center.x - s.x * 0.5, center.y - s.y * 0.5, s.x, s.y)
	return Rect2(other.global_position.x - 24.0, other.global_position.y - 24.0, 48.0, 48.0)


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
