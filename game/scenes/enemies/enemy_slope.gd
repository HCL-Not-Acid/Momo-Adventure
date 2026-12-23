class_name EnemySlope
extends RefCounted
## 敌人的斜坡地面适配（new_forest 的 TileMapLayer 斜边瓦片，最陡约 45°）。
##
## 解决三类问题：
##  1) 旧探测是「从固定脚底往下 20px 的竖直短射线」：上坡/下坡时前方地面超出窗口
##     → 命中为空 → 被当成孤立边缘/断崖 → 敌人不停左右折返、冲锋起步即收。
##     这里改成以「旋转后的真实脚底」为基准，向上抬 40px、向下探 40px，
##     并用命中点与脚底的高度差区分「连续坡面」与「断崖/下一层平台」。
##  2) 旧代码多处以 `collider is StaticBody2D` 过滤，而主地面是 TileMapLayer，
##     命中永远不算地面；这里统一排除 CharacterBody2D（角色），地形一律有效。
##  3) 敌人根节点从不旋转，轴对齐矩形底边只有一角压在斜坡上，另一半脚底悬空。
##     这里用左右脚两条竖直射线直接量出坡角（不依赖 get_floor_normal，
##     避免"旋转→法线变→目标角变"的反馈震荡），把整个敌人平滑旋转到坡面角度；
##     碰撞体底边与坡面平行 → 两脚贴地，水平速度被 move_and_slide 投影成沿坡移动。
##
## 注意：Godot 4 的 up_direction 与 velocity 都是世界坐标，旋转根节点**不要**补偿
## up_direction（补偿会把重力方向转斜，敌人会沿坡滑走）；实测 is_on_floor() 仍稳定。
## 精灵是子节点，局部坐标随根节点一起转，各敌人原有的脚底对齐公式无需改动。

const PROBE_UP := 40.0            # 从脚底再向上抬，覆盖上坡段（最陡 45° × 30px 前探 ≈ 30px）
const PROBE_DOWN := 40.0          # 向下探，覆盖下坡段
const SLOPE_TOLERANCE := 48.0     # 命中点与脚底高差在此内视为连续坡面；超出=断崖/下一层
const MAX_SLOPE_ANGLE := 0.80     # 约 46°，与 Godot 默认 floor_max_angle(45°) 对齐，留出一点余量
const ALIGN_RATE := 12.0          # 旋转平滑系数（越大越跟手）
const FLOOR_MAX_ANGLE := 0.90     # 约 51.6°：略放宽，避免 45° 斜坡恰在默认边界被判成墙

## 旋转后真实的脚底世界坐标：局部 (0, FOOT_OFFSET) 经根节点变换，不再是 y + FOOT_OFFSET
static func foot_pos(body: Node2D, foot_offset: float) -> Vector2:
	return body.to_global(Vector2(0.0, foot_offset))

## 某 x 处的地面世界 y（竖直射线，排除自己与角色）；打不到返回 NAN
static func ground_y(body: CharacterBody2D, x: float, from_y: float, to_y: float,
		mask: int) -> float:
	# 平地↔斜坡的瓦片拼接处常有一条 2~8px 宽的碰撞细缝：细射线恰好落进缝里
	# 会打空 → 被误判成断崖 → 敌人在交界处反复折返。脱靶时用小偏移重试跨缝。
	for off: float in [0.0, -4.0, 4.0, -8.0, 8.0]:
		var g := _ground_y_once(body, x + off, from_y, to_y, mask)
		if not is_nan(g):
			return g
	return NAN

static func _ground_y_once(body: CharacterBody2D, x: float, from_y: float, to_y: float,
		mask: int) -> float:
	var space := body.get_world_2d().direct_space_state
	var excl: Array[RID] = [body.get_rid()]
	# 玩家/其它敌人挡在前面时，排除它再打一次，避免把"有地面"误判成断崖
	for _attempt in 2:
		var query := PhysicsRayQueryParameters2D.create(Vector2(x, from_y), Vector2(x, to_y), mask)
		query.exclude = excl
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return NAN
		var col: Object = hit.get("collider")
		if col is CharacterBody2D:
			excl.append((col as CharacterBody2D).get_rid())
			continue
		return (hit["position"] as Vector2).y
	return NAN

## 取任意角色脚底的世界 y（矩形碰撞体底边；取不到按 20px 兜底）
static func target_foot_y(target: Node2D) -> float:
	for c in target.find_children("*", "CollisionShape2D", true, false):
		var cs := c as CollisionShape2D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		if cs.shape is RectangleShape2D:
			var s := (cs.shape as RectangleShape2D).size
			return target.global_position.y + cs.position.y + s.y * 0.5
	return target.global_position.y + 20.0

