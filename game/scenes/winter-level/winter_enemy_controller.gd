extends Node2D
## 第二关（冰雪遗迹）房间刷怪器：按"战斗房间表"刷怪，配合整合场景的固定机位相机状态机。
## 结构与第一关 forest_level/enemy_spawner.gd 相同，敌人换成第二关四种：
##   - 飞鸟（雪鸮 ice_owl）：类似史莱姆——每间都有，每个可用侧 1~2 只（两侧都会出现），整房最多 3 只；
##     第 1 间只出飞鸟；
##   - 冰雪孢子菇（ice_spore）：类似孢子菇——第 2 间起出现，补足房间剩余名额；
##   - 霜角鹿（ice_stag）：类似野猪——第 3 间起出现，单房 2~3 只；
##   - 灯笼菇（forest_lamp_shroom）：第 4 间起出现，数量与孢子菇相近（与孢子菇平分剩余名额）。
## 开局火狐（敌人形态）与场景最后的 Boss 由整合场景脚本自己生成，本脚本不生成它们。
## 相机锁定进房后调用 activate_room()：
##   - 普通敌人按左右两侧的镜头外刷怪带（spawn_left / spawn_right）逐个生成，再自己走进画面；
##   - 地面怪落在镜头外平地（避开坑/台阶），飞鸟按飞行高度在镜头外悬空进场；
##   - 未进入画面（未入画）的敌人不会发起攻击，见 enemy_engagement.gd。

const ICE_OWL_SCENE := preload("res://scenes/enemies/ice_owl_enemy.tscn")
const ICE_SPORE_SCENE := preload("res://scenes/enemies/ice_spore_enemy.tscn")
const ICE_STAG_SCENE := preload("res://scenes/enemies/ice_stag_enemy.tscn")
const LAMP_SHROOM_SCENE := preload("res://scenes/enemies/forest_lamp_shroom.tscn")

## 地面怪出生点相对地面的上抬量（脚底在节点 y+24，落地后靠重力自然落稳）。
const FOOT_LIFT := {
	"spore": 24.0, "stag": 24.0, "lamp": 24.0,
}

const GROUND_MASK := 2              # 只打地形层（layer2），避开玩家(layer1)与左右墙
const SPAWN_GAP := 0.55             # 同房间普通敌人逐个生成的间隔
const SPAWN_START_DELAY := 0.2      # 锁房后第一只敌人出现前的短暂停顿
const SPAWN_SPACING := 26.0         # 同侧敌人生成点的理想间距（优先集中在靠画面边缘一侧）
const SPAWN_EDGE_CLEAR := 28.0      # 地面敌人生成中心距画面边缘的最小距离（约半个身位，保证初始整个人在画外）
const SPAWN_MAX_HEIGHT_DIFF := 100.0 # 落点与刷怪带参考地面的最大允许高差，防止落到别的层

## 左右两侧都有可用刷怪带时，每只敌人刷在左侧的概率（左侧略高）。
const LEFT_SPAWN_CHANCE := 0.65
## 飞鸟按侧配：每个可用侧 1~2 只（两侧都会出现），OWL_TWO_CHANCE 为每侧出 2 只的概率；
## 整房飞鸟上限 OWL_MAX_COUNT(3) 只。
const OWL_MAX_COUNT := 3
const OWL_TWO_CHANCE := 0.35
const OWL_FLY_HEIGHT := 80.0        # 飞鸟在参考地面上空 80px 处进场
## 霜角鹿：只在标注 stag_allowed 的房间（第 3 间起）出现；单房 2~3 只（最多 STAG_MAX_COUNT(3) 只）。
const STAG_MIN_COUNT := 2
const STAG_MAX_COUNT := 3
const STAG_TWO_CHANCE := 0.60       # 2 只
const STAG_THREE_CHANCE := 0.40     # 3 只

