class_name BossHpBar
extends Control
## 屏幕顶部的 Boss 血条（纯显示层，两个 Boss 共用）：
##   血条固定在画面上方正中（自带 CanvasLayer，不随 Boss 移动/相机缩放），名字写在血条左侧；
##   第一阶段与原版贴图一致：压暗底轨 + 左对齐红色填充裁切，145×10px；
##   二阶段（血量首次 ≤50%，即 0~1000 刻度 ≤500）变化：
##     血条缩为原来的一半宽（scale.x 0.5）并在血条框内保持居中，填充颜色渐变为炽橙 #FF6B35；
##     颜色变化用微型 shader 重着色（不引入任何图片素材），一阶段 recolor=0 与原版逐像素一致；
##     二阶段触发时屏幕上方弹出「二阶段：狂暴」大字弹窗
##     （boss_phase_announcement.gd，CanvasLayer 20），血条下方不再常驻小标题；
##   二阶段不重置满血，但缩半后的血条以"剩余血量"为新满刻度（过半瞬间血条显示是满的）；
##   所有 Tween 在 _exit_tree 统一 kill。

const BAR_TEX := preload("res://assets/ui/ui_boss_bar_frame.png")
const BAR_SCALE := 0.12                          # 1207×83 → 约 145×10px（原版尺寸）
# 满血图内的像素范围（分析图得出）：红色填充 x 11..1194
const BAR_FILL_L := 11
const BAR_FILL_R := 1194
const BAR_HEIGHT := 78   # 裁到 78 行：图最底部整行是白色像素（白边来源），切掉不画
# 条内容实际显示尺寸（用于二阶段缩放后重新居中）
const BAR_W := 1207.0 * BAR_SCALE        # ≈144.8px
const BAR_H := 78.0 * BAR_SCALE          # ≈9.4px
const VALUE_MAX := 1000.0                # value 用 0~1000 整数刻度
const PHASE2_THRESHOLD := 500.0          # 二阶段阈值：血量 ≤50%
const P2_SHRINK := 0.5                   # 二阶段：缩为原来的一半
const COL_FILL_P2 := Color("FF6B35")     # 二阶段填充颜色（炽橙）
const PHASE_ANNOUNCEMENT := preload("res://scenes/ui/boss_phase_announcement.gd")

# 屏幕布局（640×360 逻辑坐标；aspect=expand 时靠锚点自适应）
const SCREEN_LAYER := 10                 # 血条层：高于 HUD（layer 1/5），低于失败/结算卡片（layer 20）
const ANNOUNCE_LAYER := 20               # 二阶段弹窗层：高于血条与结算卡片
const TOP_MARGIN := 6.0                  # 顶部行距屏幕上边
const ROW_HEIGHT := 20.0                 # 顶部行高（名字与血条在行内垂直居中）
const NAME_GAP := 6.0                    # 名字与血条之间的间距
const NAME_FONT_SIZE := 12

# 填充重着色 shader：recolor=0 时逐像素等于原图（一阶段原样）；
# recolor=1 时按红色通道亮度重着色为 tint 颜色（底轨不走这个材质，外框永远原样）
const FILL_SHADER_CODE := "
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float recolor : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	vec3 recolored = tint.rgb * tex.r;
	COLOR = vec4(mix(tex.rgb, recolored, recolor), tex.a);
}
"

var boss_name_text := "苔林遗迹守卫"

var _screen_layer: CanvasLayer = null            # 屏幕层：承载顶部血条行
var _bar_box: Control = null                     # 血条固定宽度的占位框（二阶段缩半时名字不跟着跳）
var _holder: Node2D = null                       # 血条容器（二阶段缩放/重新居中作用在它身上）
var _fill: Sprite2D = null                       # 红色填充层（region 裁切）
var _fill_mat: ShaderMaterial = null             # 填充重着色材质
var _name_label: Label = null

var _max_hp := 1
var _hp := 1
var _phase2 := false
var _tweens: Array[Tween] = []   # 所有 Tween 记录在案，_exit_tree 统一 kill

## 顶部血条显隐：Boss 在撞见玩家前一直待机，血条也先藏起来，避免开局凭空出现一条血条。
func set_bar_visible(show_bar: bool) -> void:
	if _screen_layer != null:
		_screen_layer.visible = show_bar


