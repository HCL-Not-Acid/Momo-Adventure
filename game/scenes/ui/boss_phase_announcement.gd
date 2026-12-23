extends Control
## 短暂显示在屏幕上方的阶段标题。仅负责表现，不拦截输入。

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	offset_left = -220.0
	offset_right = 220.0
	offset_top = -100.0
	offset_bottom = -36.0
	pivot_offset = Vector2(220, 32)
	var phase_font := SystemFont.new()
	phase_font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "SimHei"])
	phase_font.font_weight = 800
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.position = Vector2(40, 4)
	row.size = Vector2(360, 54)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 2)
	add_child(row)
	for part: String in ["二阶段：", "狂暴"]:
		var title := Label.new()
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title.text = part
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.add_theme_font_override("font", phase_font)
		title.add_theme_font_size_override("font_size", 34 if part == "狂暴" else 24)
		title.add_theme_color_override("font_color", Color("ff9b42") if part == "狂暴" else Color("ffe2a8"))
		title.add_theme_color_override("font_outline_color", Color("42180f"))
		title.add_theme_constant_override("outline_size", 5)
		title.add_theme_color_override("font_shadow_color", Color("190c08"))
		title.add_theme_constant_override("shadow_offset_y", 3)
		title.add_theme_constant_override("shadow_outline_size", 2)
		row.add_child(title)
	modulate.a = 0.0
	scale = Vector2(0.88, 0.88)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(self, "modulate:a", 1.0, 0.18)
	tween.tween_property(self, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.chain().tween_interval(1.5)
	tween.chain().tween_property(self, "modulate:a", 0.0, 0.4)
	tween.chain().tween_callback(queue_free)

func _draw() -> void:
	var panel := PackedVector2Array([
		Vector2(44, 5), Vector2(396, 5), Vector2(420, 32),
		Vector2(396, 59), Vector2(44, 59), Vector2(20, 32)])
	draw_colored_polygon(panel, Color(0.13, 0.055, 0.025, 0.90))
	draw_line(Vector2(62, 7), Vector2(378, 7), Color("d78842"), 1)
	draw_line(Vector2(62, 57), Vector2(378, 57), Color("d78842"), 1)
	for x: float in [29.0, 411.0]:
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, 25), Vector2(x + 6, 32), Vector2(x, 39), Vector2(x - 6, 32)]), Color("ffb34f"))
