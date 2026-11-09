class_name Pickup
extends Area2D
## 地上拾取物：由掉落生成器 drop_spawner 生成。
##
## 拾取方式（2026-10 改动）：改为玩家按 E 主动拾取，不再"走过即捡"。
##   玩家侧逻辑：找最近的 pickups 组物品 → 调 try_pickup(self)。
##
## 本脚本只负责：物品外观、初始化、掉落寿命与最后闪烁、pickups 分组、消失。
## 金币/经验/血瓶效果、计数和 HUD 更新都由玩家与 HUD 负责，这里不重复实现。
##
## 接口约定：
##   setup(item_id, amount)            初始化（掉落生成器调用）
##   try_pickup(player) -> bool        拾取入口：玩家接受才消失，成功时发 item_picked
##
## 掉落保留 30s，最后 5s 闪烁（enemy-rules.md §2）。

signal item_picked(item_id: String, amount: int)

const TEX_BY_ITEM := {
	"coin": preload("res://assets/sprites/items/item_coin.png"),
	"xp_shard": preload("res://assets/sprites/items/item_xp.png"),
	"health_potion": preload("res://assets/sprites/items/item_potion.png"),
}
# 各物品显示缩放（源图尺寸不一，统一显示到 ~16~20px）
const SCALE_BY_ITEM := {
	"coin": 0.12,
	"xp_shard": 0.1,
	"health_potion": 0.12,
	"pet_egg_moss": 0.18,
}
const LIFETIME := 30.0
const BLINK_LAST := 5.0
const COLLECT_TIME := 0.18   # 拾取时的上浮淡出时间

@onready var sprite: Sprite2D = $Sprite
@onready var col: CollisionShape2D = $CollisionShape2D

var item_id: String = ""
var amount: int = 1

var _picked := false          # 已拾取：挡住重复调用（同帧多次 / 多个玩家）
var _float_tween: Tween
var _blink_tween: Tween

func _ready() -> void:
	add_to_group("pickups")
	# 纯物体：拾取交给玩家主动扫描 pickups 组，自己不需要检测别人；
	# 仍保留 monitorable，玩家若想改用 Area2D 检测也接得上
	monitoring = false
	# 宠物蛋需要稳定贴地，不做上下浮动
	if item_id != "pet_egg_moss":
		_start_float()
	_start_lifetime()

func setup(item: String, amt: int = 1) -> void:
	item_id = item
	amount = amt
	# 注意：setup 可能在节点挂树前被调用，@onready 的 sprite 尚为 null，故用 $Sprite 直接取
	var s := $Sprite as Sprite2D
	if TEX_BY_ITEM.has(item):
		s.texture = TEX_BY_ITEM[item]
	elif item == "pet_egg_moss":
		var egg_atlas := AtlasTexture.new()
		egg_atlas.atlas = preload("res://assets/sprites/enemies/pet_moss_egg__spritesheet.png")
		egg_atlas.region = Rect2(40.0, 70.0, 180.0, 205.0)
		s.texture = egg_atlas
	if SCALE_BY_ITEM.has(item):
		s.scale = Vector2(SCALE_BY_ITEM[item], SCALE_BY_ITEM[item])
	# 宠物蛋：把贴图底边对齐节点原点（节点原点即地面），避免蛋悬空或陷地
	if item == "pet_egg_moss":
		s.position.y = -205.0 * 0.5 * s.scale.y
		if _float_tween != null and _float_tween.is_valid():
			_float_tween.kill()

## E 键拾取入口：由玩家调用。
## 只有玩家明确接受（receive_pickup 返回 true）才真正消失并广播 item_picked；
## 玩家拒绝（例如血瓶满血不要、背包上限）时物品留在原地。
func try_pickup(player: Node) -> bool:
	if _picked or not is_instance_valid(player):
		return false
	if not player.has_method("receive_pickup"):
		push_warning("[Pickup] %s 没有 receive_pickup(item_id, amount) 接口，捡不走 %s" % [player.name, item_id])
		return false
	# 约定玩家返回 bool；万一实现成 void（返回 null）按"接受"处理，避免物品永远捡不走
	var res: Variant
	if item_id == "pet_egg_moss":
		res = player.call("receive_pickup", item_id, amount, global_position)
	else:
		res = player.call("receive_pickup", item_id, amount)
	if res is bool and not (res as bool):
		return false
	_picked = true
	item_picked.emit(item_id, amount)
	_play_collect()
	return true

## 拾取反馈：停止浮动/闪烁，上浮淡出后销毁（效果统一走这里，调用方不用再 queue_free）
func _play_collect() -> void:
	if _float_tween != null and _float_tween.is_valid():
		_float_tween.kill()
	if _blink_tween != null and _blink_tween.is_valid():
		_blink_tween.kill()
	sprite.modulate.a = 1.0
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(sprite, "position:y", sprite.position.y - 10.0, COLLECT_TIME)
	t.tween_property(sprite, "modulate:a", 0.0, COLLECT_TIME)
	t.chain().tween_callback(queue_free)

func _start_float() -> void:
	_float_tween = create_tween().set_loops()
	_float_tween.tween_property(sprite, "position:y", -3.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_float_tween.tween_property(sprite, "position:y", 0.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

## 寿命：用 Timer 子节点而不是 await 计时器，节点被提前拾取销毁时不会留下悬空回调
func _start_lifetime() -> void:
	var before_blink := Timer.new()
	before_blink.one_shot = true
	before_blink.wait_time = LIFETIME - BLINK_LAST
	before_blink.timeout.connect(_start_blink)
	add_child(before_blink)
	before_blink.start()

func _start_blink() -> void:
	if _picked:
		return
	_blink_tween = create_tween().set_loops()
	_blink_tween.tween_property(sprite, "modulate:a", 0.2, 0.25)
	_blink_tween.tween_property(sprite, "modulate:a", 1.0, 0.25)
	var expire := Timer.new()
	expire.one_shot = true
	expire.wait_time = BLINK_LAST
	expire.timeout.connect(_expire)
	add_child(expire)
	expire.start()

func _expire() -> void:
	if _picked:
		return
	queue_free()
