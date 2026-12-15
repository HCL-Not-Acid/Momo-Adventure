class_name EnemyRoot
extends RefCounted
## 敌人的"根缚定身"（苔藓玩家2 / 苔藓伙伴的根须命中效果）。
##
## 对外接口（由敌人脚本提供）：
##   func apply_root(duration: float) -> void
## 苔藓命中后调用 apply_root(1.0)，把敌人定住 1 秒。
##
## 设计要点（与需求一一对应）：
##  1) **不禁用物理处理**：绝不能用 set_physics_process(false)——
##     那会让重力、落地判定、受伤与死亡流程一起停摆，
##     跳跃中���史莱姆会永远悬在空中。定身只限制"主动移动"，
##     敌人的 _physics_process 照常每帧运行。
##  2) **保留重力与落地**：定身期间 velocity.y 不动，
##     敌人该下落就下落、该落地就落地，跳跃中的史莱姆能正常落回地面。
##  3) **压制主动水平移动**：定身期间敌人的巡逻/追击/冲锋逻辑不得再写入
##     velocity.x，否则会出现"定身了还在横冲"或"定身结束后速度残留"。
##     做法是每帧在敌人写入水平速度之后，把 velocity.x 强制清零。
##  4) **受伤与死亡照常**：take_damage / _die 不受影响，定身期间照样能被打死，
##     死亡动画与掉落照常。
##
## Boss 不接入本机制（沿用玩家侧现有规则：没有 apply_root 就走原来的分支）。

const ROOT_META := &"root_until_ms"   # 记录定身结束时刻（毫秒），用 Time 取系统时钟

## 是否处于定身状态
static func is_rooted(body: Node) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	var until: int = int(body.get_meta(ROOT_META, 0))
	if until <= 0:
		return false
	return Time.get_ticks_msec() < until

## 施加定身：duration 秒内敌人不能主动移动
static func apply(body: Node, duration: float) -> void:
	if body == null or not is_instance_valid(body):
		return
	var ms := int(maxf(duration, 0.0) * 1000.0)
	if ms <= 0:
		return
	var until := Time.get_ticks_msec() + ms
	# 已有定身时取更晚的结束时刻（不缩短已生效的定身）
	var old: int = int(body.get_meta(ROOT_META, 0))
	if old > until:
		until = old
	body.set_meta(ROOT_META, until)

## 清除定身（死亡/复位时用）
static func clear(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	body.set_meta(ROOT_META, 0)

## 定身期间压制主动水平移动：敌人写完 velocity.x 后调用一次，把水平速度清零。
## gravity（velocity.y）不���动，敌人照常下落与落地。
## 返回是否处于定身状态（敌人可用它决定是否播放"被定住"的反馈）。
static func clamp_movement(body: Node) -> bool:
	if not is_rooted(body):
		return false
	var cb := body as CharacterBody2D
	if cb == null:
		return true
	cb.velocity.x = 0.0
	return true
