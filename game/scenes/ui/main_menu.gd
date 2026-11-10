extends Control

## Main menu: title, start/quit buttons, settings panel with
## SFX/Music toggles + draggable volume sliders.

const SETTINGS_PATH := "user://settings.cfg"

@onready var settings_panel: Control = $SettingsPanel
@onready var sfx_toggle: TextureRect = $SettingsPanel/SfxRow/SfxToggle
@onready var music_toggle: TextureRect = $SettingsPanel/MusicRow/MusicToggle
@onready var sfx_slider: HSlider = $SettingsPanel/SfxRow/SfxSlider/HSlider
@onready var music_slider: HSlider = $SettingsPanel/MusicRow/MusicSlider/HSlider
@onready var sfx_fill: TextureRect = $SettingsPanel/SfxRow/SfxSlider/Fill
@onready var music_fill: TextureRect = $SettingsPanel/MusicRow/MusicSlider/Fill
@onready var title_logo: TextureRect = $TitleLogo

var sfx_enabled := true
var music_enabled := true
var sfx_volume := 0.7
var music_volume := 0.7

const KNOB_TEX := preload("res://assets/ui/ui_slider_knob.png")
const MENU_BGM := preload("res://assets/audio/bgm_main_menu.mp3")
const LOGO_BREATH_AMP := 0.035
const LOGO_BREATH_PERIOD := 2.6

var music_player: AudioStreamPlayer


func _ready() -> void:
	_setup_font()
	_setup_slider_style(sfx_slider)
	_setup_slider_style(music_slider)
	_setup_audio()
	_load_settings()
	_refresh_all()
	_start_menu_music()
	_setup_animations()
	sfx_slider.value_changed.connect(func(v: float) -> void:
		sfx_volume = v
		_apply_volume("SFX", sfx_volume if sfx_enabled else 0.0)
		_update_fill(sfx_fill, sfx_slider, sfx_enabled))
	music_slider.value_changed.connect(func(v: float) -> void:
		music_volume = v
		_apply_volume("Music", music_volume if music_enabled else 0.0)
		_update_fill(music_fill, music_slider, music_enabled))
	# Persist volume after the drag ends (value_changed fires per pixel).
	sfx_slider.drag_ended.connect(func(_changed: bool) -> void: _save_settings())
	music_slider.drag_ended.connect(func(_changed: bool) -> void: _save_settings())


## Create the Music / SFX buses once and build the menu BGM player.
func _setup_audio() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")

	music_player = AudioStreamPlayer.new()
	music_player.name = "MusicPlayer"
	music_player.stream = MENU_BGM
	music_player.bus = "Music"
	add_child(music_player)


func _start_menu_music() -> void:
	if music_player.stream == null:
		return
	if music_player.stream is AudioStreamMP3:
		(music_player.stream as AudioStreamMP3).loop = true
	if not music_player.playing:
		music_player.play()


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
	var img := KNOB_TEX.get_image()
	img.resize(24, 24, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	slider.add_theme_icon_override("grabber", tex)
	slider.add_theme_icon_override("grabber_highlight", tex)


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


func _set_toggle(btn: TextureRect, on: bool) -> void:
	btn.texture = preload("res://assets/ui/ui_toggle_on.png") if on \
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
		# linear_to_db(0) is -inf, so clamp to a near-silent floor instead.
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clampf(vol, 0.0, 1.0), 0.0001)))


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


func _on_start_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_on_start_pressed()


func _on_quit_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_on_quit_pressed()


func _on_settings_gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_on_settings_pressed()


func _on_sfx_toggle_gui(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_on_sfx_toggle_pressed()


func _on_music_toggle_gui(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_on_music_toggle_pressed()


func _on_settings_close_gui(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_on_settings_close_pressed()


func _setup_animations() -> void:
	# Breathing logo: one continuous sine wave (0 -> 1 -> 0) over a full
	# period. Speed is zero at both ends and there is no segment seam, so the
	# loop is seamless and reads as smooth breathing instead of a jitter.
	title_logo.pivot_offset = title_logo.size / 2
	# Source art is 1983x793 but is drawn at 280x104 (~7x down-scale). Without
	# mipmaps the GPU samples only 2x2 texels, so every sub-pixel step of the
	# scale picks a different texel and the logo shimmers. Mipmapped trilinear
	# filtering removes that aliasing.
	title_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var tw := create_tween().set_loops()
	tw.tween_method(_breathe_logo, 0.0, TAU, LOGO_BREATH_PERIOD)

	# Hover effect + hand cursor on main buttons
	for b in [$StartBtn, $QuitBtn, $SettingsBtn]:
		b.pivot_offset = b.size / 2
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.mouse_entered.connect(_on_button_hover.bind(b, true))
		b.mouse_exited.connect(_on_button_hover.bind(b, false))


func _on_button_hover(b: TextureRect, hovered: bool) -> void:
	var target := Vector2(1.08, 1.08) if hovered else Vector2(1.0, 1.0)
	var tw := create_tween()
	tw.tween_property(b, "scale", target, 0.12).set_ease(Tween.EASE_OUT)


func _breathe_logo(t: float) -> void:
	var k := 1.0 + LOGO_BREATH_AMP * (0.5 - 0.5 * cos(t))
	title_logo.scale = Vector2(k, k)
