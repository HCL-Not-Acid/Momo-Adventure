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
}
# 各物品显示缩放（源图尺寸不一，统一显示到 ~16~20px）
const SCALE_BY_ITEM := {
	"coin": 0.12,
}
# --- 宠物蛋外观（唯一定义处）---
# 掉落编号与物品编号统一为 pet_<物种>_egg 后，蛋的外观在这里只写一份，
# drop_spawner 只负责寿命与落点，不再覆盖贴图/缩放。
# 贴图取蛋图集第 1 帧（已裁掉帧下方的地面参考线）。
# 缩放 0.22：与孵化动画（pet_egg_hatch，incubation 帧内蛋 202x156 @0.2 ≈ 40x31px）的蛋高对齐，
# 实测掉落蛋显示 25x31px，与孵化开场的蛋几乎同大，拾取→孵化切换时不跳尺寸
const EGG_ATLAS := preload("res://assets/sprites/enemies/pet_moss_egg__spritesheet.png")
const EGG_REGION := Rect2(71.0, 98.0, 115.0, 139.0)
const EGG_SCALE := 0.22
# --- 连续帧物品（血瓶 / 经验瓶 / 五彩瓶）---
# potion-crimson / potion-azure / potion-rainbow 同为 512×256 图集：
# 8 列 × 4 行、每帧 64×64、alpha 只有 0/255；循环播第 1 行 8 帧的星光闪动。
# 血瓶、经验瓶 scale 0.52：帧内瓶身高 50px → 显示 26px，与旧贴图(235px @0.11 ≈ 25.9px)一样大；
# grounded=true 表示落地后静止贴地：不做上下浮动，贴地补偿由生成方 ITEM_LIFT（半高-8）负责。
# 五彩瓶保持原样（居中 + 上下浮动）。
const FRAME_ANIMS: Dictionary = {
	"health_potion": {
		"atlas": preload("res://assets/sprites/enemies/potion-crimson.png"),
		"frame": 64.0, "count": 8, "fps": 8.0, "scale": 0.52, "grounded": true,
	},
	"xp_shard": {
		"atlas": preload("res://assets/sprites/enemies/potion-azure.png"),
		"frame": 64.0, "count": 8, "fps": 8.0, "scale": 0.52, "grounded": true,
	},
	"rainbow_potion": {
		"atlas": preload("res://assets/sprites/enemies/potion-rainbow.png"),
		"frame": 64.0, "count": 8, "fps": 8.0, "scale": 0.4, "grounded": false,
	},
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
var _anim_tex: AtlasTexture      # 连续帧物品专用：null 表示该拾取物用静态贴图
var _anim_cfg: Dictionary
var _anim_frame_size := 64.0
var _anim_time := 0.0
var _anim_frame := 0

func _ready() -> void:
	add_to_group("pickups")
	# 只有连续帧物品需要逐帧切图；其他物品关掉 _process，避免每个掉落物空跑
	set_process(_anim_tex != null)
	# 纯物体：拾取交给玩家主动扫描 pickups 组，自己不需要检测别人；
	# 仍保留 monitorable，玩家若想改用 Area2D 检测也接得上
	monitoring = false
	# 宠物蛋需要稳定贴地，不做上下浮动
	if item_id != "pet_moss_egg":
		_start_float()
	_start_lifetime()

func setup(item: String, amt: int = 1) -> void:
	item_id = item
	amount = amt
	# 注意：setup 可能在节点挂树前被调用，@onready 的 sprite 尚为 null，故用 $Sprite 直接取
	var s := $Sprite as Sprite2D
	if FRAME_ANIMS.has(item):
		# 取图集第 1 行第 0 帧，之后由 _process 按 fps 循环切帧（星光闪动）
		var cfg: Dictionary = FRAME_ANIMS[item]
		_anim_cfg = cfg
		_anim_frame_size = float(cfg["frame"])
		var animated := AtlasTexture.new()
		animated.atlas = cfg["atlas"] as Texture2D
		animated.region = Rect2(0.0, 0.0, _anim_frame_size, _anim_frame_size)
		s.texture = animated
		var sc := float(cfg["scale"])
		s.scale = Vector2(sc, sc)
		_anim_tex = animated
		set_process(true)
		if cfg.get("grounded", false):
			# 静止贴地：杀掉上下浮动（浮动 tween 会覆盖 sprite.position.y），
			# 保持居中；贴地上抬由生成方的 ITEM_LIFT（显示半高-8）负责
			if _float_tween != null and _float_tween.is_valid():
				_float_tween.kill()
			s.position.y = 0.0
	elif TEX_BY_ITEM.has(item):
		s.texture = TEX_BY_ITEM[item]
	elif item == "pet_moss_egg":
		var egg_atlas := AtlasTexture.new()
		egg_atlas.atlas = EGG_ATLAS
		egg_atlas.region = EGG_REGION
		s.texture = egg_atlas
		s.scale = Vector2(EGG_SCALE, EGG_SCALE)
	if SCALE_BY_ITEM.has(item):
		s.scale = Vector2(SCALE_BY_ITEM[item], SCALE_BY_ITEM[item])
	# 宠物蛋不浮动（_ready 时 item_id 尚未赋值会先启动浮动，这里补杀掉），
	# 且蛋底对齐节点原点：PetManager 的孵化动画在蛋拾取物的"节点位置"生成、
	# 蛋底对齐它自己的节点原点，这里对齐后孵化动画从同一贴地位置接着播，不会悬空
	if item == "pet_moss_egg":
		s.position.y = -EGG_REGION.size.y * 0.5 * EGG_SCALE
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
	if item_id == "pet_moss_egg":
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
	set_process(false)   # 连续帧物品的帧动画随拾取停止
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

## 连续帧物品（血瓶 / 五彩瓶）：按配置 fps 循环切换第 1 行各帧，星光闪动。
## 每个拾取物持有自己的 AtlasTexture，改 region 不会互相影响；静态贴图实例已关 _process。
func _process(delta: float) -> void:
	if _anim_tex == null or _picked:
		return
	_anim_time += delta
	if _anim_time < 1.0 / float(_anim_cfg["fps"]):
		return
	_anim_time = 0.0
	_anim_frame = (_anim_frame + 1) % int(_anim_cfg["count"])
	_anim_tex.region = Rect2(_anim_frame * _anim_frame_size, 0.0,
		_anim_frame_size, _anim_frame_size)


func _start_float() -> void:
	# 掉落物在整数像素间做两段式浮动，不做亚像素插值。
	# 这样缩放后的贴图边缘不会每帧落在不同像素上，避免看起来像白边闪烁。
	_float_tween = create_tween().set_loops()
	_float_tween.tween_callback(func(): sprite.position.y = -2.0)
	_float_tween.tween_interval(0.6)
	_float_tween.tween_callback(func(): sprite.position.y = 0.0)
	_float_tween.tween_interval(0.6)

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