## 战斗房间表（共 5 间，按玩家前进顺序）。为避免同一段场景反复成为下一间房，只保留 5 段
## 互不重叠、地形各异的场景：开头草地 → 谷地 → 台地 → 高台长桥 → 终段高台
## （原第 2 间草地与原第 5 间长草地已并入沿途探索，不再单独成房）。
## 视口 640x360、镜头 zoom 0.85、offset=(0,-112)：
##   可视宽 752.94（半宽 376.47），可视高 423.53；画面范围 x=[cam_x-376.47, cam_x+376.47]，
##   y=[cam_y-323.76, cam_y+99.76]（画面中心 y = cam_y + offset.y）。
## 约束：
##   1) cam_x / cam_y 是锁房固定机位；cam_y 按"房间中心地面 y - 48"取，画面底边比地面低约 52px；
##      cam_x 优先选不同地形段，相邻机位间距均约一个可视宽（不反复刷同一段场景）；
##   2) spawn_left / spawn_right 是该房间画面外可走进画面的实地刷怪带 [x_min, x_max, 参考地面y]，
##      为空表示该侧没有可用的画外实地；都可用时按 LEFT_SPAWN_CHANCE 优先左侧；
##      飞鸟不挑地形，只需刷怪带在画面外；地面怪要求刷怪带与房间地面连通/同层且不高于房间地面；
##   3) trigger_x：玩家1越过此横坐标、且两人都进入房间安全区时，相机开始进房滑行。
## 备查（实测主地面/斜坡；上方悬空跳台不列）：[0..464,256] 斜坡[466..480]→240 [480..1152,240]
##   斜坡[1155..1185]→224 [1184..1680,224] 斜坡[1682..1760]→272（经 240→256） [1762..2288,272]
##   斜坡[2290..2304]→256 [2304..2464,256] 斜坡[2467..2483]→240 [2483..2624,240] 斜坡[2627..2643]→224
##   [2643..2960,224] 斜坡[2961..2977]→208 [2977..3376,208] 斜坡[3379..3395]→224 [3395..3552,224]
##   斜坡[3549..3571]→240 [3571..4304,240] 台阶[4305..4321]→256 [4321..4464,256] 缺口[4465..4482]
##   [4483..4528,224] 斜坡[4532..4544]→208 [4544..4624,208] 跳台桥/坑[4624..4832]
##   [4832..4930,240] 斜坡→224 [4944..5360,224] [5400..5560,256]（上方 192 跳台） [5584..6096,256]
##   山丘[6098..6350]（256 上到 ~144 再下） [6352..6592,256] 缺口[6594..6622] 交错低地[6624..6950]
##   [6960..7070,272] 台阶→[7073..7359,256] 凹地[7360..7394,272] [7395..7450,256] 缺口[7456..7475]
##   [7480..7510,256] 坑[7516..7550,320] [7552..7822,256] 深坑[7824..7985] [7986..8592,256] 缺口[8594..8608]
##   凹槽[8610..8620] [8625..9119,256] 缺口[9120..9136] [9137..9872,208]（9296 起上方无跳台）
##   斜坡[9876..9888]→224 地图止于 x≈9892。
const ROOMS := [
	{
		# 开局草地（地面 y240）：左侧画外起点低地（y256，经 x≈466..480 斜坡上台）与右侧画外同层草地（y240）。
		# 第一间只出飞鸟；开局火狐已改为玩家走过 FOX_TRIGGER_X 后从画外走进来，
		# 本间在孵化出玩家2之前不会触发进房。
		"name": "R01_start_meadow",
		"cam_x": 480.0, "cam_y": 192.0, "trigger_x": 200.0,
		"ground_enemies": 3, "only_owls": true,
		"spawn_left": [10.0, 75.0, 256.0], "spawn_right": [890.0, 1140.0, 240.0],
	},
	{
		# 谷地（y272）：左侧画外 y224 高台经 x≈1682..1760 连续斜坡下到谷底，右侧画外 y240 草地经
		# x≈2467..2483→2627..2643 两段斜坡（240→224→…）与谷地连通；本间起加入冰雪孢子菇。
		"name": "R02_valley_spore",
		"cam_x": 2050.0, "cam_y": 224.0, "trigger_x": 1760.0,
		"ground_enemies": 6,
		"spawn_left": [1540.0, 1640.0, 224.0], "spawn_right": [2490.0, 2596.0, 240.0],
	},
	{
		# 台地（y224）：左侧画外 y256 草地经 x≈2467..2483（→240）、2627..2643（→224）斜坡进台地，
		# 右侧画外 y208 平台经 x≈2961..2977 斜坡（208→224）下到台地；本间起加入霜角鹿。
		"name": "R03_terrace_stag",
		"cam_x": 2800.0, "cam_y": 176.0, "trigger_x": 2520.0,
		"ground_enemies": 6, "stag_allowed": true,
		"spawn_left": [2320.0, 2395.0, 256.0], "spawn_right": [3210.0, 3340.0, 208.0],
	},
	{
		# 高台长桥（主路面 y192，x≈5392..6120；下方 y256 是带台阶的低地，怪会被跳台卡住不能刷）。
		# 桥面平整贯通：右侧画外同层桥面（y192，x≈6008..6110）向左直走进画面；左侧画外是
		# 更低的 y224 草地（隔着 x≈5336..5392 的上桥台阶），不能从左侧刷地面怪，故只设右侧刷怪带。
		# 本间起加入灯笼菇，四种敌人齐全。
		"name": "R04_high_bridge",
		"cam_x": 5600.0, "cam_y": 144.0, "trigger_x": 5440.0,
		"ground_enemies": 7, "stag_allowed": true, "lamp_allowed": true,
		"spawn_left": [], "spawn_right": [6008.0, 6108.0, 192.0],
	},
	{
		# 终段高台（主路面 y96，x≈8016..8656，平台中段 x≈8184 只有一道 8px 拼接细缝可正常走过；
		# 右侧经 x≈8652..8756 斜坡下到 y160 平台与 Boss 高台）。左侧画外同层高台
		# （y96，x≈8030..8092）向右走进画面；右侧画外已是更低一层（y160），不能从右侧刷地面怪，
		# 故只设左侧刷怪带。本间清完后走过 Boss 触发线 x=8900 进入终段 Boss 战。
		"name": "R05_last_field",
		"cam_x": 8500.0, "cam_y": 48.0, "trigger_x": 8200.0,
		"ground_enemies": 7, "stag_allowed": true, "lamp_allowed": true,
		"spawn_left": [8030.0, 8092.0, 96.0], "spawn_right": [],
	},
]