## 血量入口：Boss 的 health_changed 直接连到这里（初始化也调一次）
func update_hp(cur_hp: int, max_hp: int) -> void:
	_hp = maxi(cur_hp, 0)
	_max_hp = maxi(max_hp, 1)
	var v := _value1000(_hp, _max_hp)
	# 二阶段：首次 ≤500 触发（禁止重置满血，只触发一次）
	if not _phase2 and float(v) <= PHASE2_THRESHOLD:
		_phase2 = true
		_enter_phase2()
	# 填充比例：一阶段 = 血量/满血；二阶段 = 剩余血量/500 重新满刻度映射——
	# 血条过半缩为一半后，缩出来的半条以"剩余血量"为新满刻度，触发瞬间显示是满的
	var denom := PHASE2_THRESHOLD if _phase2 else VALUE_MAX
	_update_fill(float(v) / denom)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 屏幕层：血条不挂在 Boss 身上，固定在画面上方正中
	_screen_layer = CanvasLayer.new()
	_screen_layer.name = "BossBarLayer"
	_screen_layer.layer = SCREEN_LAYER
	add_child(_screen_layer)

	# 顶部行（名字 + 血条）：锚定屏幕顶边、整行水平居中
	var top := CenterContainer.new()
	top.name = "TopCenterBar"
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.anchor_left = 0.0
	top.anchor_right = 1.0
	top.anchor_top = 0.0
	top.anchor_bottom = 0.0
	top.offset_left = 0.0
	top.offset_right = 0.0
	top.offset_top = TOP_MARGIN
	top.offset_bottom = TOP_MARGIN + ROW_HEIGHT
	_screen_layer.add_child(top)

	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", int(NAME_GAP))
	top.add_child(row)

	# BossName：写在血条左侧（深色描边，浅色天空背景上也清晰）
	_name_label = Label.new()
	_name_label.name = "BossName"
	_name_label.text = boss_name_text
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", NAME_FONT_SIZE)
	_name_label.add_theme_color_override("font_color", Color("F5E6D3"))
	_name_label.add_theme_color_override("font_outline_color", Color("2A1810"))
	_name_label.add_theme_constant_override("outline_size", 4)
	_name_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
	_name_label.add_theme_constant_override("shadow_offset_x", 1)
	_name_label.add_theme_constant_override("shadow_offset_y", 1)
	row.add_child(_name_label)

	# 血条固定占位框：保持原版 145×10 尺寸，二阶段缩半时整行不抖动
	_bar_box = Control.new()
	_bar_box.name = "BarBox"
	_bar_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_box.custom_minimum_size = Vector2(BAR_W, BAR_H)
	_bar_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_bar_box)

	# 血条容器：一阶段与原版完全一致（原贴图、原尺寸）
	_holder = Node2D.new()
	_holder.name = "HPBarSprite"
	_holder.position = Vector2.ZERO
	_holder.scale = Vector2(BAR_SCALE, BAR_SCALE)
	_bar_box.add_child(_holder)
	# 底轨：满血整图压暗（空槽），外框永远原样
	var track := Sprite2D.new()
	track.name = "Track"
	track.texture = BAR_TEX
	track.centered = false
	track.region_enabled = true            # 裁掉底部白边行
	track.region_rect = Rect2(0, 0, BAR_TEX.get_width(), BAR_HEIGHT)
	track.modulate = Color(0.25, 0.18, 0.18, 0.95)   # 压暗 = 空槽底色
	_holder.add_child(track)
	# 填充：同图按比例从左侧裁切（centered=false 左端锚点不动 → 从右往左缩）
	var sh := Shader.new()
	sh.code = FILL_SHADER_CODE
	_fill_mat = ShaderMaterial.new()
	_fill_mat.shader = sh                  # recolor 默认 0 → 一阶段与原版逐像素一致
	_fill = Sprite2D.new()
	_fill.name = "Fill"
	_fill.texture = BAR_TEX
	_fill.centered = false
	_fill.region_enabled = true
	_fill.material = _fill_mat
	_holder.add_child(_fill)
	_update_fill(1.0)

## 血量比例 → 填充裁切宽度（原版公式：左边框固定 + 填充段 × 比例，从右往左缩、不变形）
func _update_fill(frac: float) -> void:
	if _fill == null:
		return
	frac = clampf(frac, 0.0, 1.0)
	var span := float(BAR_FILL_R + 1 - BAR_FILL_L)
	var w := roundf(float(BAR_FILL_L) + span * frac)
	_fill.region_rect = Rect2(0, 0, w, BAR_HEIGHT)

## 血量 → 0~1000 整数刻度
func _value1000(cur: int, max_v: int) -> int:
	return roundi(float(maxi(cur, 0)) / float(maxi(max_v, 1)) * VALUE_MAX)

## --- 二阶段变化（首次血量 ≤500 触发一次）---
## 血条缩为原来的一半宽并在血条框内保持居中；填充颜色渐变炽橙（底轨外框不变）；屏幕上方弹出大字弹窗
func _enter_phase2() -> void:
	# 缩放 + 重新居中：宽度减半后把容器 x 平移回来，让血条仍对准名字与血条的整行中心
	var tw := _new_tween().set_parallel(true)
	tw.tween_property(_holder, "scale:x", BAR_SCALE * P2_SHRINK, 0.4)
	tw.tween_property(_holder, "position:x", (BAR_W - BAR_W * P2_SHRINK) * 0.5, 0.4)
	# 填充颜色渐变到炽橙（shader recolor 0→1 同步过渡，避免跳色）
	# 用 tween_method + set_shader_parameter，避免 tween_property 在 shader 尚未编译
	# （如无头环境）时找不到 shader_parameter/* 属性而报错；效果完全一致。
	tw.tween_method(_set_fill_tint, Color.WHITE, COL_FILL_P2, 0.4)
	tw.tween_method(_set_fill_recolor, 0.0, 1.0, 0.4)
	_show_phase_announcement()

## 二阶段触发时在屏幕上方弹出「二阶段：狂暴」大字弹窗（短时显示后自动释放）
func _show_phase_announcement() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PhaseAnnouncementLayer"
	layer.layer = ANNOUNCE_LAYER
	add_child(layer)
	var announcement := PHASE_ANNOUNCEMENT.new()
	layer.add_child(announcement)
	announcement.tree_exited.connect(layer.queue_free)

func _set_fill_tint(c: Color) -> void:
	if _fill_mat != null:
		_fill_mat.set_shader_parameter("tint", c)

func _set_fill_recolor(v: float) -> void:
	if _fill_mat != null:
		_fill_mat.set_shader_parameter("recolor", v)

func _new_tween() -> Tween:
	var tw := create_tween()
	_tweens.append(tw)
	return tw

## _exit_tree 统一 kill 所有 Tween
func _exit_tree() -> void:
	for tw in _tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_tweens.clear()
