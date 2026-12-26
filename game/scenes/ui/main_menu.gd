extends Control

## 开始界面（山谷绘本版 UI，640×360 1:1 使用 res://momo_meadow/half 素材）
## 背景整图 + logo + 开始/退出木牌 + 右上齿轮设置；设置面板内含音效/音乐开关与音量滑条。
## 素材自带三态（normal / focus / pressed），直接交给 TextureButton 处理；额外给所有按钮加 hover 缩放/提亮。

const SETTINGS_PATH := "user://settings.cfg"
const CUTSCENE_SCENE := "res://scenes/ui/momo_cutscene.tscn"
const INTRO_SCENE := "res://scenes/ui/intro_menu.tscn"
const TOGGLE_ON := preload("res://momo_meadow/half/ui/toggle_on.png")
const TOGGLE_OFF := preload("res://momo_meadow/half/ui/toggle_off.png")

@onready var settings_panel: Control = $SettingsPanel
@onready var sfx_toggle: TextureButton = $SettingsPanel/SfxToggle
@onready var music_toggle: TextureButton = $SettingsPanel/MusicToggle
@onready var sfx_slider: Control = $SettingsPanel/SfxTrack
@onready var music_slider: Control = $SettingsPanel/MusicTrack
@onready var title_logo: TextureRect = $TitleLogo

var sfx_enabled := true
var music_enabled := true
var sfx_volume := 0.7
var music_volume := 0.7

var _hover_tweens := {}


func _ready() -> void:
	sfx_slider.value_changed.connect(_on_sfx_volume_changed)
	music_slider.value_changed.connect(_on_music_volume_changed)
	_load_settings()
	_refresh_all()
	_start_menu_music()
	_setup_animations()
	_setup_button_hovers()
	get_viewport().size_changed.connect(_layout_to_viewport)
	_layout_to_viewport()


## 整体等比缩放：背景、logo、按钮共用一个缩放系数并居中，画面构图比例永远不变；
## 窗口比例不是 16:9 时，多出来的部分留深绿底色（与画面外框同色），不做拉伸也不裁切。
func _layout_to_viewport() -> void:
	var vp := get_viewport_rect().size
	var s: float = minf(vp.x / 640.0, vp.y / 360.0)
	scale = Vector2(0.5, 0.5) * s
	position = ((vp - Vector2(640.0, 360.0) * s) * 0.5).round()


## 菜单 BGM 交给 MusicManager 自动加载，切场景不会中断。
func _start_menu_music() -> void:
	var manager := get_node_or_null("/root/MusicManager")
	if manager != null:
		manager.call("play_menu_music")


func _setup_animations() -> void:
	# logo 上下浮动 1 个整像素（不做缩放：这张 1x 像素图缩放会产生半像素抖动和模糊）
	var base_y := title_logo.position.y
	var tw := create_tween().set_loops()
	tw.tween_interval(1.2)
	tw.tween_property(title_logo, "position:y", base_y - 1.0, 1.6).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(1.2)
	tw.tween_property(title_logo, "position:y", base_y, 1.6).set_trans(Tween.TRANS_SINE)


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
	tw.tween_property(button, "scale", Vector2(1.06, 1.06), 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_property(button, "modulate", Color(1.12, 1.12, 1.12, 1.0), 0.12)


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


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		sfx_enabled = cfg.get_value("audio", "sfx_enabled", true)
		music_enabled = cfg.get_value("audio", "music_enabled", true)
		sfx_volume = cfg.get_value("audio", "sfx_volume", 0.7)
		music_volume = cfg.get_value("audio", "music_volume", 0.7)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "sfx_enabled", sfx_enabled)
	cfg.set_value("audio", "music_enabled", music_enabled)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.save(SETTINGS_PATH)


func _refresh_all() -> void:
	sfx_toggle.texture_normal = TOGGLE_ON if sfx_enabled else TOGGLE_OFF
	music_toggle.texture_normal = TOGGLE_ON if music_enabled else TOGGLE_OFF
	sfx_slider.set_value(sfx_volume)
	music_slider.set_value(music_volume)
	sfx_slider.set_enabled(sfx_enabled)
	music_slider.set_enabled(music_enabled)
	_apply_volume("SFX", sfx_volume if sfx_enabled else 0.0)
	_apply_volume("Music", music_volume if music_enabled else 0.0)


func _apply_volume(bus_name: String, vol: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		idx = AudioServer.get_bus_index("Master")
	if idx >= 0:
		# linear_to_db(0) 是 -inf，压到一个近乎静音的下限
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clampf(vol, 0.0, 1.0), 0.0001)))


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file(CUTSCENE_SCENE)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_settings_pressed() -> void:
	settings_panel.visible = true


func _on_settings_close_pressed() -> void:
	settings_panel.visible = false


func _on_sfx_toggle_pressed() -> void:
	sfx_enabled = not sfx_enabled
	sfx_toggle.texture_normal = TOGGLE_ON if sfx_enabled else TOGGLE_OFF
	sfx_slider.set_enabled(sfx_enabled)
	_apply_volume("SFX", sfx_volume if sfx_enabled else 0.0)
	_save_settings()


func _on_music_toggle_pressed() -> void:
	music_enabled = not music_enabled
	music_toggle.texture_normal = TOGGLE_ON if music_enabled else TOGGLE_OFF
	music_slider.set_enabled(music_enabled)
	_apply_volume("Music", music_volume if music_enabled else 0.0)
	_save_settings()


func _on_sfx_volume_changed(v: float) -> void:
	sfx_volume = v
	_apply_volume("SFX", sfx_volume if sfx_enabled else 0.0)


func _on_music_volume_changed(v: float) -> void:
	music_volume = v
	_apply_volume("Music", music_volume if music_enabled else 0.0)


func _unhandled_input(event: InputEvent) -> void:
	# 拖动结束（松开鼠标）时落盘，避免每帧写文件
	var mb := event as InputEventMouseButton
	if mb != null and not mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		if settings_panel.visible:
			_save_settings()
