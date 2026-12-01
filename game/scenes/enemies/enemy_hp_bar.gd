class_name EnemyHpBar
extends Node2D
## 小怪头顶血条：与 Boss 血条（boss_moss_guardian.gd）同款贴图 ui_boss_bar_frame.png，
## 两层同图叠加（压暗底轨 + 左对齐红色填充按比例裁切），血条宽度按敌人本体尺寸适配。
## 挂在敌人根节点下：敌人转向只改 sprite.flip_h、根节点不翻转不缩放，血条不会镜像；
## 纯显示层无碰撞，不挡碰撞箱。
## 血量每帧直接读父节点（敌人脚本）的 hp / max_hp，敌人脚本不用改任何结算逻辑。

const BAR_TEX := preload("res://assets/ui/ui_boss_bar_frame.png")
const BAR_FILL_L := 11       # 满血图内红色填充的像素范围（与 Boss 血条同一套常量）
const BAR_FILL_R := 1194
const BAR_TOP := 1           # 图最顶部整行是白色像素（上边缘白边来源），切掉不画
const BAR_HEIGHT := 77       # 裁到 77 行：顶部白边行 + 底部白边行都不画

var bar_width := 48.0        # 血条显示宽度（px），敌人按本体尺寸传入
var head_top_y := -16.0      # 敌人头顶在节点坐标系的 y（= -FOOT_OFFSET）
var head_gap := 5.0          # 血条底边与头顶的间距

var _fill: Sprite2D = null
var _last_ratio := -1.0

## width：血条显示宽度；foot_offset：敌人脚底相对节点原点的偏移（头顶 = -foot_offset）
func setup(width: float, foot_offset: float, gap := 5.0) -> void:
	bar_width = width
	head_top_y = -absf(foot_offset)
	head_gap = gap

func _ready() -> void:
	z_index = 20                        # 盖在敌人本体与攻击判定之上
	var s := bar_width / float(BAR_TEX.get_width())
	var bar_h := BAR_HEIGHT * s
	# 对齐到整数像素：避免血条在飞行敌人（空中 y 为小数）身上抖动闪烁
	position = Vector2(roundf(-bar_width * 0.5), roundf(head_top_y - head_gap - bar_h))
	scale = Vector2(s, s)
	# 底轨：满血整图压暗（空槽），两端圆角边框任何血量下都完整
	var track := Sprite2D.new()
	track.name = "Track"
	track.texture = BAR_TEX
	track.centered = false
	track.region_enabled = true
	track.region_rect = Rect2(0, BAR_TOP, BAR_TEX.get_width(), BAR_HEIGHT)
	track.modulate = Color(0.25, 0.18, 0.18, 0.95)
	add_child(track)
	# 填充：同图按比例从左侧裁切（centered=false 左端锚点不动 → 掉血从右往左缩）
	_fill = Sprite2D.new()
	_fill.name = "Fill"
	_fill.texture = BAR_TEX
	_fill.centered = false
	_fill.region_enabled = true
	add_child(_fill)
	_update_ratio(1.0)

func _process(_delta: float) -> void:
	# 血条是敌人的子节点，位置由局部坐标固定，始终跟随敌人在正上方。
	# 不要再改 global_position：敌人的浮动会让父节点移动，强行吸附世界坐标会造成血条漂移。
	# 血条不自己存血量，每帧读父节点（敌人脚本）的 hp / max_hp
	var e := get_parent()
	if e == null or not ("hp" in e) or not ("max_hp" in e):
		return
	var ratio := clampf(float(e.hp) / float(maxi(int(e.max_hp), 1)), 0.0, 1.0)
	if is_equal_approx(ratio, _last_ratio):
		return
	_update_ratio(ratio)

func _update_ratio(ratio: float) -> void:
	_last_ratio = ratio
	if _fill == null:
		return
	visible = ratio > 0.0              # 满血也显示；死亡清零时整条隐藏
	var span := float(BAR_FILL_R + 1 - BAR_FILL_L)
	var w := roundf(float(BAR_FILL_L) + span * ratio)
	_fill.region_rect = Rect2(0, BAR_TOP, w, BAR_HEIGHT)
