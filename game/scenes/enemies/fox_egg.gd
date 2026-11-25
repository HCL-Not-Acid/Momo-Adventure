class_name FoxEggPickup
extends Area2D
## 火狐灵宠蛋拾取物：火狐（敌人形态）死亡时由 fox_spirit_enemy 自行生成。
## 不走 drop_spawner/pickup：蛋外观由本板块唯一定义——
## 贴图取 pet_firefox_egg_spritesheet.png 待机第 1 帧（AtlasTexture region，不另切图片），
## 显示高 32px（与 32 体火狐一致）。
## 不改 pickup.gd / drop_spawner.gd 等他人文件；接口与 pickup.gd 保持一致：
##   pickups 分组 + try_pickup(player) -> bool；
##   蛋用 3 参数约定 receive_pickup(item_id, amount, 蛋的世界坐标)（同 pet_moss_egg，
##   PetManager 孵化在蛋的原位接续播放，不悬空）。
## 寿命 60s（enemy-rules.md §7），最后 5s 闪烁；蛋稳定贴地、不浮动。

signal item_picked(item_id: String, amount: int)

const ITEM_ID := "pet_firefox_egg"
const EGG_SHEET := preload("res://assets/sprites/enemies/pet_firefox_egg_spritesheet.png")
const EGG_REGION := Rect2(75, 93, 162, 142)  # 待机第 1 帧完整区域（蛋+光效+底座叶子，含整颗蛋）
const DISPLAY_H := 32.0                       # 显示高度 32（蛋底对齐节点原点）
const LIFETIME := 60.0
const BLINK_LAST := 5.0
const COLLECT_TIME := 0.18                    # 拾取时的上浮淡出时间

var _picked := false
var _blink_tween: Tween

@onready var sprite: Sprite2D = $Sprite

func _ready() -> void:
	add_to_group("pickups")
	# 纯物体：拾取交给玩家主动扫描 pickups 组（同 pickup.gd 约定）
	monitoring = false
	var tex := AtlasTexture.new()
	tex.atlas = EGG_SHEET
	tex.region = EGG_REGION
	sprite.texture = tex
	var s := DISPLAY_H / EGG_REGION.size.y
	sprite.scale = Vector2(s, s)
	# 蛋底对齐节点原点：生成器把节点放在地面顶边，蛋底=脚底，贴地不悬空
	sprite.position.y = -EGG_REGION.size.y * 0.5 * s
	_start_lifetime()

## E 键拾取入口：由玩家调用；玩家接受才消失（接口同 pickup.gd）
func try_pickup(player: Node) -> bool:
	if _picked or not is_instance_valid(player):
		return false
	if not player.has_method("receive_pickup"):
		push_warning("[FoxEgg] %s 没有 receive_pickup(item_id, amount) 接口，捡不走蛋" % player.name)
		return false
	# 蛋走 3 参数约定（同 pet_moss_egg）：把蛋的世界坐标传给孵化侧
	var res: Variant = player.call("receive_pickup", ITEM_ID, 1, global_position)
	if res is bool and not (res as bool):
		return false
	_picked = true
	item_picked.emit(ITEM_ID, 1)
	_play_collect()
	return true

## 拾取反馈：上浮淡出后销毁
func _play_collect() -> void:
	if _blink_tween != null and _blink_tween.is_valid():
		_blink_tween.kill()
	sprite.modulate.a = 1.0
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(sprite, "position:y", sprite.position.y - 10.0, COLLECT_TIME)
	t.tween_property(sprite, "modulate:a", 0.0, COLLECT_TIME)
	t.chain().tween_callback(queue_free)

## 寿命：Timer 子节点（节点被提前拾取销毁不会留悬空回调），最后 5s 闪烁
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