## 本体与目标脚下是否为同一块连续可行走地面（目标跳起时按"脚下地面"判断）。
## 跨平台时返回 false：敌人只巡逻待机（并朝玩家 x 靠拢），不追击、不进入攻击状态。
##
## 关键修复：旧版只比"本体脚底地面"与"目标脚底地面"两个点的高度差，坡度每 24px
## 就会抬高约 24px，相隔几十像素就超过 48px 容差 → 斜坡上被误判成不同平台 →
## 敌人立刻退出追击、原地来回折返却不攻击。改成沿水平路径密采样：
## 相邻采样点高差都在容差内（连续坡面/平地）才算同一平面；断崖/下一层平台会因
## 高差突变或打空而返回 false。
static func on_same_platform(body: CharacterBody2D, target: Node2D, foot_offset: float,
		mask: int, tolerance: float = 48.0) -> bool:
	if target == null:
		return false
	var foot := foot_pos(body, foot_offset)
	var target_y := target_foot_y(target)
	var sx := foot.x
	var tx := (target as Node2D).global_position.x
	# 沿路径逐段采样地面：相邻高差都在容差内 = 连续坡面；打空/突变 = 断崖或另一层
	var prev := ground_y(body, sx, foot.y - 40.0, foot.y + 320.0, mask)
	if is_nan(prev):
		return false
	var steps := clampi(ceili(absf(tx - sx) / 24.0), 1, 48)
	for i in range(1, steps + 1):
		var x := lerpf(sx, tx, float(i) / float(steps))
		var g := ground_y(body, x, prev - 56.0, prev + 80.0, mask)
		if is_nan(g) or absf(g - prev) > tolerance:
			return false
		prev = g
	# 终点地面与目标脚下地面接近即可（目标跳起时按脚下平台算，不用贴空中脚底）
	var g_target := ground_y(body, tx, target_y - 12.0, target_y + 320.0, mask)
	if is_nan(g_target):
		return false
	return absf(g_target - prev) <= tolerance * 2.0

## 不同平面时的巡逻方向：玩家在远处就朝其 x 靠拢（在玩家附近来回走），
## 已进入 near 范围则保持当前方向继续来回，避免原地打转。
## 只在"朝玩家那侧还有地面"时才改向，否则保留 cur_dir 交给调用方的边缘折返逻辑，
## 避免每帧和折返逻辑抢方向导致原地抖动。
static func patrol_dir_toward(body: CharacterBody2D, target: Node2D, cur_dir: float,
		foot_offset: float, mask: int, probe_dist: float, near: float = 40.0) -> float:
	if target == null:
		return cur_dir
	var dx := (target as Node2D).global_position.x - body.global_position.x
	if absf(dx) <= near:
		return cur_dir
	var want := signf(dx)
	if want != 0.0 and has_floor_ahead(body, want, probe_dist, foot_offset, mask):
		return want
	return cur_dir

## 无目标/跨平台时的巡逻节奏：走一段、停一段（状态仍是待机/巡逻，不会进攻击态）
static func patrol_velocity(body: Node2D, delta: float, dir: float, speed: float) -> float:
	var walking: bool = bool(body.get_meta("patrol_walking", true))
	var left: float = float(body.get_meta("patrol_rest_left", 1.8))
	left -= delta
	if left <= 0.0:
		walking = not walking
		left = 1.8 if walking else 0.7
	body.set_meta("patrol_walking", walking)
	body.set_meta("patrol_rest_left", left)
	return dir * speed if walking else 0.0

## 前方 dir 方向是否还有可落脚的地面（斜坡不再被误判断崖）
static func has_floor_ahead(body: CharacterBody2D, dir: float, probe_dist: float,
		foot_offset: float, mask: int) -> bool:
	# 旋转后局部 (0, FOOT_OFFSET) 的世界 x 也会偏移，前探必须基于真实脚底
	var foot := foot_pos(body, foot_offset)
	var x := foot.x + dir * probe_dist
	var ground := ground_y(body, x, foot.y - PROBE_UP, foot.y + PROBE_DOWN, mask)
	if is_nan(ground):
		return false
	# 高度差过大说明是深坑或下一层平台，仍要拦住，避免冲下坡/掉层
	return absf(ground - foot.y) <= SLOPE_TOLERANCE

## 目标坡角：左右脚各打一条竖直射线，用两点高度差算坡面倾角（与节点当前旋转无关）
## 必须按全跨度（half_w）量角：刚体只有一条底边，角度要拟合"两脚角"的连线，
## 短基线只反映局部坡度，宽体（Boss 半宽 48）转过去反而一角悬空一角入地。
static func target_angle(body: CharacterBody2D, half_w: float, foot_offset: float,
		mask: int) -> float:
	# 旋转后真实两脚会偏离"未旋转脚底"±(half_w·sinθ + foot·(1−cosθ))，探测窗口要加宽
	var t := absf(body.rotation)
	var dev := half_w * sin(t) + foot_offset * (1.0 - cos(t))
	var y := body.global_position.y + foot_offset
	var from_y := y - PROBE_UP - dev
	var to_y := y + PROBE_DOWN + dev
	var left := ground_y(body, body.global_position.x - half_w, from_y, to_y, mask)
	var right := ground_y(body, body.global_position.x + half_w, from_y, to_y, mask)
	if is_nan(left) or is_nan(right):
		return 0.0
	# 差太大是台阶/断崖，不按坡处理，保持水平；容差随跨度归一（固定值会把宽体
	# 在陡坡上正常的高差误判成台阶）
	if absf(right - left) > 2.0 * half_w * tan(MAX_SLOPE_ANGLE) + 8.0:
		return 0.0
	return clampf(atan2(right - left, 2.0 * half_w), -MAX_SLOPE_ANGLE, MAX_SLOPE_ANGLE)

## 在 move_and_slide() 之后调用：平滑把敌人贴合坡面；离地/平地自动回正
static func align(body: CharacterBody2D, delta: float, half_w: float, foot_offset: float,
		mask: int) -> void:
	if body.floor_max_angle < FLOOR_MAX_ANGLE:
		body.floor_max_angle = FLOOR_MAX_ANGLE
	var t := target_angle(body, half_w, foot_offset, mask)
	body.rotation = lerp_angle(body.rotation, t, clampf(delta * ALIGN_RATE, 0.0, 1.0))
	# 头顶血条是显示层：抵消身体倾斜，保持水平（否则会跟着坡角一起歪）
	for child in body.get_children():
		if child is EnemyHpBar:
			(child as Node2D).rotation = -body.rotation
