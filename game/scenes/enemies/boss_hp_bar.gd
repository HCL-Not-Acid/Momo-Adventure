class_name BossHpBar
extends Control
## Boss 头顶血条（外框/填充恢复原版贴图样子，纯显示层）：
##   第一阶段与原版完全一致：原贴图（压暗底轨 + 左对齐红色填充裁切），145×10px 悬在头顶；
##   血条上方默认保留 BossName 文字，第一关可用 show_name=false 关掉；
##   二阶段（血量首次 ≤50%，即 0~1000 刻度 ≤500）变化：
##     血条缩为原来的一半宽（scale.x 0.5）并保持头顶居中，填充颜色渐变为炽橙 #FF6B35；
##     颜色变化用微型 shader 重着色（不引入任何图片素材），一阶段 recolor=0 与原版逐像素一致；
##   二阶段不重置满血，但缩半后的血条以"剩余血量"为新满刻度（过半瞬间血条显示是满的）；
##   所有 Tween 在 _exit_tree 统一 kill。
##   界面震荡由 Boss 脚本在进入二阶段时触发。

const BAR_TEX := preload("res://assets/ui/ui_boss_bar_frame.png")
const BAR_SCALE := 0.12                          # 1207×83 → 约 145×10px（原版尺寸）
# 满血图内的像素范围（分析图得出）：红色填充 x 11..1194
const BAR_FILL_L := 11
const BAR_FILL_R := 1194
const BAR_HEIGHT := 78   # 裁到 78 行：图最底部整行是白色像素（白边来源），切掉不画
# 条内容实际显示尺寸（用于二阶段缩放后重新居中）
const BAR_W := 1207.0 * BAR_SCALE        # ≈144.8px
const BAR_H := 78.0 * BAR_SCALE          # ≈9.4px
const NAME_H := 14.0                     # BossName 行高
const VALUE_MAX := 1000.0                # value 用 0~1000 整数刻度
const PHASE2_THRESHOLD := 500.0          # 二阶段阈值：血量 ≤50%
const P2_SHRINK := 0.5                   # 二阶段：缩为原来的一半
const COL_FILL_P2 := Color("FF6B35")     # 二阶段填充颜色（炽橙）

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
# 第一关 Boss 不显示名字；第二关沿用默认 true。只控制文字，不改变血条位置与布局。
@export var show_name: bool = true

var _holder: Node2D = null                       # 血条容器（二阶段缩放/重新居中作用在它身上）
var _fill: Sprite2D = null                       # 红色填充层（region 裁切）
var _fill_mat: ShaderMaterial = null             # 填充重着色材质
var _name_label: Label = null
var _phase2_banner: Label = null    # 二阶段提示词（血条上方弹出，带描边/阴影的暖金色字）

var _max_hp := 1
var _hp := 1
var _phase2 := false
var _tweens: Array[Tween] = []   # 所有 Tween 记录在案，_exit_tree 统一 kill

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
	size = Vector2(BAR_W, NAME_H + BAR_H + 6.0)
	# BossName（血条上方文字；第一关通过 show_name=false 关掉，布局仍保留行高，血条不跳位）
	if show_name:
		_name_label = Label.new()
		_name_label.text = boss_name_text
		_name_label.position = Vector2(0, -2)
		_name_label.size = Vector2(BAR_W, NAME_H)
		_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name_label.add_theme_font_size_override("font_size", 10)
		_name_label.add_theme_color_override("font_color", Color("F5E6D3"))
		add_child(_name_label)
	# 血条容器：一阶段与原版完全一致（原贴图、原尺寸、头顶居中）
	_holder = Node2D.new()
	_holder.name = "HPBarSprite"
	_holder.position = Vector2(0, NAME_H)
	_holder.scale = Vector2(BAR_SCALE, BAR_SCALE)
	add_child(_holder)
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
	_build_phase2_banner()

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
## 血条缩为原来的一半宽并保持头顶居中；填充颜色渐变炽橙（底轨外框不变）
func _enter_phase2() -> void:
	# 缩放 + 重新居中：宽度减半后把容器 x 平移回来，让血条仍然对准头顶中心
	var tw := _new_tween().set_parallel(true)
	tw.tween_property(_holder, "scale:x", BAR_SCALE * P2_SHRINK, 0.4)
	tw.tween_property(_holder, "position:x", (BAR_W - BAR_W * P2_SHRINK) * 0.5, 0.4)
	# 填充颜色渐变到炽橙（shader recolor 0→1 同步过渡，避免跳色）
	# 用 tween_method + set_shader_parameter，避免 tween_property 在 shader 尚未编译
	# （如无头环境）时找不到 shader_parameter/* 属性而报错；效果完全一致。
	tw.tween_method(_set_fill_tint, Color.WHITE, COL_FILL_P2, 0.4)
	tw.tween_method(_set_fill_recolor, 0.0, 1.0, 0.4)
	_show_phase2_banner()

## 二阶段提示词：血条正上方弹出「第二阶段 · 狂暴」，
## 用大字号 + 暖金渐变色 + 深色描边 + 投影做出清晰好看的像素风标题感（无外部字体依赖）。
func _build_phase2_banner() -> void:
	var banner_w := 240.0
	_phase2_banner = Label.new()
	_phase2_banner.name = "Phase2Banner"
	_phase2_banner.text = "第二阶段 · 狂暴"
	_phase2_banner.position = Vector2((BAR_W - banner_w) * 0.5, -22.0)
	_phase2_banner.size = Vector2(banner_w, 24.0)
	_phase2_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_phase2_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_phase2_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 描边 + 投影：在任何背景上都清晰，暖金/炽橙呼应二阶段血条配色
	_phase2_banner.add_theme_font_size_override("font_size", 16)
	_phase2_banner.add_theme_color_override("font_color", Color("FFD27F"))
	_phase2_banner.add_theme_color_override("font_outline_color", Color("2A1106"))
	_phase2_banner.add_theme_constant_override("outline_size", 4)
	_phase2_banner.add_theme_constant_override("shadow_offset_x", 1)
	_phase2_banner.add_theme_constant_override("shadow_offset_y", 2)
	_phase2_banner.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
	_phase2_banner.add_theme_constant_override("shadow_outline_size", 2)
	_phase2_banner.pivot_offset = Vector2(banner_w * 0.5, 12.0)
	_phase2_banner.modulate.a = 0.0
	_phase2_banner.scale = Vector2(0.7, 0.7)
	add_child(_phase2_banner)

## 二阶段触发时弹出提示词：淡入 + 轻微放大回弹后常驻显示
func _show_phase2_banner() -> void:
	if _phase2_banner == null:
		return
	var tw := _new_tween()
	tw.tween_property(_phase2_banner, "modulate:a", 1.0, 0.25)
	tw.parallel().tween_property(_phase2_banner, "scale", Vector2(1.12, 1.12), 0.22) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_phase2_banner, "scale", Vector2(1.0, 1.0), 0.18)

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
