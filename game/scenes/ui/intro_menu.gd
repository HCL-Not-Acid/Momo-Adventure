extends Control

## 出发前 · 旅人手记（主菜单 → 选关之间的说明页）
## 展示玩家1 形象、游戏背景，并说明玩家1 / 玩家2 的操作键位。
## 沿用主菜单绘本木牌风：1280×720 内部坐标，scale 0.5*s 落到 640×360 逻辑视口，
## 构图比例恒定，窗口非 16:9 时留深绿边，不拉伸、不裁切。

const LEVEL_SELECT_SCENE := "res://scenes/ui/level_select.tscn"
const MAIN_MENU_SCENE := "res://scenes/ui/main_menu.tscn"

@onready var p2_keys_label: Label = get_node_or_null("InfoPanel1/Background/P2KeysLabel")

var _hover_tweens := {}


func _ready() -> void:
	_refresh_p2_keys()
	_setup_button_hovers()
	get_viewport().size_changed.connect(_layout_to_viewport)
	_layout_to_viewport()
	_start_menu_music()


## 整体等比缩放：背景、面板、按钮共用同一缩放系数并居中，构图比例不变。
func _layout_to_viewport() -> void:
	var vp := get_viewport_rect().size
	var s: float = minf(vp.x / 640.0, vp.y / 360.0)
	scale = Vector2(0.5, 0.5) * s
	position = ((vp - Vector2(640.0, 360.0) * s) * 0.5).round()


func _start_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_menu_music")


## 玩家2 的三个动作键位可在设置里切换（小键盘 / 无小键盘），这里动态读取，避免写死。
func _refresh_p2_keys() -> void:
	var keys := get_node_or_null("/root/Player2Keys")
	if keys == null or p2_keys_label == null:
		return
	p2_keys_label.text = "← / →　移动\n↑　　　二段跳\n%s　拾取 / 互动\n%s　攻击\n%s　合作技能" % [
		keys.call("key_text", &"p2_pickup", true),
		keys.call("key_text", &"p2_attack", true),
		keys.call("key_text", &"p2_skill", true),
	]


func _setup_button_hovers() -> void:
	for node in find_children("*", "TextureButton", true, false):
		var button := node as TextureButton
		if button == null:
			continue
		button.pivot_offset = button.size / 2.0
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.mouse_entered.connect(_on_button_hovered.bind(button))
		button.mouse_exited.connect(_on_button_unhovered.bind(button))


func _on_button_hovered(button: TextureButton) -> void:
	_kill_hover_tween(button)
	var tw := create_tween().set_parallel(true)
	_hover_tweens[button] = tw
	tw.tween_property(button, "scale", Vector2(1.05, 1.05), 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_property(button, "modulate", Color(1.1, 1.1, 1.1, 1.0), 0.12)


func _on_button_unhovered(button: TextureButton) -> void:
	_kill_hover_tween(button)
	var tw := create_tween().set_parallel(true)
	_hover_tweens[button] = tw
	tw.tween_property(button, "scale", Vector2.ONE, 0.16).set_ease(Tween.EASE_OUT)
	tw.tween_property(button, "modulate", Color(1, 1, 1, 1), 0.16)


func _kill_hover_tween(button: TextureButton) -> void:
	if not _hover_tweens.has(button):
		return
	var tw := _hover_tweens[button] as Tween
	if tw != null and tw.is_valid():
		tw.kill()
	_hover_tweens.erase(button)


func _on_continue_pressed() -> void:
	get_tree().change_scene_to_file(LEVEL_SELECT_SCENE)


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
