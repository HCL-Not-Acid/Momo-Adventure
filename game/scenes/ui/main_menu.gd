extends Control

## Main menu: title, start/quit buttons, settings panel with
## SFX/Music toggles + draggable volume sliders.

const SETTINGS_PATH := "user://settings.cfg"

@onready var settings_panel: Control = $SettingsPanel
@onready var sfx_toggle: TextureButton = $SettingsPanel/SfxRow/SfxToggle
@onready var music_toggle: TextureButton = $SettingsPanel/MusicRow/MusicToggle
@onready var sfx_slider: HSlider = $SettingsPanel/SfxRow/SfxSlider/HSlider
@onready var music_slider: HSlider = $SettingsPanel/MusicRow/MusicSlider/HSlider
@onready var sfx_fill: TextureRect = $SettingsPanel/SfxRow/SfxSlider/Fill
@onready var music_fill: TextureRect = $SettingsPanel/MusicRow/MusicSlider/Fill

var sfx_enabled := true
var music_enabled := true
var sfx_volume := 0.7
var music_volume := 0.7

const KNOB_TEX := preload("res://assets/ui/ui_slider_knob.png")


func _ready() -> void:
	_lock_layout()
	_setup_font()
	_setup_slider_style(sfx_slider)
	_setup_slider_style(music_slider)
	_load_settings()
	_refresh_all()
	sfx_slider.value_changed.connect(func(v: float) -> void:
		sfx_volume = v
		_apply_volume("SFX", sfx_volume if sfx_enabled else 0.0)
		_update_fill(sfx_fill, sfx_slider, sfx_enabled))
	music_slider.value_changed.connect(func(v: float) -> void:
		music_volume = v
		_apply_volume("Music", music_volume if music_enabled else 0.0)
		_update_fill(music_fill, music_slider, music_enabled))


func _setup_font() -> void:
	# Make sure Chinese labels render (system font fallback).
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "PingFang SC"])
	theme = Theme.new()
	theme.default_font = f
	theme.default_font_size = 14


func _setup_slider_style(slider: HSlider) -> void:
	var empty := StyleBoxEmpty.new()
	slider.add_theme_stylebox_override("track", empty)
	slider.add_theme_stylebox_override("grabber_area", empty)
	slider.add_theme_stylebox_override("grabber_area_highlight", empty)
	# Scaled knob icon (source image is big)
	var img := KNOB_TEX.get_image()
	img.resize(20, 20, Image.INTERPOLATE_NEAREST)
	slider.add_theme_icon_override("grabber", ImageTexture.create_from_image(img))
	slider.add_theme_icon_override("grabber_highlight", ImageTexture.create_from_image(img))
	slider.custom_minimum_size = Vector2(300, 28)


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
	sfx_slider.value = sfx_volume
	music_slider.value = music_volume
	_set_toggle(sfx_toggle, sfx_enabled)
	_set_toggle(music_toggle, music_enabled)
	_update_fill(sfx_fill, sfx_slider, sfx_enabled)
	_update_fill(music_fill, music_slider, music_enabled)
	sfx_slider.editable = sfx_enabled
	music_slider.editable = music_enabled
	sfx_slider.modulate = Color(1, 1, 1) if sfx_enabled else Color(0.45, 0.45, 0.45)
	music_slider.modulate = Color(1, 1, 1) if music_enabled else Color(0.45, 0.45, 0.45)
	_apply_volume("SFX", sfx_volume if sfx_enabled else 0.0)
	_apply_volume("Music", music_volume if music_enabled else 0.0)


func _set_toggle(btn: TextureButton, on: bool) -> void:
	btn.texture_normal = preload("res://assets/ui/ui_toggle_on.png") if on \
		else preload("res://assets/ui/ui_toggle_off.png")


func _update_fill(fill: TextureRect, slider: HSlider, enabled: bool) -> void:
	var track_w: float = slider.size.x
	if track_w <= 0.0:
		track_w = 360.0
	var w := slider.value * track_w
	fill.size = Vector2(w, fill.size.y)
	fill.modulate = Color(1, 1, 1) if enabled else Color(0.45, 0.45, 0.45)


func _apply_volume(bus_name: String, vol: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		idx = AudioServer.get_bus_index("Master")
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(vol, 0.0, 1.0)))


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/level_select.tscn")


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_settings_pressed() -> void:
	settings_panel.visible = true


func _on_settings_close_pressed() -> void:
	settings_panel.visible = false


func _on_sfx_toggle_pressed() -> void:
	sfx_enabled = not sfx_enabled
	_set_toggle(sfx_toggle, sfx_enabled)
	sfx_slider.editable = sfx_enabled
	sfx_slider.modulate = Color(1, 1, 1) if sfx_enabled else Color(0.45, 0.45, 0.45)
	_update_fill(sfx_fill, sfx_slider, sfx_enabled)
	_apply_volume("SFX", sfx_volume if sfx_enabled else 0.0)
	_save_settings()


func _on_music_toggle_pressed() -> void:
	music_enabled = not music_enabled
	_set_toggle(music_toggle, music_enabled)
	music_slider.editable = music_enabled
	music_slider.modulate = Color(1, 1, 1) if music_enabled else Color(0.45, 0.45, 0.45)
	_update_fill(music_fill, music_slider, music_enabled)
	_apply_volume("Music", music_volume if music_enabled else 0.0)
	_save_settings()


func _lock_layout() -> void:
	# 640x360 design space. Use IGNORE_SIZE stretch mode so TextureButton
	# doesn't auto-expand to native texture resolution.
	$TitleLogo.position = Vector2(340, 24)
	$TitleLogo.size = Vector2(280, 104)

	for b in [$StartBtn, $QuitBtn, $SettingsBtn]:
		b.stretch_mode = TextureButton.STRETCH_IGNORE_SIZE
		b.custom_minimum_size = Vector2.ZERO

	$StartBtn.size = Vector2(180, 48)
	$StartBtn.position = Vector2(400, 170)
	$QuitBtn.size = Vector2(120, 60)
	$QuitBtn.position = Vector2(430, 235)
	$SettingsBtn.size = Vector2(40, 40)
	$SettingsBtn.position = Vector2(588, 12)
