extends Node

## 全局暂停菜单（Esc）：继续 / 重新开始 / 返回主菜单。
## 只在真实关卡里生效（当前场景有 players 分组的角色），菜单、选关、结算页不会被它误暂停。

const BUTTON_NORMAL := preload("res://momo_ui/buttons/blank_normal.png")
const BUTTON_FOCUS := preload("res://momo_ui/buttons/blank_focus.png")
const BUTTON_PRESSED := preload("res://momo_ui/buttons/blank_pressed.png")
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const FONT_COLOR := Color(0.24, 0.13, 0.05, 1)

var _layer: CanvasLayer
var _overlay: Control
var _anim_tween: Tween
var _visible := false
var _column: VBoxContainer
var _controls: TextureRect
var _key_button: Button
var _guide_button: Button
var _guide: TextureRect
var _guide_keys: Label
const KEY_SETTINGS := preload("res://scenes/ui/p2_key_settings.tscn")
const PANEL_TEXTURE := preload("res://momo_meadow/full/ui/panel.png")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	get_tree().scene_changed.connect(_on_scene_changed)


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "PauseLayer"
	_layer.layer = 90
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)

	_overlay = Control.new()
	_overlay.name = "PauseMenu"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	_layer.add_child(_overlay)

	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.05, 0.07, 0.04, 0.62)
	_overlay.add_child(dim)

	var box := CenterContainer.new()
	box.name = "Center"
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(box)

	var column := VBoxContainer.new()
	_column = column
	column.name = "Column"
	column.add_theme_constant_override("separation", 10)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(column)

	var title := Label.new()
	title.name = "Title"
	title.text = "已暂停"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.78, 1))
	title.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 1))
	title.add_theme_constant_override("outline_size", 4)
	column.add_child(title)

	var hint := Label.new()
	hint.name = "Hint"
	hint.text = "再按一次 Esc 继续游戏"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.88, 0.85, 0.72, 1))
	hint.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 1))
	hint.add_theme_constant_override("outline_size", 3)
	column.add_child(hint)

	column.add_child(_make_gap(6))
	column.add_child(_make_button("继续", _resume))
	column.add_child(_make_button("重新开始", _restart_level))
	_key_button = _make_button("玩家二键位", _show_controls)
	column.add_child(_key_button)
	_guide_button = _make_button("操作说明", _show_guide)
	column.add_child(_guide_button)
	column.add_child(_make_button("返回选关", _back_to_select))
	column.add_child(_make_button("返回主菜单", _back_to_menu))


	_controls = TextureRect.new()
	_controls.name = "KeyPanel"
	_controls.texture = PANEL_TEXTURE
	_controls.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_controls.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_controls.custom_minimum_size = Vector2(380, 239)
	box.add_child(_controls)
	var keys := KEY_SETTINGS.instantiate() as Control
	_controls.add_child(keys)
	keys.position = Vector2(50, 62)
	var back := _make_button("返回暂停菜单", _hide_controls)
	back.name = "Back"
	_controls.add_child(back)
	back.size = Vector2(122, 32)
	back.position = Vector2(129, 145)
	_controls.hide()
	_build_guide(box)


func _build_guide(box: CenterContainer) -> void:
	_guide = TextureRect.new()
	_guide.name = "GuidePanel"
	_guide.texture = PANEL_TEXTURE
	_guide.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_guide.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_guide.custom_minimum_size = Vector2(440, 296)
	box.add_child(_guide)
	var content := VBoxContainer.new()
	content.position = Vector2(38, 24)
	content.size.x = 364
	content.add_theme_constant_override("separation", 6)
	_guide.add_child(content)

	var title := _guide_label("操作说明", 18)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)
	content.add_child(_guide_label("玩家一\nA / D 移动　空格 跳跃　W / S 攀爬\nJ 普攻　K 冲刺　E 拾取　1 旋风斩", 13))
	_guide_keys = _guide_label("", 13)
	content.add_child(_guide_keys)
	content.add_child(_guide_label("苔藓按住合作键伸藤，主角按 W / S 攀爬。\n火狐按合作键冲刺，主角踩火尾获得三次焰斩。", 13))
	var back := _make_button("返回暂停菜单", _hide_guide)
	back.name = "Back"
	back.size = Vector2(122, 32)
	back.position = Vector2(159, 236)
	_guide.add_child(back)
	_guide.hide()


func _guide_label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("382215"))
	return label


func _show_guide() -> void:
	_guide_keys.text = "玩家二\n← / → 移动　↑ 跳跃\n%s 拾取　%s 普攻　%s 合作" % [
		Player2Keys.key_text(&"p2_pickup"), Player2Keys.key_text(&"p2_attack"), Player2Keys.key_text(&"p2_skill")
	]
	_column.hide()
	_guide.show()
	_guide.get_node("Back").grab_focus()


func _hide_guide() -> void:
	_guide.hide()
	_column.show()
	_guide_button.grab_focus()


func _show_controls() -> void:
	_column.hide()
	_controls.show()
	_controls.get_node("P2KeySettings/PreviousButton").grab_focus()


func _hide_controls() -> void:
	_controls.hide()
	_column.show()
	_key_button.grab_focus()


func _make_gap(height: int) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	return gap


func _make_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(104, 28)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 13)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, FONT_COLOR)
	button.add_theme_stylebox_override("normal", _style(BUTTON_NORMAL, Color.WHITE))
	button.add_theme_stylebox_override("hover", _style(BUTTON_FOCUS, Color.WHITE))
	button.add_theme_stylebox_override("pressed", _style(BUTTON_PRESSED, Color.WHITE))
	button.add_theme_stylebox_override("focus", _style(BUTTON_FOCUS, Color.WHITE))
	button.pressed.connect(callback)
	# 悬停整块木牌提亮一档，和选关页按钮的手感一致
	button.mouse_entered.connect(func() -> void: button.modulate = Color(1.12, 1.12, 1.12))
	button.mouse_exited.connect(func() -> void: button.modulate = Color(1, 1, 1))
	return button


func _style(texture: Texture2D, color: Color) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = texture
	box.modulate_color = color
	return box


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause"):
		return
	if _visible:
		if _guide.visible:
			_hide_guide()
		elif _controls.visible:
			_hide_controls()
		else:
			_resume()
		get_viewport().set_input_as_handled()
		return
	if get_tree().paused:
		# 暂停是别人（结算/失败页）造成的，不抢它们的暂停状态
		return
	if get_tree().get_nodes_in_group("players").is_empty():
		return
	_pause()
	get_viewport().set_input_as_handled()


func _pause() -> void:
	_visible = true
	_overlay.visible = true
	get_tree().paused = true
	_fade_in()


func _fade_in() -> void:
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()
	_overlay.modulate = Color(1, 1, 1, 0)
	_anim_tween = create_tween()
	_anim_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_anim_tween.tween_property(_overlay, "modulate:a", 1.0, 0.12)


func _resume() -> void:
	_guide.hide()
	_controls.hide()
	_column.show()
	_visible = false
	_overlay.visible = false
	get_tree().paused = false


func _restart_level() -> void:
	_resume()
	get_tree().reload_current_scene()


func _back_to_select() -> void:
	_resume()
	get_tree().change_scene_to_file("res://scenes/ui/level_select.tscn")


func _back_to_menu() -> void:
	_resume()
	get_tree().change_scene_to_file(MENU_SCENE)


## 切场景时清掉暂停状态，避免菜单/选关页被卡在暂停里
func _on_scene_changed() -> void:
	if _visible:
		_resume()
	get_tree().paused = false
