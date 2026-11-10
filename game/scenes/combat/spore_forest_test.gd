extends Node2D
## 森林地形 + 正式 player + 孢子菇 的集成测试场景

const LEVEL_SCENE := preload("res://scenes/forest_level/level_forest.tscn")
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const SPORE_SCENE := preload("res://scenes/enemies/spore_enemy.tscn")
const SLIME_SCENE := preload("res://scenes/enemies/slime_enemy.tscn")
const BOAR_SCENE := preload("res://scenes/enemies/boar_enemy.tscn")
const DROP_SPAWNER_SCRIPT := preload("res://scenes/combat/drop_spawner.gd")

var player: CharacterBody2D
var spore: Node2D
var platform_spore: Node2D
var slime: Node2D
var boar: Node2D
var spawner: Node2D
var _platforms: Array = []   # 地形里所有可站立面：{"left","right","top"}，脚底放置时自动对齐
var _hp_label: Label
var _spore_hp_label: Label
var _platform_label: Label
var _slime_label: Label
var _boar_label: Label
var _drop_label: Label

func _ready() -> void:
	# 地形
	var level := LEVEL_SCENE.instantiate()
	add_child(level)
	# 别人写的地形 StaticBody2D 默认 layer=1，但 main 约定地形在 layer=2，运行时修正
	for body in level.find_children("*", "StaticBody2D", true, false):
		body.collision_layer = 2
	# 扫描地形所有可站立面，之后放角色只给"站在哪个 x、想要多高的台"，由脚本自动对齐脚底
	# 注：地形里 Floors 的碰撞体 position 是"相对 ColorRect 左上角"的写法，本来就是对的
	#     （Godot 里 Control 的 position 就等于 offset_left/offset_top），不要再去做平移。
	_collect_platforms(level)

	# 掉落生成器
	spawner = Node2D.new()
	spawner.set_script(DROP_SPAWNER_SCRIPT)
	add_child(spawner)

	# 正式玩家：开局在地图最左边的地面 F01 上（脚底 = 玩家节点 y+20）
	player = PLAYER_SCENE.instantiate()
	add_child(player)
	_place_on(player, 200.0, 272.0, 20.0)
	player.add_to_group("players")
	player.health_changed.connect(_on_player_health)

	# 低台菇：站在开局这段地面 F01 上（脚底 = 节点 y + 24，48x48 碰撞体居中）
	spore = SPORE_SCENE.instantiate()
	add_child(spore)
	_place_on(spore, 400.0, 272.0, 24.0)
	spore.drop_requested.connect(spawner.spawn)

	# 高台菇：站在跳台 J01 上（x1072~1136，顶面比地面高 80，二段跳可上）
	# 演示巡逻 + 边界折返；玩家跳上来才转追击
	platform_spore = SPORE_SCENE.instantiate()
	add_child(platform_spore)
	_place_on(platform_spore, 1100.0, 192.0, 24.0)
	platform_spore.drop_requested.connect(spawner.spawn)

	# 苔牙史莱姆：起点地面上（脚底 = 节点 y + 16，碰撞体 32x32 居中）
	# 会贴过来（接触 10）+ 蓄力 0.45s 后弹跳砸人（20），可以直接测攻击/受击/死亡/掉落
	slime = SLIME_SCENE.instantiate()
	add_child(slime)
	_place_on(slime, 560.0, 272.0, 16.0)
	slime.drop_requested.connect(spawner.spawn)

	# 棘背野猪：放在 F02 段地面（x 640~960）上，和史莱姆分开，方便单独看冲锋
	# 行为：低头警告 0.6s → 直线猛冲 → 停顿 0.6s → 冷却 3s；冲锋撞中 20，贴身 10
	# 脚底 = 节点 y + 24（48x48 碰撞体居中）
	boar = BOAR_SCENE.instantiate()
	add_child(boar)
	_place_on(boar, 800.0, 272.0, 24.0)
	boar.drop_requested.connect(spawner.spawn)

	# 摄像机
	var cam := Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.zoom = Vector2(1.0, 1.0)
	cam.limit_left = -200
	cam.limit_top = -200
	cam.limit_right = 4000
	cam.limit_bottom = 720
	player.add_child(cam)
	cam.position = Vector2.ZERO
	cam.make_current()

	# HUD
	_build_hud()

var _l_key_down := false
var _m_key_down := false