@export var enable_debug_print := true
@export var enemy_speed_scale := 1.5   # 实例上提高移速，让"从远处走来"不至于太慢
@export var rng_seed := 0              # 调试/测试用：非 0 时固定随机种子；0 表示每次随机

var player: Node2D
var drop_target: Node = null
var _room_states: Array[Dictionary] = []
var _active_room := -1
var _serial := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	await get_tree().physics_frame
	player = get_tree().get_first_node_in_group("players") as Node2D
	if drop_target == null:
		drop_target = _find_drop_target()
	_init_room_states()


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("players") as Node2D
		return
	if drop_target == null:
		drop_target = _find_drop_target()
	_update_active_room(delta)


func _init_room_states() -> void:
	_room_states.clear()
	for i in ROOMS.size():
		_room_states.append({
			"activated": false, "pending": [], "spawn_timer": 0.0, "live": [],
		})
	_active_room = -1
	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	if enable_debug_print:
		print("[WinterSpawner] 建立 %d 个战斗房间（第一间只出飞鸟，第2间+孢子菇，第3间+霜角鹿，第4间+灯笼菇）" % ROOMS.size())


## 调试/测试用：重设随机种子（0 表示恢复随机）。
func set_seed(value: int) -> void:
	rng_seed = value
	if value != 0:
		_rng.seed = value
	else:
		_rng.randomize()


## 房间表接口（相机状态机读取）。
func get_room_count() -> int:
	return ROOMS.size()


func get_room(room_index: int) -> Dictionary:
	if room_index < 0 or room_index >= ROOMS.size():
		return {}
	return ROOMS[room_index]


