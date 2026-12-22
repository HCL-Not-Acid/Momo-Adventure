extends RefCounted

const GOLD := Color("ffe391")
const GREEN := Color("90ff97")
const BLUE := Color("84e3ff")
const IMMUNE := Color("a5f2ee")


static func defense(actor: Node2D, reflected_damage: int) -> void:
	var text := "反伤 %d" % reflected_damage if reflected_damage > 0 else "免疫"
	_show(actor, [[text, GOLD if reflected_damage > 0 else IMMUNE]], 0.7)


static func potion(actor: Node2D, restored: int) -> void:
	var text := "+%d" % restored if restored > 0 else "生命已满"
	_show(actor, [[text, GREEN if restored > 0 else GOLD]], 0.7)


static func level_up(actor: Node2D, level: int, attack: int, capacity: int, hp: int, energy: int) -> void:
	var lines := [["Lv.%d  升级！" % level, GOLD], ["攻击 +%d   生命上限 +%d" % [attack, capacity], GOLD]]
	if hp > 0:
		lines.append(["生命 +%d" % hp, GREEN])
	if energy > 0:
		lines.append(["精力 +%d" % energy, BLUE])
	_show(actor, lines, 1.5)


static func _show(actor: Node2D, lines: Array, duration: float) -> void:
	var group := Node2D.new()
	group.name = "PickupFeedback"
	group.z_index = 40
	var height := 52.0 if actor.is_in_group("player_two") else 65.0
	if actor.get("giant_time_remaining") != null and actor.get("giant_time_remaining") > 0:
		height += 76.0
	group.position.y = -height - lines.size() * 17
	for previous in actor.get_children():
		if previous.has_meta("pickup_text"):
			previous.position.y -= lines.size() * 17
	group.set_meta("pickup_text", true)
	group.add_to_group("pickup_feedback")
	var text_block := Node2D.new()
	group.add_child(text_block)
	actor.add_child(group)
	for i in lines.size():
		var label := Label.new()
		label.text = lines[i][0]
		label.position = Vector2(-90, i * 17)
		label.size.x = 180
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", lines[i][1])
		label.add_theme_color_override("font_outline_color", Color("231529"))
		label.add_theme_constant_override("outline_size", 4)
		text_block.add_child(label)
	var tween := text_block.create_tween()
	tween.tween_property(text_block, "position:y", -16.0, duration).as_relative()
	tween.parallel().tween_property(group, "modulate:a", 0.0, duration * 0.4).set_delay(duration * 0.6)
	tween.tween_callback(group.queue_free)