func _process(_delta: float) -> void:
	# 调试：按 L 对史莱姆造成 10 伤害（等同玩家一刀，三刀死），用来单独验证受击/死亡/掉落
	var l_down := Input.is_key_pressed(KEY_L)
	if l_down and not _l_key_down and is_instance_valid(slime):
		slime.take_damage(10)
	_l_key_down = l_down
	# 调试：按 M 对野猪造成 20 伤害（3 刀死）
	var m_down := Input.is_key_pressed(KEY_M)
	if m_down and not _m_key_down and is_instance_valid(boar):
		boar.take_damage(20)
	_m_key_down = m_down
	if _spore_hp_label and is_instance_valid(spore):
		_spore_hp_label.text = "地面菇 HP: %d / %d  行为: %s" % [spore.hp, spore.max_hp, spore.get_behavior_name()]
	if _platform_label and is_instance_valid(platform_spore):
		_platform_label.text = "高台菇 HP: %d / %d  行为: %s" % [platform_spore.hp, platform_spore.max_hp, platform_spore.get_behavior_name()]
	if _slime_label and is_instance_valid(slime):
		_slime_label.text = "史莱姆 HP: %d / %d  状态: %s" % [slime.hp, slime.max_hp, slime.get_behavior_name()]
	if _boar_label and is_instance_valid(boar):
		_boar_label.text = "野猪 HP: %d / %d  状态: %s" % [boar.hp, boar.max_hp, boar.get_behavior_name()]
	if _drop_label and spawner:
		var drops = ""
		if spawner.get("coins") != null:
			drops += "金币 %d  " % spawner.coins
		if spawner.get("xp") != null:
			drops += "经验 %d  " % spawner.xp
		if spawner.get("potions") != null:
			drops += "血瓶 %d" % spawner.potions
		_drop_label.text = drops

## 收集地形里所有可站立面（绿条顶面），并把清单打到控制台，方便核对坐标
func _collect_platforms(level: Node) -> void:
	var tc := level.find_child("Test_Collision", true, false)
	if tc == null:
		return
	var floors := tc.find_child("Floors", true, false)
	if floors == null:
		return
	for c in floors.find_children("*", "ColorRect", true, false):
		var r := c as ColorRect
		if r == null:
			continue
		_platforms.append({
			"name": r.name,
			"left": r.offset_left,
			"right": r.offset_right,
			"top": r.offset_top,
		})
	_platforms.sort_custom(func(a, b): return a["left"] < b["left"])
	print("=== 地形可站立面（脚底对齐用）===")
	for p in _platforms:
		print("%s  x: %.0f ~ %.0f   顶面 y: %.0f" % [p["name"], p["left"], p["right"], p["top"]])

## 把角色放到 x 处、高度最接近 want_top 的那个平台上，脚底自动贴合顶面。
## foot_offset：脚底相对节点原点的偏移（玩家碰撞体居中，脚底 = 节点 y+20；蘑菇是 0）
func _place_on(body: Node2D, x: float, want_top: float, foot_offset := 0.0) -> void:
	var best: Dictionary = {}
	for p in _platforms:
		if x < (p["left"] as float) or x > (p["right"] as float):
			continue
		if best.is_empty() or absf(p["top"] - want_top) < absf(best["top"] - want_top):
			best = p
	if best.is_empty():
		print("[警告] x=%.0f 处没有可站立面，按原坐标 %.0f 放置" % [x, want_top])
		body.position = Vector2(x, want_top - foot_offset)
		return
	body.position = Vector2(x, (best["top"] as float) - foot_offset)
	print("%s 放在 %s 上：脚底 y=%.0f（节点 y=%.0f）" % [body.name, best["name"], best["top"], body.position.y])

func _on_player_health(current: int, maximum: int) -> void:
	if _hp_label:
		_hp_label.text = "玩家 HP: %d / %d" % [current, maximum]

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	var margin := MarginContainer.new()
	margin.offset_left = 12
	margin.offset_top = 12
	margin.offset_right = 900
	margin.offset_bottom = 190
	layer.add_child(margin)
	var vbox := VBoxContainer.new()
	margin.add_child(vbox)
	_hp_label = Label.new()
	_hp_label.text = "玩家 HP: 120 / 120"
	vbox.add_child(_hp_label)
	_spore_hp_label = Label.new()
	_spore_hp_label.text = "地面菇 HP: 50 / 50"
	vbox.add_child(_spore_hp_label)
	_platform_label = Label.new()
	_platform_label.text = "高台菇 HP: 50 / 50"
	vbox.add_child(_platform_label)
	_slime_label = Label.new()
	_slime_label.text = "史莱姆 HP: 25 / 25"
	vbox.add_child(_slime_label)
	_boar_label = Label.new()
	_boar_label.text = "野猪 HP: 60 / 60"
	vbox.add_child(_boar_label)
	_drop_label = Label.new()
	vbox.add_child(_drop_label)
	var help := Label.new()
	help.text = "A/D移动 空格跳(可二段) J攻击 K冲刺 E拾取  L=伤害史莱姆10(等同玩家一刀)  M=伤害野猪20(调试)\n史莱姆：25血，玩家三刀死；贴身10，蓄力0.45s弹跳20\n野猪：低头警告0.3s后直线冲锋20、贴身10，冲完停顿0.6s冷却3s；砍死掉落，走到掉落物旁按E捡"
	vbox.add_child(help)

