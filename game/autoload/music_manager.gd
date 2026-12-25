extends Node

## Global BGM manager.
## Keeps the menu track playing across UI scenes and switches to the
## matching level track when a level is started.

const SETTINGS_PATH := "user://settings.cfg"
const UI_CLICK := preload("res://assets/audio/sfx/sfx_ui_click.ogg")
const BOSS_BGM := preload("res://assets/audio/bgm/bgm_volatile_reaction.mp3")
const MENU_BGM := preload("res://assets/audio/bgm_main_menu.mp3")
const LEVEL_BGM := {
	1: preload("res://assets/audio/bgm_forest_levela.mp3"),
	2: preload("res://assets/audio/bgm_forest_levelb.mp3"),
	3: preload("res://assets/audio/bgm_forest_level3.mp3"),
}

var music_player: AudioStreamPlayer
var ui_click_player: AudioStreamPlayer
var current_track := ""
var _before_boss_stream: AudioStream
var _before_boss_key := ""
var _boss_owner: Node


func _ready() -> void:
	_ensure_buses()
	music_player = AudioStreamPlayer.new()
	music_player.name = "MusicPlayer"
	music_player.bus = "Music"
	add_child(music_player)
	ui_click_player = AudioStreamPlayer.new()
	ui_click_player.name = "UiClickPlayer"
	ui_click_player.bus = "SFX"
	ui_click_player.stream = UI_CLICK
	add_child(ui_click_player)
	_apply_saved_settings()
	play_menu_music()
	# 全局挂 UI 点击音：现有按钮扫一遍，之后新加的按钮（含切场景、动态生成）自动接上
	get_tree().node_added.connect(_on_node_added)
	_scan_buttons.call_deferred(get_tree().root)


## 播放 UI 点击音（木质沉闷，走 SFX 总线，受设置里的音效开关/音量控制）
func play_ui_click() -> void:
	if ui_click_player == null:
		return
	ui_click_player.play()


func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_wire_button(node)


func _scan_buttons(node: Node) -> void:
	if node is BaseButton:
		_wire_button(node)
	for child in node.get_children():
		_scan_buttons(child)


func _wire_button(button: BaseButton) -> void:
	if button.has_meta("ui_click_wired"):
		return
	button.set_meta("ui_click_wired", true)
	button.pressed.connect(play_ui_click)


## Create the Music / SFX buses once for the whole run.
func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


## Apply the volume/toggle values saved by the settings panel at startup.
func _apply_saved_settings() -> void:
	var cfg := ConfigFile.new()
	var music_volume := 0.7
	var music_enabled := true
	var sfx_volume := 0.7
	var sfx_enabled := true
	if cfg.load(SETTINGS_PATH) == OK:
		music_volume = float(cfg.get_value("audio", "music_volume", 0.7))
		music_enabled = bool(cfg.get_value("audio", "music_enabled", true))
		sfx_volume = float(cfg.get_value("audio", "sfx_volume", 0.7))
		sfx_enabled = bool(cfg.get_value("audio", "sfx_enabled", true))
	_apply_bus_volume("Music", music_volume if music_enabled else 0.0)
	_apply_bus_volume("SFX", sfx_volume if sfx_enabled else 0.0)


func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	# linear_to_db(0) is -inf, so clamp to a near-silent floor instead.
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clampf(linear, 0.0, 1.0), 0.0001)))


func play_menu_music() -> void:
	_play(MENU_BGM, "menu")


func play_level_music(level: int) -> void:
	_play(LEVEL_BGM.get(level, MENU_BGM), "level%d" % level)


func play_boss_music(boss: Node) -> void:
	if current_track == "boss" or not is_instance_valid(boss):
		return
	_before_boss_stream = music_player.stream
	_before_boss_key = current_track
	_boss_owner = boss
	boss.tree_exiting.connect(stop_boss_music.bind(boss), CONNECT_ONE_SHOT)
	_play(BOSS_BGM, "boss")


func stop_boss_music(boss: Node) -> void:
	if current_track != "boss" or _boss_owner != boss:
		return
	_boss_owner = null
	if _before_boss_stream != null:
		_play(_before_boss_stream, _before_boss_key)
	_before_boss_stream = null
	_before_boss_key = ""


func _play(stream: AudioStream, key: String) -> void:
	# Same track already playing: do not restart it across scene changes.
	if current_track == key and music_player.playing:
		return
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	music_player.stream = stream
	music_player.play()
	current_track = key