## 相机到达固定机位（LOCKED）时调用：排好本房间敌人的画外生成列表。
## cam_pos 是锁定后的相机 global_position（不能用此刻仍在缓动中的相机位置算视野）。
func activate_room(room_index: int, cam_pos: Vector2) -> void:
	if room_index < 0 or room_index >= ROOMS.size():
		return
	if _room_states.is_empty():
		_init_room_states()
	if room_index >= _room_states.size():
		return
	_active_room = room_index
	var state: Dictionary = _room_states[room_index]
	if bool(state["activated"]):
		return
	state["activated"] = true
	var room: Dictionary = ROOMS[room_index]
	var cam := get_viewport().get_camera_2d()
	var half_w := 640.0 / 0.85 * 0.5
	if cam != null:
		half_w = get_viewport_rect().size.x / cam.zoom.x * 0.5
	var view_center := cam_pos
	if cam != null:
		view_center += cam.offset
	var pending := _build_room_spawn_list(room, view_center, half_w)
	state["pending"] = pending
	state["spawn_timer"] = SPAWN_START_DELAY
	if enable_debug_print:
		print("[WinterSpawner] 房间 %d（%s）锁定：机位 (%.0f, %.0f)，待入画 %d" % [
			room_index + 1, str(room["name"]), cam_pos.x, cam_pos.y, pending.size()])


## 当前房间是否已清空：已激活、待生成列表为空、存活列表里没有活着的敌人。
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


## 当前房间待生成列表（测试/调试用，返回副本）。
func room_pending(room_index: int) -> Array:
	if room_index < 0 or room_index >= _room_states.size():
		return []
	var p: Array = _room_states[room_index]["pending"]
	return p.duplicate(true)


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
	var kind := str(item["kind"])
	if kind == "owl":
		_spawn_owl_at(float(item["x"]), float(item["y"]), live)
	else:
		_spawn_ground_at(kind, float(item["x"]), float(item["y"]), live)
	state["spawn_timer"] = SPAWN_GAP if not pending.is_empty() else 0.0


## 为房间排敌人的画外生成点：
##  - 飞鸟：每个可用侧 1~2 只（两侧都会出现），整房不超过 OWL_MAX_COUNT(3)；only_owls 房间只有飞鸟；
##  - 霜角鹿：仅标注 stag_allowed 的房间（第 3 间起）出现，2~3 只；
##  - 灯笼菇：仅标注 lamp_allowed 的房间（第 4 间起）出现，与孢子菇平分剩余名额（各至少 1 只，先给它们留 2 个名额）；
##  - 其余名额为冰雪孢子菇（第 2 间起）；
##  - 分侧：非飞鸟按 LEFT_SPAWN_CHANCE 分到左右（左侧概率更高），只有一侧可用时全走该侧；
##  - 落点：每侧从靠画面边缘的一侧按 SPAWN_SPACING 排开（越靠画面边缘越先生成、先入画），
##    两侧按离画面边缘的名次交错排列。
func _build_room_spawn_list(room: Dictionary, view_center: Vector2, half_w: float) -> Array:
	var out: Array = []
	var total := int(room["ground_enemies"])
	if total <= 0:
		return out
	var only_owls := bool(room.get("only_owls", false))
	var stag_allowed := bool(room.get("stag_allowed", false))
	var lamp_allowed := bool(room.get("lamp_allowed", false))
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

	# 1) 飞鸟按侧配：每个可用侧 1~2 只（两侧都会出现），整房不超过 OWL_MAX_COUNT 与房间总人数
	var side_owls := {-1: 0, 1: 0}
	var owl_budget := mini(total, OWL_MAX_COUNT)
	var owl_total := 0
	for side in sides:
		var want := 2 if _rng.randf() < OWL_TWO_CHANCE else 1
		var got := clampi(want, 0, owl_budget - owl_total)
		side_owls[side] = got
		owl_total += got
	var side_kinds := {-1: [], 1: []}
	for side in sides:
		for i in int(side_owls[side]):
			(side_kinds[side] as Array).append("owl")
	if only_owls:
		total = owl_total

	# 2) 霜角鹿：只在标注 stag_allowed 的房间出现（2~3 只）；灯笼菇房间先给孢子菇/灯笼菇各留 1 个名额
	var extra := total - owl_total
	var reserve_for_rest := 2 if lamp_allowed else 0
	var stag_count := 0
	if stag_allowed and extra >= STAG_MIN_COUNT + reserve_for_rest:
		var roll := _rng.randf()
		if roll < STAG_TWO_CHANCE:
			stag_count = 2
		elif roll < STAG_TWO_CHANCE + STAG_THREE_CHANCE:
			stag_count = 3
		else:
			stag_count = STAG_MAX_COUNT
		var stag_cap := mini(STAG_MAX_COUNT, extra - reserve_for_rest)
		stag_count = clampi(stag_count, STAG_MIN_COUNT, stag_cap)

	# 3) 剩余名额：孢子菇（第 2 间起）与灯笼菇（第 4 间起，与孢子菇平分，各至少 1 只）
	var rest := extra - stag_count
	var spore_count := 0
	var lamp_count := 0
	if rest > 0:
		if lamp_allowed:
			lamp_count = rest / 2
			spore_count = rest - lamp_count
		else:
			spore_count = rest
	var extra_kinds: Array[String] = []
	for i in stag_count:
		extra_kinds.append("stag")
	for i in spore_count:
		extra_kinds.append("spore")
	for i in lamp_count:
		extra_kinds.append("lamp")
	# 洗牌避免鹿总是先出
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
			push_warning("[WinterSpawner] 房间刷怪带在镜头外不可用：side=%d band=[%.0f, %.0f] edge=%.1f" % [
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
			var kind: String = assigned[i]
			if kind == "owl":
				# 飞鸟不挑地面，但进场点要在空旷空中：不与悬空平台/地形重叠、离下方地面留足高度
				var fly_y := hint - OWL_FLY_HEIGHT
				var owl_x := _pick_owl_sky_x(want_x, fly_y, side, edge_x, band_lo, band_hi)
				(side_slots[side] as Array).append({
					"kind": kind, "x": owl_x, "y": fly_y, "side": side,
				})
				continue
			var spot := _pick_offscreen_spot(want_x, hint, side, edge_x, band_lo, band_hi)
			if is_nan(spot.x):
				push_warning("[WinterSpawner] 房间刷怪带找不到镜头外平地：side=%d want=%.0f hint=%.0f kind=%s" % [
					side, want_x, hint, kind])
				continue
			(side_slots[side] as Array).append({"kind": kind, "x": spot.x, "y": spot.y, "side": side})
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


## 飞鸟进场点：在刷怪带内找一个仍在镜头外、空中净空的位置（附近有悬空平台则换旁边）。
func _pick_owl_sky_x(want_x: float, fly_y: float, side: int, edge_x: float,
		band_lo: float, band_hi: float) -> float:
	var lo := band_lo
	var hi := band_hi
	if side < 0:
		hi = minf(hi, edge_x - SPAWN_EDGE_CLEAR)
	else:
		lo = maxf(lo, edge_x + SPAWN_EDGE_CLEAR)
	if lo > hi:
		return want_x
	for off_value in [0.0, -8.0, 8.0, -16.0, 16.0, -24.0, 24.0, -32.0, 32.0, -48.0, 48.0]:
		var cx := clampf(want_x + float(off_value), lo, hi)
		if _is_owl_spawn_clear(cx, fly_y):
			return cx
	var steps := int(maxf(1.0, ceil((hi - lo) / 6.0)))
	for s in steps + 1:
		var cx := clampf(hi - float(s) * 6.0 if side < 0 else lo + float(s) * 6.0, lo, hi)
		if _is_owl_spawn_clear(cx, fly_y):
			return cx
	return want_x


## 飞鸟进场点是否在空中净空处：30x30 身体不与地形重叠，且离正下方地面至少 40px。
func _is_owl_spawn_clear(x: float, fly_y: float) -> bool:
	var space := get_world_2d().direct_space_state
	var shape := RectangleShape2D.new()
	shape.size = Vector2(30.0, 30.0)
	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = shape
	q.transform = Transform2D(0.0, Vector2(x, fly_y))
	q.collision_mask = GROUND_MASK
	q.collide_with_areas = false
	if not space.intersect_shape(q, 1).is_empty():
		return false
	var ray := PhysicsRayQueryParameters2D.create(
		Vector2(x, fly_y + 15.0), Vector2(x, fly_y + 400.0), GROUND_MASK)
	ray.collide_with_areas = false
	var hit := space.intersect_ray(ray)
	if hit.is_empty():
		return true
	return float((hit["position"] as Vector2).y) - (fly_y + 15.0) >= 40.0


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


func _spawn_owl_at(x: float, fly_y: float, live: Array) -> void:
	var node := _spawn_node("owl", Vector2(x, fly_y))
	if node != null:
		live.append(node)


func _spawn_ground_at(kind: String, x: float, ground_y: float, live: Array) -> void:
	var node := _spawn_node(kind, Vector2(x, ground_y - float(FOOT_LIFT.get(kind, 24.0))))
	if node != null:
		live.append(node)


func _spawn_node(kind: String, spawn_pos: Vector2) -> Node2D:
	var node := _scene_for(kind).instantiate() as Node2D
	if node == null:
		return null
	_serial += 1
	node.name = "W%d_%s_%02d" % [_serial, kind, _serial]
	node.position = spawn_pos
	_boost_speed(node)
	if node.has_signal("drop_requested"):
		if not node.is_connected("drop_requested", Callable(self, "_on_enemy_drop_requested")):
			node.connect("drop_requested", Callable(self, "_on_enemy_drop_requested").bind(kind))
	add_child(node)
	if enable_debug_print:
		print("[WinterSpawner] 生成 %s @ (%.0f, %.0f)" % [kind, spawn_pos.x, spawn_pos.y])
	return node


## 掉落：普通怪落在死亡位置；飞鸟在空中死亡时，掉落物落在玩家当前所站的平台上
## （用玩家脚底向下短射线取脚下的那层地形，而不是鸟尸正下方）。
func _on_enemy_drop_requested(drop_table_id: String, death_pos: Vector2, enemy_id: String,
		is_boss: bool, kind: String) -> void:
	var pos := death_pos
	if kind == "owl":
		var ground_y := _ground_below_player()
		if not is_nan(ground_y) and is_instance_valid(player):
			pos = Vector2(player.global_position.x, ground_y)
	if drop_target == null or not is_instance_valid(drop_target):
		drop_target = _find_drop_target()
	if drop_target != null and drop_target.has_method("spawn"):
		drop_target.call("spawn", drop_table_id, pos, enemy_id, is_boss)


## 玩家脚底正下方的地面顶边（只找脚下这层，排除玩家1/玩家2本体）。
func _ground_below_player() -> float:
	if not is_instance_valid(player):
		return NAN
	var space := get_world_2d().direct_space_state
	var from := player.global_position + Vector2(0.0, 16.0)   # 脚底 = 节点 y+20，从脚底上方起射
	var params := PhysicsRayQueryParameters2D.create(from, from + Vector2(0.0, 120.0), 3)
	params.collide_with_areas = false
	var exclude: Array[RID] = []
	for n in get_tree().get_nodes_in_group("players"):
		var body := n as PhysicsBody2D
		if body != null:
			exclude.append(body.get_rid())
	params.exclude = exclude
	var hit := space.intersect_ray(params)
	if hit.is_empty():
		return NAN
	return float(hit["position"].y)


func _boost_speed(node: Node) -> void:
	for prop in ["move_speed", "chase_speed", "patrol_speed", "hover_speed", "return_speed"]:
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
		# 落点还要能站得下 48x48 的地面怪：身体范围不得与跳台/上方地形重叠（否则会被卡在半空）
		if not _is_body_clear(cx, gy):
			continue
		return Vector2(cx, gy)
	return Vector2(NAN, NAN)


## 地面怪站在 (x, ground_y) 时，48x48 身体（两侧/底部各缩 2px 避开脚下地面）是否不与地形重叠。
func _is_body_clear(x: float, ground_y: float) -> bool:
	var shape := RectangleShape2D.new()
	shape.size = Vector2(44.0, 44.0)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, Vector2(x, ground_y - 24.0))
	query.collision_mask = GROUND_MASK
	query.collide_with_areas = false
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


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
		"owl": return ICE_OWL_SCENE
		"spore": return ICE_SPORE_SCENE
		"stag": return ICE_STAG_SCENE
		"lamp": return LAMP_SHROOM_SCENE
	return ICE_SPORE_SCENE


func _find_drop_target() -> Node:
	var group := get_tree().get_nodes_in_group("drop_spawner")
	if not group.is_empty():
		return group[0]
	var root := get_tree().current_scene
	if root != null:
		var n := root.find_child("DropSpawner", true, false)
		if n == null:
			n = root.find_child("TestDropSpawner", true, false)
		if n != null and n.has_method("spawn"):
			return n
	return null
